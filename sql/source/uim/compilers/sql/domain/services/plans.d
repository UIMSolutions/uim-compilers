/// Executable query plans. Rows are pushed into delegates, which return false to stop early.
module uim.compilers.sql.domain.services.plans;

import std.algorithm : map;
import std.array : join, replicate;
import std.conv : to;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.aggregates;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

alias RowSink = bool delegate(const(Value)[] row) @safe;
alias StepSink = bool delegate() @safe;

/// Collects the lines of an execution plan.
struct PlanWriter {
  string text;
  private uint _depth;
  private bool[uint] _described; // stored queries and subqueries

  void line(string content) {
    text ~= "  ".replicate(_depth) ~ content ~ "\n";
  }

  void nested(scope void delegate() @safe content) {
    _depth++;
    content();
    _depth--;
  }

  /// Is this the first time for this id?
  bool isNew(uint id) {
    if (id in _described) {
      return false;
    }
    _described[id] = true;
    return true;
  }

  /// Describe the queries inside of expressions.
  void queriesOf(BoundExpression[] expressions...) {
    foreach (expression; expressions) {
      if (expression is null) {
        continue;
      }
      if (auto test = cast(QueryTest) expression) {
        if (isNew(test.id)) {
          line("subquery " ~ test.id.to!string ~ (test.isConstant ? " (once)" : " (for every row)"));
          nested(() => test.plan.describe(this));
        }
      }
      queriesOf(expression.children);
    }
  }
}

private string conditionText(const BoundExpression[] conditions) {
  return conditions.map!(c => c.toString).join(" AND ");
}

private bool passes(BoundExpression[] conditions, Frame frame) {
  foreach (condition; conditions) {
    if (!condition.evaluate(frame).isTrue) {
      return false;
    }
  }
  return true;
}

// Queries

abstract class QueryPlan {
  ResultColumn[] columns;

  /// Returns false if the sink stopped the query. The sink may keep the rows.
  abstract bool run(Session session, Frame outer, RowSink sink);

  abstract void describe(ref PlanWriter writer);
}

final class SelectPlan : QueryPlan {
  Step source;
  size_t slotCount;             /// Tables, and one more slot for the current group
  BoundExpression[] conditions; /// Do not depend on any table
  bool isGrouped;
  BoundExpression[] groupKeys;
  AggregateCall[] aggregates;
  BoundExpression having;       /// null if not given
  BoundExpression[] outputs;    /// May have more items than `columns`, which are only used for sorting
  bool isDistinct;

  override bool run(Session session, Frame outer, RowSink sink) {
    auto frame = new Frame(session, outer, slotCount);
    bool[RowKey] seen;
    size_t held;
    scope (exit) session.release(held);

    bool emit() {
      if (having !is null && !having.evaluate(frame).isTrue) {
        return true;
      }
      auto row = new Value[outputs.length];
      foreach (i, output; outputs) {
        row[i] = output.evaluate(frame);
      }
      if (isDistinct) {
        const key = RowKey(row);
        if (key in seen) {
          return true;
        }
        held += session.hold(row);
        seen[key] = true;
      }
      return sink(row);
    }

    const isPossible = passes(conditions, frame);
    if (!isGrouped) {
      return !isPossible || source.run(frame, &emit);
    }

    // Groups appear in the order of their first row
    static struct Group {
      const(Value)[] keys;
      AggregateState[] states;
    }

    Group[] groups;
    size_t[RowKey] indexes;
    const cellsBefore = session.cells;
    if (groupKeys.length == 0) {
      groups ~= Group(null, new AggregateState[aggregates.length]);
    }
    if (isPossible) {
      source.run(frame, {
        size_t index;
        if (groupKeys.length) {
          auto keys = new Value[groupKeys.length];
          foreach (i, key; groupKeys) {
            keys[i] = key.evaluate(frame);
          }
          const key = RowKey(keys);
          if (auto known = key in indexes) {
            index = *known;
          } else {
            session.hold(keys);
            session.hold(aggregates.length * 4);
            index = groups.length;
            indexes[key] = index;
            groups ~= Group(keys, new AggregateState[aggregates.length]);
          }
        }
        foreach (i, ref call; aggregates) {
          groups[index].states[i].add(call, frame);
        }
        return true;
      });
    }
    held += session.cells - cellsBefore;
    foreach (ref group; groups) {
      session.step();
      auto tuple = new Value[groupKeys.length + aggregates.length];
      tuple[0 .. groupKeys.length] = group.keys[];
      foreach (i, ref call; aggregates) {
        tuple[groupKeys.length + i] = group.states[i].result(call);
      }
      frame.tuples[$ - 1] = tuple;
      if (!emit()) {
        return false;
      }
    }
    return true;
  }

