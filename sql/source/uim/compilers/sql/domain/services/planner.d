/// Chooses how the tables of a query are read and joined.
module uim.compilers.sql.domain.services.planner;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.types;

@safe:

/// Bound FROM clause: a table, or a join of two nodes
final class SourceNode {
  LeafStep leaf; /// null for a join
  JoinType type; /// inner, left or full
  SourceNode left;
  SourceNode right;
  BoundExpression[] conditions;

  this(LeafStep leaf) {
    this.leaf = leaf;
  }

  this(JoinType type, SourceNode left, SourceNode right, BoundExpression[] conditions) {
    this.type = type;
    this.left = left;
    this.right = right;
    this.conditions = conditions;
  }

  /// Bit set of the slots
  ulong slots() const {
    return leaf !is null ? 1UL << leaf.slot : left.slots | right.slots;
  }

  LeafStep[] leaves() {
    return leaf !is null ? [leaf] : left.leaves ~ right.leaves;
  }
}

/// Split a condition at its ANDs.
BoundExpression[] conjunctsOf(BoundExpression condition) {
  auto logic = cast(LogicExpression) condition;
  return logic !is null && logic.isAnd ? conjunctsOf(logic.left) ~ conjunctsOf(logic.right) : [condition];
}

/// Bit set of the tables that an expression needs
ulong slotsOf(BoundExpression expression) {
  ulong result;
  if (auto slot = cast(SlotExpression) expression) {
    return slot.level == 0 ? 1UL << slot.slot : 0;
  }
  if (auto query = cast(QueryTest) expression) {
    foreach (slot; query.captured) {
      result |= slotsOf(slot);
    }
  }
  foreach (child; expression.children) {
    result |= slotsOf(child);
  }
  return result;
}

/// Plan a FROM clause. Every condition refers to at least one of its tables.
Step planSources(SourceNode node, BoundExpression[] conditions) {
  if (node.leaf !is null || node.type == JoinType.inner) {
    return planInner(node, conditions);
  }

  BoundExpression[] later;
  BoundExpression[] leftConditions, rightConditions, joinConditions;
  const leftSlots = node.left.slots, rightSlots = node.right.slots;
  foreach (condition; conditions) {
    // The left side of a left join keeps all rows, so it can be filtered before
    if (node.type == JoinType.left && (slotsOf(condition) & rightSlots) == 0) {
      leftConditions ~= condition;
    } else {
      later ~= condition;
    }
  }
  foreach (condition; node.conditions) {
    // Rows of the right side that fail are the same as missing ones
    const slots = slotsOf(condition);
    if (node.type == JoinType.left && slots && (slots & leftSlots) == 0) {
      rightConditions ~= condition;
    } else {
      joinConditions ~= condition;
    }
  }

  auto left = planSources(node.left, leftConditions);
  Step result;
  if (node.type == JoinType.left && node.right.leaf !is null
    && useIndex(node.right.leaf, rightConditions ~ joinConditions, leftSlots, joinConditions)) {
    auto loop = new LoopJoin;
    loop.left = left;
    loop.right = node.right.leaf;
    loop.conditions = joinConditions;
    loop.isOuter = true;
    result = loop;
  } else {
    result = hashJoin(node.type, left, node.left.leaves, planSources(node.right, rightConditions), node.right.leaves,
      joinConditions);
  }
  return later.length ? new FilterStep(result, later) : result;
}

/// Inner joins can be done in any order.
private Step planInner(SourceNode node, BoundExpression[] conditions) {
  SourceNode[] rest;
  void collect(SourceNode item) {
    if (item.leaf is null && item.type == JoinType.inner) {
      collect(item.left);
      collect(item.right);
      conditions ~= item.conditions;
    } else {
      rest ~= item;
    }
  }

  collect(node);

  Step result;
  LeafStep[] leaves;
  ulong placed;
  while (rest.length) {
    size_t best;
    int bestScore = -1;
    foreach (i, candidate; rest) {
      const score = scoreOf(candidate, conditions, placed);
      if (score > bestScore) {
        best = i;
        bestScore = score;
      }
    }
    auto next = rest[best];
    rest = rest[0 .. best] ~ rest[best + 1 .. $];

    // Conditions are checked as soon as all of their tables are available
    const slots = next.slots;
    BoundExpression[] own, joining, later;
    foreach (condition; conditions) {
      const needed = slotsOf(condition);
      if ((needed & ~(placed | slots)) != 0) {
        later ~= condition;
      } else if ((needed & placed) == 0) {
        own ~= condition;
      } else {
        joining ~= condition;
      }
    }
    conditions = later;

    if (next.leaf !is null && useIndex(next.leaf, own ~ joining, placed, joining)) {
      if (result is null) {
        result = next.leaf;
      } else {
        auto loop = new LoopJoin;
        loop.left = result;
        loop.right = next.leaf;
        loop.conditions = joining;
        result = loop;
      }
    } else {
      auto step = next.leaf is null ? planSources(next, own) : filtered(next.leaf, own);
      result = result is null ? step : hashJoin(JoinType.inner, result, leaves, step, next.leaves, joining);
    }
    leaves ~= next.leaves;
    placed |= slots;
  }
  return result;
}