  override void describe(ref PlanWriter writer) {
    writer.line((isDistinct ? "select distinct " : "select ")
        ~ outputs[0 .. columns.length].map!(o => o.toString).join(", "));
    writer.nested({
      writer.queriesOf(outputs);
      if (having !is null) {
        writer.line("having " ~ having.toString);
        writer.queriesOf(having);
      }
      if (isGrouped) {
        writer.line("aggregate " ~ aggregates.map!(a => a.label).join(", ")
          ~ (groupKeys.length ? " by hash of " ~ groupKeys.map!(k => k.toString).join(", ") : ""));
        writer.queriesOf(groupKeys);
        foreach (call; aggregates) {
          writer.queriesOf(call.argument, call.separator);
        }
      }
      if (conditions.length) {
        writer.line("only if " ~ conditionText(conditions));
        writer.queriesOf(conditions);
      }
      source.describe(writer);
    });
  }
}

final class ValuesPlan : QueryPlan {
  BoundExpression[][] rows;

  override bool run(Session session, Frame outer, RowSink sink) {
    auto frame = new Frame(session, outer, 0);
    foreach (expressions; rows) {
      session.step();
      auto row = new Value[expressions.length];
      foreach (i, expression; expressions) {
        row[i] = expression.evaluate(frame);
      }
      if (!sink(row)) {
        return false;
      }
    }
    return true;
  }

  override void describe(ref PlanWriter writer) {
    writer.line(rows.length == 1 ? "1 row of values" : rows.length.to!string ~ " rows of values");
    writer.nested({
      foreach (row; rows) {
        writer.queriesOf(row);
      }
    });
  }
}

/// UNION, INTERSECT or EXCEPT
final class SetPlan : QueryPlan {
  SetOperator operator;
  bool keepsDuplicates;
  QueryPlan left;
  QueryPlan right;

  override bool run(Session session, Frame outer, RowSink sink) {
    size_t held;
    scope (exit) session.release(held);
    size_t[RowKey] counts;

    size_t* count(const(Value)[] row) {
      const key = RowKey(row);
      if (auto known = key in counts) {
        return known;
      }
      held += session.hold(row);
      counts[key] = 0;
      return key in counts;
    }

    if (operator == SetOperator.union_) {
      bool add(const(Value)[] row) {
        row = converted(row);
        return (!keepsDuplicates && (*count(row))++ > 0) || sink(row);
      }

      return left.run(session, outer, &add) && right.run(session, outer, &add);
    }

    right.run(session, outer, (const(Value)[] row) {
      (*count(converted(row)))++;
      return true;
    });
    bool[RowKey] seen;
    return left.run(session, outer, (const(Value)[] row) {
      session.step();
      row = converted(row);
      const key = RowKey(row);
      auto rest = key in counts;
      const isFound = rest !is null && *rest > 0;
      if (keepsDuplicates) {
        if (isFound) {
          (*rest)--;
        }
      } else {
        if (key in seen) {
          return true;
        }
        held += session.hold(row);
        seen[key] = true;
      }
      return isFound != (operator == SetOperator.intersect) || sink(row);
    });
  }

  private const(Value)[] converted(const(Value)[] row) {
    foreach (i, column; columns) {
      if (row[i].kind != column.kind && !row[i].isNull) {
        auto result = row.dup;
        foreach (j, ref value; result) {
          value = convert(value, columns[j].kind);
        }
        return result;
      }
    }
    return row;
  }

  override void describe(ref PlanWriter writer) {
    static immutable names = ["union", "intersect", "except"];
    writer.line(names[operator] ~ (keepsDuplicates ? " all" : ""));
    writer.nested({
      left.describe(writer);
      right.describe(writer);
    });
  }
}

struct SortKey {
  size_t column;
  bool isDescending;
  bool nullsFirst;
}

/// ORDER BY, LIMIT and OFFSET. Removes the columns that are only used for sorting.
final class OrderPlan : QueryPlan {
  QueryPlan source;
  SortKey[] keys;
  BoundExpression limit;  /// null if not given
  BoundExpression offset; /// null if not given

  override bool run(Session session, Frame outer, RowSink sink) {
    auto frame = new Frame(session, outer, 0);
    const maxRows = limit is null ? size_t.max : evaluateCount(limit, frame, "LIMIT", size_t.max);
    size_t skipped = offset is null ? 0 : evaluateCount(offset, frame, "OFFSET", 0);
    size_t rest = maxRows;
    bool isStopped;

    // Returns false as soon as no more rows are needed
    bool emit(const(Value)[] row) {
      if (skipped > 0) {
        skipped--;
        return true;
      }
      if (rest == 0) {
        return false;
      }
      rest--;
      if (!sink(row[0 .. columns.length])) {
        isStopped = true;
        return false;
      }
      return rest > 0;
    }

    if (rest == 0) {
      return true;
    }
    if (keys.length == 0) {
      source.run(session, outer, &emit);
      return !isStopped;
    }

    const(Value)[][] rows;
    size_t held;
    scope (exit) session.release(held);
    // Only the first rows are kept, if there is a small limit
    const wanted = maxRows > uint.max || skipped > uint.max ? size_t.max : maxRows + skipped;
    source.run(session, outer, (const(Value)[] row) {
      rows ~= row;
      held += session.hold(row);
      if (wanted < 100_000 && rows.length >= 2 * wanted + 256) {
        sortRows(session, rows);
        foreach (dropped; rows[wanted .. $]) {
          const size = Session.sizeOf(dropped);
          session.release(size);
          held -= size;
        }
        rows = rows[0 .. wanted].dup;
      }
      return true;
    });
    sortRows(session, rows);
    foreach (row; rows) {
      if (!emit(row)) {
        break;
      }
    }
    return !isStopped;
  }

  private void sortRows(Session session, const(Value)[][] rows) {
    import std.algorithm : sort, SwapStrategy;

    rows.sort!((a, b) {
      session.step();
      foreach (key; keys) {
        const x = a[key.column], y = b[key.column];
        if (x.isNull || y.isNull) {
          if (x.isNull != y.isNull) {
            return x.isNull == key.nullsFirst;
          }
          continue;
        }
        const order = compareValues(x, y);
        if (order != 0) {
          return (order < 0) != key.isDescending;
        }
      }
      return false;
    }, SwapStrategy.stable);
  }

  private static size_t evaluateCount(BoundExpression expression, Frame frame, string clause, size_t missing) {
    const value = expression.evaluate(frame);
    if (value.isNull) {
      return missing;
    }
    if (value.integer < 0) {
      throw new SqlRuntimeException(clause ~ " must not be negative");
    }
    return cast(size_t) value.integer;
  }

  override void describe(ref PlanWriter writer) {
    string[] parts;
    foreach (i, key; keys) {
      parts ~= (key.column < columns.length ? columns[key.column].name : "expression " ~ (i + 1).to!string)
        ~ (key.isDescending ? " DESC" : "");
    }
    string text = keys.length ? "sort by " ~ parts.join(", ") : "";
    foreach (item; [limit is null ? null : "limit " ~ limit.toString, offset is null ? null : "offset " ~ offset.toString]) {
      if (item.length) {
        text ~= (text.length ? ", " : "") ~ item;
      }
    }
    writer.line(text);
    writer.nested({
      writer.queriesOf(limit, offset);
      source.describe(writer);
    });
  }
}

/// Common table expression or view, which is calculated once per statement
final class StoredQuery {
  uint id;
  string name;
  ResultColumn[] columns;
  QueryPlan plan;       /// Complete query, or the first rows of a recursive one
  QueryPlan recursion;  /// null if not recursive
  uint workId;          /// Buffer with the rows of the last repetition
  bool keepsDuplicates; /// UNION ALL

  const(Value)[][] rows(Session session) {
    if (auto known = id in session.buffers) {
      return *known;
    }
    const(Value)[][] result;
    bool[RowKey] seen;
    bool add(const(Value)[] row) {
      if (recursion !is null && !keepsDuplicates) {
        const key = RowKey(row);
        if (key in seen) {
          return true;
        }
        seen[key] = true;
      }
      session.step();
      session.holdBuffered(row);
      result ~= row;
      return true;
    }

    // Neither views nor common tables see the rows of outer queries
    plan.run(session, null, &add);
    if (recursion !is null) {
      size_t done;
      while (done < result.length) {
        session.buffers[workId] = result[done .. $];
        done = result.length;
        recursion.run(session, null, (const(Value)[] row) {
          foreach (i, column; columns) {
            if (row[i].kind != column.kind && !row[i].isNull) {
              auto copy = row.dup;
              copy[i] = convert(row[i], column.kind);
              row = copy;
            }
          }
          return add(row);
        });
      }
      session.buffers.remove(workId);
    }
    session.buffers[id] = result;
    return result;
  }