private Step filtered(LeafStep leaf, BoundExpression[] conditions) {
  leaf.filters ~= conditions;
  return leaf;
}

/// Prefer tables that find few rows, and avoid combinations without a condition.
private int scoreOf(SourceNode node, BoundExpression[] conditions, ulong placed) {
  if (node.leaf !is null) {
    BoundExpression[] keys;
    bool[size_t] used;
    if (auto index = findIndex(node.leaf, conditions, placed, keys, used)) {
      return index.isUnique ? 3 : 2;
    }
  }
  BoundExpression mine, other;
  foreach (condition; conditions) {
    if (splitKey(condition, placed, node.slots, other, mine)) {
      return 1;
    }
  }
  return 0;
}

/// Find `placed expression = expression of the new slots`.
private bool splitKey(BoundExpression condition, ulong placed, ulong slots, out BoundExpression placedSide,
  out BoundExpression newSide) {
  auto compare = cast(CompareExpression) condition;
  if (compare is null || compare.operator != Operator.equal) {
    return false;
  }
  const left = slotsOf(compare.left), right = slotsOf(compare.right);
  if (left == 0 || right == 0) {
    return false;
  }
  if ((left & ~placed) == 0 && (right & ~slots) == 0) {
    placedSide = compare.left;
    newSide = compare.right;
    return true;
  }
  if ((right & ~placed) == 0 && (left & ~slots) == 0) {
    placedSide = compare.right;
    newSide = compare.left;
    return true;
  }
  return false;
}

/// Find the best index whose columns are all compared with known values.
private const(IndexSchema)* findIndex(LeafStep leaf, BoundExpression[] conditions, ulong placed,
  out BoundExpression[] keys, out bool[size_t] used) {
  auto scan = cast(ScanStep) leaf;
  if (scan is null) {
    return null;
  }
  // Known values and their conditions by column
  size_t[size_t] conditionOf;
  BoundExpression[size_t] valueOf;
  foreach (i, condition; conditions) {
    auto compare = cast(CompareExpression) condition;
    if (compare is null || compare.operator != Operator.equal) {
      continue;
    }
    foreach (pair; [[compare.left, compare.right], [compare.right, compare.left]]) {
      auto slot = cast(SlotExpression) pair[0];
      if (slot !is null && slot.level == 0 && slot.slot == leaf.slot && slot.column !in valueOf
        && (slotsOf(pair[1]) & ~placed) == 0) {
        valueOf[slot.column] = pair[1];
        conditionOf[slot.column] = i;
      }
    }
  }

  const(IndexSchema)* best;
  foreach (ref index; scan.schema.indexes) {
    bool isUsable = true;
    foreach (column; index.columns) {
      isUsable = isUsable && column in valueOf;
    }
    if (isUsable && (best is null || index.isUnique > best.isUnique
        || (index.isUnique == best.isUnique && index.columns.length > best.columns.length))) {
      best = (() @trusted => &index)();
    }
  }
  if (best !is null) {
    foreach (column; best.columns) {
      keys ~= valueOf[column];
      used[conditionOf[column]] = true;
    }
  }
  return best;
}

/**
 * Let a table search by an index if possible.
 *
 * Params:
 *   conditions = all conditions that are known at the table
 *   joining = the conditions that need other tables, reduced to those the index does not check
 */
private bool useIndex(LeafStep leaf, BoundExpression[] conditions, ulong placed, ref BoundExpression[] joining) {
  BoundExpression[] keys;
  bool[size_t] used;
  auto index = findIndex(leaf, conditions, placed, keys, used);
  if (index is null) {
    return false;
  }
  auto scan = cast(ScanStep) leaf;
  scan.indexId = index.id;
  scan.indexName = index.name;
  scan.keys = keys;

  const ownCount = conditions.length - joining.length;
  BoundExpression[] open;
  foreach (i, condition; conditions) {
    if (i in used) {
      continue;
    }
    if (i < ownCount) {
      scan.filters ~= condition;
    } else {
      open ~= condition;
    }
  }
  joining = open;
  return true;
}

private Step hashJoin(JoinType type, Step left, LeafStep[] leftLeaves, Step right, LeafStep[] rightLeaves,
  BoundExpression[] conditions) {
  auto result = new HashJoin;
  result.type = type;
  result.left = left;
  result.right = right;
  result.leftLeaves = leftLeaves;
  result.rightLeaves = rightLeaves;
  ulong leftSlots, rightSlots;
  foreach (leaf; leftLeaves) {
    leftSlots |= 1UL << leaf.slot;
  }
  foreach (leaf; rightLeaves) {
    rightSlots |= 1UL << leaf.slot;
  }
  foreach (condition; conditions) {
    BoundExpression leftKey, rightKey;
    if (splitKey(condition, leftSlots, rightSlots, leftKey, rightKey)) {
      result.leftKeys ~= leftKey;
      result.rightKeys ~= rightKey;
    } else {
      result.conditions ~= condition;
    }
  }
  return result;
}