  void describe(ref PlanWriter writer) {
    if (!writer.isNew(id)) {
      return;
    }
    writer.nested({
      plan.describe(writer);
      if (recursion !is null) {
        writer.line("repeat");
        writer.nested(() => recursion.describe(writer));
      }
    });
  }
}

// Sources of a SELECT

/// Sets the rows of its slots in the frame and calls the sink for every combination.
abstract class Step {
  abstract bool run(Frame frame, StepSink sink);
  abstract void describe(ref PlanWriter writer);
}

/// SELECT without FROM
final class SingleStep : Step {
  override bool run(Frame frame, StepSink sink) {
    return sink();
  }

  override void describe(ref PlanWriter writer) {
  }
}

/// Source with exactly one slot
abstract class LeafStep : Step {
  size_t slot;
  size_t width; /// Number of columns
  string name;
  BoundExpression[] filters;

  protected final string filterText() const {
    return filters.length ? " where " ~ conditionText(filters) : "";
  }
}

/// Reads a table completely, or the rows with a key by an index.
final class ScanStep : LeafStep {
  TableSchema schema;
  uint indexId;             /// 0 reads all rows
  string indexName;
  BoundExpression[] keys;   /// One value for every column of the index

  override bool run(Frame frame, StepSink sink) {
    auto session = frame.session;
    auto table = session.tables[schema.id];

    bool visit(size_t rowId) {
      session.step();
      frame.tuples[slot] = table.rows[rowId];
      if (!passes(filters, frame)) {
        return true;
      }
      frame.rowId = rowId;
      return sink();
    }

    if (indexId == 0) {
      foreach (rowId; 0 .. table.rows.length) {
        if (table.rows[rowId] !is null && !visit(rowId)) {
          return false;
        }
      }
      return true;
    }
    auto values = new Value[keys.length];
    foreach (i, key; keys) {
      values[i] = key.evaluate(frame);
    }
    session.step();
    auto index = table.indexById(indexId);
    for (size_t rowId = index.find(RowKey(values)); rowId != noRow; rowId = index.next(rowId)) {
      if (!visit(rowId)) {
        return false;
      }
    }
    return true;
  }

  override void describe(ref PlanWriter writer) {
    writer.line((indexId ? "search " : "scan ") ~ name
        ~ (indexId ? " by " ~ indexName ~ " = (" ~ keys.map!(k => k.toString).join(", ") ~ ")" : "") ~ filterText);
    writer.nested({
      writer.queriesOf(keys);
      writer.queriesOf(filters);
    });
  }
}

/// Query in FROM
final class QueryStep : LeafStep {
  QueryPlan plan;

  override bool run(Frame frame, StepSink sink) {
    return plan.run(frame.session, frame.outer, (const(Value)[] row) {
      frame.tuples[slot] = row;
      return !passes(filters, frame) || sink();
    });
  }

  override void describe(ref PlanWriter writer) {
    writer.line("query " ~ name ~ filterText);
    writer.nested({
      writer.queriesOf(filters);
      plan.describe(writer);
    });
  }
}

/// Common table expression or view
final class StoredStep : LeafStep {
  StoredQuery query;
  bool readsWork; /// Recursive reference

  override bool run(Frame frame, StepSink sink) {
    auto rows = readsWork ? frame.session.buffers[query.workId] : query.rows(frame.session);
    foreach (row; rows) {
      frame.session.step();
      frame.tuples[slot] = row;
      if (passes(filters, frame) && !sink()) {
        return false;
      }
    }
    return true;
  }

  override void describe(ref PlanWriter writer) {
    writer.line((readsWork ? "last rows of " : "stored query ") ~ name ~ filterText);
    writer.nested(() => writer.queriesOf(filters));
    if (!readsWork) {
      query.describe(writer);
    }
  }
}

/// Rows of an outer join without a partner
private void setMissing(Frame frame, LeafStep[] leaves) {
  foreach (leaf; leaves) {
    frame.tuples[leaf.slot] = new const(Value)[leaf.width];
  }
}

/// Runs the right side again for every row of the left side. Used if the right side can search by an index.
final class LoopJoin : Step {
  Step left;
  LeafStep right;
  BoundExpression[] conditions;
  bool isOuter;

  override bool run(Frame frame, StepSink sink) {
    return left.run(frame, {
      bool isMatched;
      const isRunning = right.run(frame, {
        if (!passes(conditions, frame)) {
          return true;
        }
        isMatched = true;
        return sink();
      });
      if (isRunning && isOuter && !isMatched) {
        setMissing(frame, [right]);
        return sink();
      }
      return isRunning;
    });
  }

  override void describe(ref PlanWriter writer) {
    writer.line((isOuter ? "left loop join" : "loop join")
        ~ (conditions.length ? " on " ~ conditionText(conditions) : ""));
    writer.nested({
      writer.queriesOf(conditions);
      left.describe(writer);
      right.describe(writer);
    });
  }
}

/// Buffers the right side in a hash table. Without keys, all combinations are visited.
final class HashJoin : Step {
  Step left;
  Step right;
  LeafStep[] leftLeaves;
  LeafStep[] rightLeaves;
  BoundExpression[] leftKeys;
  BoundExpression[] rightKeys;
  BoundExpression[] conditions;
  JoinType type; /// inner, left or full

  override bool run(Frame frame, StepSink sink) {
    auto session = frame.session;
    size_t held;
    scope (exit) session.release(held);

    static struct Chain {
      size_t first;
      size_t last;
    }

    const(Value)[][][] buffered; // the tuples of the right side
    size_t[] next;
    Chain[RowKey] chains;
    right.run(frame, {
      const key = keyOf(frame, rightKeys);
      if (key.hasNull && type != JoinType.full) {
        return true;
      }
      auto tuples = new const(Value)[][rightLeaves.length];
      foreach (i, leaf; rightLeaves) {
        tuples[i] = frame.tuples[leaf.slot];
        if (cast(QueryStep) leaf) {
          // Rows of tables exist anyway, these are only kept because of the join
          held += session.hold(tuples[i]);
        }
      }
      held += session.hold(tuples.length + rightKeys.length + 1);
      const index = buffered.length;
      buffered ~= tuples;
      next ~= noRow;
      if (!key.hasNull) {
        if (auto chain = key in chains) {
          next[chain.last] = index;
          chain.last = index;
        } else {
          chains[key] = Chain(index, index);
        }
      }
      return true;
    });
    if (buffered.length == 0 && type == JoinType.inner) {
      return true;
    }

    auto isUsed = new bool[type == JoinType.full ? buffered.length : 0];
    void restore(size_t index) {
      foreach (i, leaf; rightLeaves) {
        frame.tuples[leaf.slot] = buffered[index][i];
      }
    }

    const isRunning = left.run(frame, {
      const key = keyOf(frame, leftKeys);
      const chain = key.hasNull ? null : key in chains;
      bool isMatched;
      for (size_t index = chain is null ? noRow : chain.first; index != noRow; index = next[index]) {
        session.step();
        restore(index);
        if (!passes(conditions, frame)) {
          continue;
        }
        isMatched = true;
        if (isUsed.length) {
          isUsed[index] = true;
        }
        if (!sink()) {
          return false;
        }
      }
      if (!isMatched && type != JoinType.inner) {
        setMissing(frame, rightLeaves);
        return sink();
      }
      return true;
    });
    if (!isRunning) {
      return false;
    }
    foreach (index, used; isUsed) {
      session.step();
      if (!used) {
        restore(index);
        setMissing(frame, leftLeaves);
        if (!sink()) {
          return false;
        }
      }
    }
    return true;
  }

  private static RowKey keyOf(Frame frame, BoundExpression[] keys) {
    auto values = new Value[keys.length];
    foreach (i, key; keys) {
      values[i] = key.evaluate(frame);
    }
    return RowKey(values);
  }

  override void describe(ref PlanWriter writer) {
    string[] parts;
    foreach (i, key; leftKeys) {
      parts ~= key.toString ~ " = " ~ rightKeys[i].toString;
    }
    const prefix = type == JoinType.left ? "left " : type == JoinType.full ? "full " : "";
    writer.line(prefix ~ (leftKeys.length ? "hash join on " ~ parts.join(" AND ") : "cross join")
        ~ (conditions.length ? " if " ~ conditionText(conditions) : ""));
    writer.nested({
      writer.queriesOf(leftKeys);
      writer.queriesOf(rightKeys);
      writer.queriesOf(conditions);
      left.describe(writer);
      right.describe(writer);
    });
  }
}

/// Conditions that can only be checked after an outer join
final class FilterStep : Step {
  Step source;
  BoundExpression[] conditions;

  this(Step source, BoundExpression[] conditions) {
    this.source = source;
    this.conditions = conditions;
  }

  override bool run(Frame frame, StepSink sink) {
    return source.run(frame, () => !passes(conditions, frame) || sink());
  }

  override void describe(ref PlanWriter writer) {
    writer.line("filter " ~ conditionText(conditions));
    writer.nested({
      writer.queriesOf(conditions);
      source.describe(writer);
    });
  }
}
