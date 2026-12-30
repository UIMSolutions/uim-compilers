/// Resolves the names and types of expressions and queries.
module uim.compilers.sql.domain.services.binder;

import std.algorithm : canFind, map;
import std.array : join;
import std.conv : to;
import std.uni : toLower;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.aggregates;
import uim.compilers.sql.domain.services.catalog;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.formatter;
import uim.compilers.sql.domain.services.functions;
import uim.compilers.sql.domain.services.planner;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

/// The current statement is not valid.
final class BindError : Exception {
  Position position;

  this(Position position, string message) {
    super(message);
    this.position = position;
  }
}

/// The statement depends on another one that is not valid, so it is not checked.
final class SkippedStatement : Exception {
  this() {
    super("Skipped");
  }
}

/// Compiling the script takes too long.
final class WorkLimitReached : Exception {
  this() {
    super("The script is too complex");
  }
}

/// Column that an expression can use
private struct ScopeColumn {
  string name;
  DataKind kind;
  bool isShared; /// Repeats the column of another table because of USING
}

private struct ScopeTable {
  string name;
  ScopeColumn[] columns;
}

/// Names that are visible in one query
final class Scope {
  Scope outer;
  private ScopeTable[] _tables;
  private size_t _firstVisible; // for join conditions
  private SlotExpression[] _captured;

  // Aggregation
  private bool _isGrouped;
  private bool _isInAggregate;
  private string[] _groupNames; // canonical text of the GROUP BY expressions
  private bool[uint] _groupDepths;
  private DataKind[] _groupKinds;
  private AggregateCall[] _aggregates;
  private string[] _aggregateNames;

  this(Scope outer) {
    this.outer = outer;
  }

  void add(string name, const ColumnSchema[] columns) {
    ScopeTable table;
    table.name = name;
    foreach (ref column; columns) {
      // Dropped columns keep their place, but nobody can see them
      table.columns ~= ScopeColumn(column.isDropped ? null : column.name, column.type.kind);
    }
    _tables ~= table;
  }

  void add(string name, const ResultColumn[] columns) {
    ScopeTable table;
    table.name = name;
    foreach (ref column; columns) {
      table.columns ~= ScopeColumn(column.name, column.kind);
    }
    _tables ~= table;
  }
}

/// Position of a resolved column
private struct Resolved {
  uint level;
  size_t slot;
  size_t column;
  DataKind kind;
}

class Binder {
  enum maxColumns = 1_000;
  private enum maxTables = 60; // of one query, limited by the bit sets of the planner
  private enum maxViewDepth = 16;
  private enum maxWork = 2_000_000;

  protected Catalog _catalog;
  protected DiagnosticBag _diagnostics;
  protected bool[string] _brokenNames; // tables and views with an invalid definition
  protected bool[string] _usedNames;   // tables and views of the current statement
  protected uint _usedViewDepth;
  private uint _lastId;
  private size_t _work;
  private uint _nesting; // levels of queries
  private StoredTable[] _stored;
  private Frame _constantFrame;

  private static struct StoredTable {
    StoredQuery query;
    uint recursiveNesting; // where a recursive reference is allowed, 0 if the query is complete
  }

  this(Catalog catalog, DiagnosticBag diagnostics) {
    _catalog = catalog;
    _diagnostics = diagnostics;
  }

  protected final uint nextId() {
    return ++_lastId;
  }

  /// Count the work of the compiler. The limits of a run do not apply yet, and nobody can interrupt it.
  protected final void charge(size_t units) {
    _work += units;
    if (_work > maxWork) {
      throw new WorkLimitReached;
    }
  }

  protected final void beginStatement() {
    _usedNames = null;
    _usedViewDepth = 0;
    _nesting = 0;
    _stored = null;
    // Constants are calculated with tight limits. If they need more, they are calculated at runtime.
    ExecutionLimits limits;
    limits.maxSteps = 100_000;
    limits.maxTextBytes = 1_000;
    _constantFrame = new Frame(new Session(limits, EngineHost.init), null, 0);
  }

  // Conversions

  /// Make an expression of another kind. Constants are converted immediately.
  protected final BoundExpression coerce(BoundExpression expression, DataKind kind, Position position) {
    if (expression.kind == kind || kind == DataKind.none) {
      return expression;
    }
    if (auto constant = cast(ConstantExpression) expression) {
      try {
        auto result = new ConstantExpression(convert(constant.value, kind));
        result.kind = kind;
        return result;
      } catch (SqlRuntimeException error) {
        throw new BindError(position, error.msg);
      }
    }
    return new ConvertExpression(expression, DataType.of(kind));
  }

  /// Can the kind be changed without a CAST?
  private static bool isImplicit(BoundExpression from, DataKind to) {
    if (from.kind == to || from.kind == DataKind.none || (from.kind.isNumeric && to.isNumeric)
      || (from.kind.isTemporal && to.isTemporal)) {
      return true;
    }
    // A literal adapts to the other operand: created = '2026-01-31', active = 1
    auto constant = cast(ConstantExpression) from;
    return constant !is null && (from.kind == DataKind.text || (from.kind == DataKind.integer && to == DataKind.boolean
          && (constant.value.integer == 0 || constant.value.integer == 1)));
  }

  /// Kind to which both sides can be converted
  private static bool findCommon(BoundExpression a, BoundExpression b, out DataKind kind) {
    if (a.kind == DataKind.none || b.kind == DataKind.none) {
      kind = a.kind == DataKind.none ? b.kind : a.kind;
      return true;
    }
    if ((a.kind.isNumeric && b.kind.isNumeric) || (a.kind.isTemporal && b.kind.isTemporal)) {
      kind = a.kind > b.kind ? a.kind : b.kind;
      return true;
    }
    if (isImplicit(a, b.kind)) {
      kind = b.kind;
      return true;
    }
    kind = a.kind;
    return isImplicit(b, a.kind);
  }

  /// Convert all expressions to their common kind, which is returned.
  private DataKind unify(BoundExpression[] items, const Expression[] sources, string what) {
    auto widest = items[0];
    DataKind kind = widest.kind;
    foreach (i, item; items) {
      if (!findCommon(widest, item, kind)) {
        throw new BindError(sources[i].position,
          "Cannot " ~ what ~ " " ~ widest.kind.nameOf ~ " and " ~ item.kind.nameOf);
      }
      if (item.kind == kind) {
        widest = item;
      }
    }
    foreach (i, ref item; items) {
      item = coerce(item, kind, sources[i].position);
    }
    return kind;
  }

  /// Convert a value for a column. Lengths and ranges are checked at runtime.
  protected final BoundExpression assigned(BoundExpression expression, const ColumnSchema column, Position position) {
    const type = column.type;
    if (!isImplicit(expression, type.kind) && type.kind != DataKind.text
      && !(expression.kind == DataKind.integer && type.kind == DataKind.boolean)) {
      throw new BindError(position, "Column " ~ column.name ~ " is of type " ~ type.name ~ " but the value is "
          ~ expression.kind.nameOf ~ ". Use CAST to convert it");
    }
    return coerce(expression, type.kind, position);
  }

  protected final BoundExpression bindCondition(Expression expression, Scope scope_, string what) {
    auto result = bind(expression, scope_);
    if (!isImplicit(result, DataKind.boolean)) {
      throw new BindError(expression.position, what ~ " needs a condition but found " ~ result.kind.nameOf);
    }
    return coerce(result, DataKind.boolean, expression.position);
  }

  protected static DataType bindType(const TypeName type) {
    DataType result;
    result.name = typeToSql(type);
    size_t maxArguments;
    switch (type.name) {
      case "SMALLINT":
        result.kind = DataKind.integer;
        result.bits = 16;
        break;
      case "INT", "INTEGER":
        result.kind = DataKind.integer;
        result.bits = 32;
        break;
      case "BIGINT":
        result.kind = DataKind.integer;
        break;
      case "DECIMAL", "NUMERIC":
        result.kind = DataKind.decimal;
        maxArguments = 2;
        break;
      case "FLOAT", "REAL", "DOUBLE":
        result.kind = DataKind.floating;
        break;
      case "CHAR", "CHARACTER", "VARCHAR":
        result.kind = DataKind.text;
        maxArguments = 1;
        // CHAR without a length has one character
        result.length = type.name == "VARCHAR" ? 0 : 1;
        break;
      case "TEXT":
        result.kind = DataKind.text;
        break;
      case "BOOLEAN", "BOOL":
        result.kind = DataKind.boolean;
        break;
      case "DATE":
        result.kind = DataKind.date;
        break;
      case "TIMESTAMP", "DATETIME":
        result.kind = DataKind.timestamp;
        break;
      default:
        throw new BindError(type.position, "Unknown data type " ~ type.name);
    }
    if (type.arguments.length > maxArguments) {
      throw new BindError(type.position, "Too many arguments for the data type " ~ type.name);
    }
    if (type.arguments.length) {
      result.length = type.arguments[0];
      const scale = type.arguments.length > 1 ? type.arguments[1] : 0;
      if (result.length == 0 || (result.kind == DataKind.decimal && (result.length > 18 || scale > result.length))) {
        throw new BindError(type.position, result.kind == DataKind.decimal
            ? "A DECIMAL has 1 to 18 digits, and its scale cannot be larger" : "The length must not be 0");
      }
      result.scale = cast(ubyte) scale;
    }
    return result;
  }

  // Names

  private Resolved resolve(const ColumnExpression column, Scope scope_) {
    if (column.isResolved) {
      return Resolved(0, column.slot, column.index, scope_._tables[column.slot].columns[column.index].kind);
    }
    uint level;
    bool isTableKnown;
    for (auto current = scope_; current !is null; current = current.outer, level++) {
      Resolved result;
      size_t found;
      foreach (slot; current._firstVisible .. current._tables.length) {
        const table = &current._tables[slot];
        charge(1 + table.columns.length / 8);
        if (column.table.length && !isSameName(column.table, table.name)) {
          continue;
        }
        isTableKnown = true;
        foreach (i, ref item; table.columns) {
          if (item.name.length && isSameName(item.name, column.name) && (column.table.length || !item.isShared)) {
            found++;
            result = Resolved(level, slot, i, item.kind);
          }
        }
      }
      if (found > 1) {
        throw new BindError(column.position, "Column '" ~ column.name ~ "' is ambiguous");
      }
      if (found == 1) {
        return result;
      }
    }
    if (column.table.length && !isTableKnown) {
      throw new BindError(column.position, "Table '" ~ column.table ~ "' is not part of the query");
    }
    throw new BindError(column.position, "Column '" ~ column.name ~ "' does not exist"
        ~ (column.table.length ? " in '" ~ column.table ~ "'" : ""));
  }

  protected static bool hasQuery(const Expression expression) {
    if (expression.hasQuery) {
      return true;
    }
    foreach (child; expression.children) {
      if (hasQuery(child)) {
        return true;
      }
    }
    return false;
  }

  /// Text that is the same for equal expressions, or null if the expression cannot be compared.
  private string canonical(const Expression expression, Scope scope_) {
    if (hasQuery(expression)) {
      return null;
    }
    const text = toSql(expression, (column) {
      const resolved = resolve(column, scope_);
      return "$" ~ [resolved.level, resolved.slot, resolved.column].map!(n => n.to!string).join(".");
    });
    // Every level copies the text of its operands
    charge(1 + text.length * expression.depth / 512);
    return text;
  }

  private BoundExpression bindColumn(ColumnExpression column, Scope scope_) {
    const resolved = resolve(column, scope_);
    auto owner = scope_;
    foreach (_; 0 .. resolved.level) {
      owner = owner.outer;
    }
    const label = column.table.length ? column.table ~ "." ~ column.name : column.name;
    size_t slot = resolved.slot, index = resolved.column;
    if (owner._isGrouped && !owner._isInAggregate) {
      const name = "$0." ~ slot.to!string ~ "." ~ index.to!string;
      const group = indexOfName(owner._groupNames, name);
      if (group == noRow) {
        throw new BindError(column.position,
          "Column '" ~ label ~ "' has to be in GROUP BY or in an aggregate function");
      }
      slot = owner._tables.length;
      index = group;
    }
    // The queries in between depend on a row of the outer query
    auto current = scope_;
    foreach (i; 0 .. resolved.level) {
      current._captured ~= new SlotExpression(resolved.level - i - 1, slot, index, resolved.kind, label);
      current = current.outer;
    }
    return new SlotExpression(resolved.level, slot, index, resolved.kind, label);
  }

  private static size_t indexOfName(const string[] names, string name) {
    foreach (i, item; names) {
      if (item.length && item == name) {
        return i;
      }
    }
    return noRow;
  }

  // Expressions

  /// Params: scope_ = visible names, null for constants
  protected final BoundExpression bind(Expression expression, Scope scope_) {
    charge(1);
    // Equal expressions have the same depth, so most of them need no comparison
    if (scope_ !is null && scope_._isGrouped && !scope_._isInAggregate && expression.depth in scope_._groupDepths
      && !cast(LiteralExpression) expression && !cast(ColumnExpression) expression) {
      const name = canonical(expression, scope_);
      charge(scope_._groupNames.length / 8);
      const group = name.length ? indexOfName(scope_._groupNames, name) : noRow;
      if (group != noRow) {
        return new SlotExpression(0, scope_._tables.length, group, scope_._groupKinds[group], toSql(expression));
      }
    }
    return folded(bindNew(expression, scope_));
  }

  /// Calculate constant expressions now.
  private BoundExpression folded(BoundExpression expression) {
    if (cast(ConstantExpression) expression) {
      return expression;
    }
    if (auto logic = cast(LogicExpression) expression) {
      // TRUE AND x is x, FALSE AND x is FALSE. The other way round for OR.
      foreach (pair; [[logic.left, logic.right], [logic.right, logic.left]]) {
        auto constant = cast(ConstantExpression) pair[0];
        if (constant !is null && !constant.value.isNull) {
          return (constant.value.integer != 0) == logic.isAnd ? pair[1] : pair[0];
        }
      }
    }
    if (!expression.isPure) {
      return expression;
    }
    foreach (child; expression.children) {
      if (!cast(ConstantExpression) child) {
        return expression;
      }
    }
    try {
      auto result = new ConstantExpression(expression.evaluate(_constantFrame));
      result.kind = expression.kind;
      return result;
    } catch (SqlRuntimeException) {
      // Reported at runtime, if the expression is needed at all
      return expression;
    }
  }

  private BoundExpression bindNew(Expression expression, Scope scope_) {
    if (auto item = cast(LiteralExpression) expression) {
      return new ConstantExpression(item.value);
    }
    if (auto item = cast(ColumnExpression) expression) {
      if (scope_ is null) {
        throw new BindError(item.position, "Column '" ~ item.name ~ "' cannot be used here");
      }
      return bindColumn(item, scope_);
    }
    if (auto item = cast(UnaryExpression) expression) {
      if (item.isNot) {
        return new NotExpression(bindCondition(item.operand, scope_, "NOT"));
      }
      auto operand = bind(item.operand, scope_);
      if (!operand.kind.isNumeric && operand.kind != DataKind.none) {
        throw new BindError(item.position, "Cannot negate " ~ operand.kind.nameOf);
      }
      return new NegateExpression(operand);
    }
    if (auto item = cast(BinaryExpression) expression) {
      return bindBinary(item, scope_);
    }
    if (auto item = cast(TestExpression) expression) {
      auto operand = item.tested.isNull ? bind(item.operand, scope_) : bindCondition(item.operand, scope_, "IS TRUE");
      return new IsExpression(operand, item.tested, item.isNegated);
    }
    if (auto item = cast(LikeExpression) expression) {
      BoundExpression[] operands;
      foreach (child; item.children) {
        auto operand = bind(child, scope_);
        if (operand.kind != DataKind.text && operand.kind != DataKind.none) {
          throw new BindError(child.position, "LIKE needs text but found " ~ operand.kind.nameOf);
        }
        operands ~= operand;
      }
      return negatedIf(item.isNegated,
        new LikeTest(operands[0], operands[1], operands.length > 2 ? operands[2] : null, item.ignoresCase));
    }
    if (auto item = cast(BetweenExpression) expression) {
      auto operands = [bind(item.operand, scope_), bind(item.low, scope_), bind(item.high, scope_)];
      unify(operands, item.children, "compare");
      return negatedIf(item.isNegated, new BetweenTest(operands[0], operands[1], operands[2]));
    }
    if (auto item = cast(InExpression) expression) {
      return negatedIf(item.isNegated, item.query is null ? bindList(item, scope_) : bindInQuery(item, scope_));
    }
    if (auto item = cast(QueryExpression) expression) {
      if (item.isExists) {
        return bindSubquery(new ExistsTest, item.query, scope_);
      }
      auto result = bindSubquery(new ScalarQuery, item.query, scope_);
      requireOneColumn(result.plan, item.position);
      result.kind = result.plan.columns[0].kind;
      return result;
    }
    if (auto item = cast(CaseExpression) expression) {
      return bindCase(item, scope_);
    }
    if (auto item = cast(CastExpression) expression) {
      auto operand = bind(item.operand, scope_);
      const type = bindType(item.type);
      if (!isConvertible(operand.kind, type.kind)) {
        throw new BindError(item.position, "Cannot convert " ~ operand.kind.nameOf ~ " to " ~ type.name);
      }
      return new ConvertExpression(operand, type);
    }
    if (auto item = cast(CallExpression) expression) {
      return bindCall(item, scope_);
    }
    if (cast(DefaultExpression) expression) {
      throw new BindError(expression.position, "DEFAULT can only be a value of INSERT or UPDATE");
    }
    throw new BindError(expression.position, "'*' cannot be used here");
  }

  private static BoundExpression negatedIf(bool isNegated, BoundExpression expression) {
    return isNegated ? new NotExpression(expression) : expression;
  }

  private BoundExpression bindBinary(BinaryExpression item, Scope scope_) {
    if (item.operator == Operator.and || item.operator == Operator.or) {
      const name = item.operator.symbolOf;
      return new LogicExpression(item.operator == Operator.and, bindCondition(item.left, scope_, name),
        bindCondition(item.right, scope_, name));
    }

    auto left = bind(item.left, scope_), right = bind(item.right, scope_);
    if (item.operator == Operator.concatenate) {
      return new ArithmeticExpression(item.operator, coerce(left, DataKind.text, item.left.position),
        coerce(right, DataKind.text, item.right.position));
    }
    const isAddition = item.operator == Operator.add || item.operator == Operator.subtract;
    if (isAddition && left.kind == DataKind.date
      && (right.kind == DataKind.integer || (item.operator == Operator.subtract && right.kind == DataKind.date))) {
      return new DateExpression(left, right, item.operator == Operator.subtract);
    }
    if (item.operator >= Operator.equal && item.operator <= Operator.notDistinctFrom) {
      foreach (side; [item.left, item.right]) {
        auto literal = cast(LiteralExpression) side;
        if (literal !is null && literal.value.isNull && item.operator.isComparison) {
          _diagnostics.warning(item.position, "A comparison with NULL is never true. Use IS NULL");
        }
      }
      auto operands = [left, right];
      unify(operands, item.children, "compare");
      return new CompareExpression(item.operator, operands[0], operands[1]);
    }

    DataKind kind;
    if (!findCommon(left, right, kind) || !(kind.isNumeric || kind == DataKind.none)) {
      throw new BindError(item.position, "Cannot calculate " ~ left.kind.nameOf ~ " " ~ item.operator.symbolOf ~ " "
          ~ right.kind.nameOf);
    }
    return new ArithmeticExpression(item.operator, coerce(left, kind, item.left.position),
      coerce(right, kind, item.right.position));
  }

  private BoundExpression bindList(InExpression item, Scope scope_) {
    BoundExpression[] operands;
    foreach (child; item.children) {
      operands ~= bind(child, scope_);
    }
    unify(operands, item.children, "compare");
    return new InListTest(operands[0], operands[1 .. $]);
  }

  private BoundExpression bindInQuery(InExpression item, Scope scope_) {
    auto operand = bind(item.operand, scope_);
    auto test = bindSubquery(new InQueryTest(null), item.query, scope_);
    requireOneColumn(test.plan, item.position);
    const column = test.plan.columns[0].kind;
    DataKind kind;
    if (!findCommon(operand, new SlotExpression(0, 0, 0, column, null), kind)) {
      throw new BindError(item.position, "Cannot compare " ~ operand.kind.nameOf ~ " and " ~ column.nameOf);
    }
    if (column != kind) {
      test.plan = convertedPlan(test.plan, kind);
    }
    test.operand = coerce(operand, kind, item.position);
    return test;
  }

  private static void requireOneColumn(QueryPlan plan, Position position) {
    if (plan.columns.length != 1) {
      throw new BindError(position, "A query used as a value has to return one column");
    }
  }

  /// Query whose only column has another kind
  private static QueryPlan convertedPlan(QueryPlan plan, DataKind kind) {
    auto step = new QueryStep;
    step.plan = plan;
    step.width = 1;
    step.name = "values";
    auto result = new SelectPlan;
    result.source = step;
    result.slotCount = 1;
    result.columns = [ResultColumn(plan.columns[0].name, kind)];
    result.outputs = [
      new ConvertExpression(new SlotExpression(0, 0, 0, plan.columns[0].kind, plan.columns[0].name), DataType.of(kind))
    ];
    return result;
  }

  private T bindSubquery(T : QueryTest)(T test, Query query, Scope scope_) {
    auto inner = new Scope(scope_);
    test.id = nextId;
    test.plan = bindQuery(query, inner);
    test.captured = inner._captured;
    return test;
  }

  private BoundExpression bindCase(CaseExpression item, Scope scope_) {
    BoundExpression operand;
    BoundExpression[] conditions, results;
    if (item.operand is null) {
      foreach (condition; item.conditions) {
        conditions ~= bindCondition(condition, scope_, "WHEN");
      }
    } else {
      auto compared = [bind(item.operand, scope_)];
      foreach (condition; item.conditions) {
        compared ~= bind(condition, scope_);
      }
      unify(compared, [item.operand] ~ item.conditions, "compare");
      operand = compared[0];
      conditions = compared[1 .. $];
    }
    auto sources = item.results.dup;
    foreach (result; item.results) {
      results ~= bind(result, scope_);
    }
    results ~= item.otherwise is null ? new ConstantExpression(Value.init) : bind(item.otherwise, scope_);
    sources ~= item.otherwise is null ? item : item.otherwise;
    const kind = unify(results, sources, "combine");
    return new ChoiceExpression(operand, conditions, results[0 .. $ - 1], results[$ - 1], kind);
  }

  private BoundExpression bindCall(CallExpression call, Scope scope_) {
    AggregateFunction aggregate;
    if (findAggregate(call.name, aggregate)) {
      return bindAggregate(call, aggregate, scope_);
    }
    if (call.isStar || call.isDistinct) {
      throw new BindError(call.position, call.name ~ " is not an aggregate function");
    }
    BoundExpression[] arguments;
    foreach (argument; call.arguments) {
      arguments ~= bind(argument, scope_);
    }
    switch (call.name) {
      case "COALESCE", "IFNULL":
        if (arguments.length == 0) {
          throw new BindError(call.position, call.name ~ " needs at least one argument");
        }
        const kind = unify(arguments, call.arguments, "combine");
        return new CoalesceExpression(arguments, kind);
      case "CURRENT_DATE", "CURRENT_TIMESTAMP", "NOW":
        if (arguments.length) {
          throw new BindError(call.position, call.name ~ " has no arguments");
        }
        return new NowExpression(call.name == "CURRENT_DATE" ? DataKind.date : DataKind.timestamp);
      default:
    }

    auto info = findFunction(call.name);
    if (info is null) {
      throw new BindError(call.position, "Unknown function " ~ call.name);
    }
    return bindNative(call, *info, arguments);
  }

  private BoundExpression bindNative(CallExpression call, const FunctionInfo info, BoundExpression[] arguments) {
    string parameters;
    size_t required = noRow;
    const repeats = info.parameters[$ - 1] == '*';
    foreach (char c; info.parameters) {
      if (c == '?') {
        required = parameters.length;
      } else if (c != '*') {
        parameters ~= c;
      }
    }
    const minimum = required == noRow ? parameters.length : required;
    if (arguments.length < minimum || (!repeats && arguments.length > parameters.length)) {
      throw new BindError(call.position, call.name ~ " needs " ~ (repeats ? "at least " : "") ~ minimum.to!string
          ~ (minimum == parameters.length ? "" : " to " ~ parameters.length.to!string)
          ~ (minimum == 1 && parameters.length == 1 ? " argument" : " arguments"));
    }

    if (parameters[0] == 's') {
      unify(arguments, call.arguments, "compare");
    }
    foreach (i, ref argument; arguments) {
      const parameter = i < parameters.length ? parameters[i] : parameters[$ - 1];
      DataKind kind = argument.kind;
      switch (parameter) {
        case 't': kind = DataKind.text; break;
        case 'i': kind = DataKind.integer; break;
        case 'f': kind = DataKind.floating; break;
        case 'n': kind = kind.isNumeric ? kind : DataKind.decimal; break;
        case 'd': kind = kind.isTemporal ? kind : DataKind.timestamp; break;
        default:
      }
      if (!isImplicit(argument, kind)) {
        throw new BindError(call.arguments[i].position, call.name ~ " needs " ~ kind.nameOf ~ " but found "
            ~ argument.kind.nameOf);
      }
      argument = coerce(argument, kind, call.arguments[i].position);
    }
    if (call.name == "MOD" && !arguments[0].kind.isNumeric && arguments[0].kind != DataKind.none) {
      throw new BindError(call.position, "MOD needs numbers");
    }

    DataKind kind;
    switch (info.result) {
      case 't': kind = DataKind.text; break;
      case 'i': kind = DataKind.integer; break;
      case 'f': kind = DataKind.floating; break;
      default: kind = arguments[0].kind;
    }
    return new CallNative(call.name, info.implementation, info.acceptsNull, arguments, kind);
  }

  private BoundExpression bindAggregate(CallExpression call, AggregateFunction function_, Scope scope_) {
    if (scope_ is null || !scope_._isGrouped || scope_._isInAggregate) {
      throw new BindError(call.position, "Aggregate function " ~ call.name ~ " cannot be used here");
    }
    const maxArguments = function_ == AggregateFunction.concatenation ? 2 : 1;
    if (call.isStar ? function_ != AggregateFunction.count
      : call.arguments.length < 1 || call.arguments.length > maxArguments) {
      throw new BindError(call.position, "Wrong arguments for " ~ call.name);
    }

    const name = canonical(call, scope_);
    size_t index = name.length ? indexOfName(scope_._aggregateNames, name) : noRow;
    DataKind kind;
    if (index == noRow) {
      AggregateCall aggregate;
      aggregate.function_ = function_;
      aggregate.isDistinct = call.isDistinct;
      aggregate.label = toSql(call);
      if (!call.isStar) {
        scope_._isInAggregate = true;
        scope (exit) scope_._isInAggregate = false;
        auto argument = bind(call.arguments[0], scope_);
        if (function_ == AggregateFunction.sum || function_ == AggregateFunction.average) {
          if (!argument.kind.isNumeric && argument.kind != DataKind.none) {
            throw new BindError(call.position, call.name ~ " needs numbers but found " ~ argument.kind.nameOf);
          }
          if (function_ == AggregateFunction.average && argument.kind == DataKind.integer) {
            argument = coerce(argument, DataKind.decimal, call.position);
          }
        } else if (function_ == AggregateFunction.concatenation) {
          argument = coerce(argument, DataKind.text, call.position);
          aggregate.separator = call.arguments.length > 1
            ? coerce(bind(call.arguments[1], scope_), DataKind.text, call.position)
            : new ConstantExpression(Value.ofText(","));
        }
        aggregate.argument = argument;
      }
      index = scope_._aggregates.length;
      scope_._aggregates ~= aggregate;
      scope_._aggregateNames ~= name;
    }
    auto argument = scope_._aggregates[index].argument;
    kind = function_ == AggregateFunction.count ? DataKind.integer : argument.kind;
    return new SlotExpression(0, scope_._tables.length, scope_._groupNames.length + index, kind,
      scope_._aggregates[index].label);
  }

  // Queries

  protected final QueryPlan bindQuery(Query query, Scope scope_) {
    _nesting++;
    const storedCount = _stored.length;
    scope (exit) {
      _nesting--;
      _stored = _stored[0 .. storedCount];
    }
    foreach (ref table; query.commonTables) {
      bindCommonTable(table, query.isRecursive);
    }

    SortKey[] keys;
    auto plan = bindBody(query.content, scope_, query.order, keys);
    if (keys.length == 0 && query.limit is null && query.offset is null) {
      return plan;
    }
    auto result = new OrderPlan;
    result.source = plan;
    result.columns = plan.columns;
    result.keys = keys;
    result.limit = bindCount(query.limit);
    result.offset = bindCount(query.offset);
    return result;
  }

  private BoundExpression bindCount(Expression expression) {
    if (expression is null) {
      return null;
    }
    auto result = bind(expression, null);
    if (result.kind != DataKind.integer && result.kind != DataKind.none) {
      throw new BindError(expression.position, "LIMIT and OFFSET need an integer");
    }
    return result;
  }

  private void bindCommonTable(ref CommonTable table, bool isRecursive) {
    auto stored = new StoredQuery;
    stored.id = nextId;
    stored.name = table.name;

    auto set = cast(SetBody) table.query.content;
    if (isRecursive && set !is null && set.operator == SetOperator.union_ && table.query.commonTables.length == 0
      && table.query.order.length == 0 && table.query.limit is null && table.query.offset is null) {
      SortKey[] keys;
      stored.plan = bindBody(set.left, new Scope(null), null, keys);
      stored.columns = renamed(stored.plan.columns, table.columns, table.position);
      stored.workId = nextId;
      stored.keepsDuplicates = set.keepsDuplicates;

      _stored ~= StoredTable(stored, _nesting);
      stored.recursion = bindBody(set.right, new Scope(null), null, keys);
      _stored = _stored[0 .. $ - 1];
      if (stored.recursion.columns.length != stored.columns.length) {
        throw new BindError(set.right.position, "Both queries of UNION need the same number of columns");
      }
      foreach (i, column; stored.recursion.columns) {
        const wanted = stored.columns[i].kind;
        if (column.kind != wanted && column.kind != DataKind.none
          && !(column.kind.isNumeric && wanted.isNumeric && column.kind < wanted)) {
          throw new BindError(set.right.position, "Column '" ~ stored.columns[i].name ~ "' starts as " ~ wanted.nameOf
              ~ " but the recursion returns " ~ column.kind.nameOf ~ ". Use CAST in the first query");
        }
      }
    } else {
      stored.plan = bindQuery(table.query, new Scope(null));
      stored.columns = renamed(stored.plan.columns, table.columns, table.position);
    }
    _stored ~= StoredTable(stored);
  }

  protected static ResultColumn[] renamed(const ResultColumn[] columns, const string[] names, Position position) {
    if (names.length > columns.length) {
      throw new BindError(position, "The query returns fewer columns than there are names");
    }
    auto result = columns.dup;
    foreach (i, name; names) {
      result[i].name = name;
    }
    return result;
  }

  /// Bind a query without LIMIT. The rows may get additional columns that are only used by the sort keys.
  private QueryPlan bindBody(QueryBody content, Scope scope_, SortItem[] order, out SortKey[] keys) {
    if (auto select = cast(SelectBody) content) {
      return bindSelect(select, scope_, order, keys);
    }
    QueryPlan result;
    if (auto values = cast(ValuesBody) content) {
      result = bindValues(values, scope_);
    } else if (auto nested = cast(NestedBody) content) {
      result = bindQuery(nested.query, scope_);
    } else {
      result = bindSet(cast(SetBody) content, scope_);
    }
    foreach (item; order) {
      const index = findOutput(item.expression, result.columns);
      if (index == noRow) {
        throw new BindError(item.expression.position, "ORDER BY needs the name or number of a result column here");
      }
      keys ~= SortKey(index, item.isDescending, item.nullsFirst);
    }
    return result;
  }

  /// Find a result column by its number or name.
  private static size_t findOutput(const Expression expression, const ResultColumn[] columns) {
    if (auto literal = cast(const LiteralExpression) expression) {
      if (literal.value.kind == DataKind.integer) {
        if (literal.value.integer < 1 || literal.value.integer > columns.length) {
          throw new BindError(expression.position, "There is no result column " ~ literal.value.integer.to!string);
        }
        return cast(size_t) literal.value.integer - 1;
      }
    }
    auto column = cast(const ColumnExpression) expression;
    if (column !is null && column.table.length == 0) {
      foreach (i, ref item; columns) {
        if (isSameName(item.name, column.name)) {
          return i;
        }
      }
    }
    return noRow;
  }

  private QueryPlan bindValues(ValuesBody values, Scope scope_) {
    auto result = new ValuesPlan;
    const width = values.rows[0].length;
    if (width > maxColumns) {
      throw new BindError(values.position, "Too many columns");
    }
    foreach (row; values.rows) {
      if (row.length != width) {
        throw new BindError(row[0].position, "All rows of VALUES need the same number of columns");
      }
      BoundExpression[] items;
      foreach (item; row) {
        items ~= bind(item, scope_);
      }
      result.rows ~= items;
    }
    foreach (column; 0 .. width) {
      BoundExpression[] items;
      Expression[] sources;
      foreach (i, row; result.rows) {
        items ~= row[column];
        sources ~= values.rows[i][column];
      }
      const kind = unify(items, sources, "combine");
      foreach (i, row; result.rows) {
        row[column] = items[i];
      }
      result.columns ~= ResultColumn("column" ~ (column + 1).to!string, kind);
    }
    return result;
  }

  private QueryPlan bindSet(SetBody set, Scope scope_) {
    // Both sides have their own tables, but the same outer query
    SortKey[] keys;
    auto result = new SetPlan;
    result.operator = set.operator;
    result.keepsDuplicates = set.keepsDuplicates;
    result.left = bindSide(set.left, scope_);
    result.right = bindSide(set.right, scope_);
    if (result.left.columns.length != result.right.columns.length) {
      throw new BindError(set.right.position, "Both queries need the same number of columns");
    }
    foreach (i, column; result.left.columns) {
      const other = result.right.columns[i].kind;
      DataKind kind;
      if (!findCommon(new SlotExpression(0, 0, 0, column.kind, null), new SlotExpression(0, 0, 0, other, null), kind)) {
        throw new BindError(set.right.position, "Column " ~ (i + 1).to!string ~ " is " ~ column.kind.nameOf
            ~ " in the first query but " ~ other.nameOf ~ " in the second");
      }
      result.columns ~= ResultColumn(column.name, kind);
    }
    return result;
  }

  private QueryPlan bindSide(QueryBody content, Scope scope_) {
    SortKey[] keys;
    auto inner = new Scope(scope_.outer);
    auto result = bindBody(content, inner, null, keys);
    scope_._captured ~= inner._captured;
    return result;
  }

  private static bool hasAggregate(const Expression expression) {
    AggregateFunction ignored;
    auto call = cast(const CallExpression) expression;
    if (call !is null && findAggregate(call.name, ignored)) {
      return true;
    }
    foreach (child; expression.children) {
      if (hasAggregate(child)) {
        return true;
      }
    }
    return false;
  }

  private QueryPlan bindSelect(SelectBody select, Scope scope_, SortItem[] order, out SortKey[] keys) {
    auto result = new SelectPlan;
    auto node = select.from is null ? null : bindTables(select.from, scope_);
    auto items = expandStars(select.items, scope_);

    BoundExpression[] conditions;
    if (select.where !is null) {
      foreach (condition; conjunctsOf(bindCondition(select.where, scope_, "WHERE"))) {
        if (slotsOf(condition)) {
          conditions ~= condition;
        } else {
          result.conditions ~= condition;
        }
      }
    }
    result.source = node is null ? new SingleStep : planSources(node, conditions);
    result.slotCount = scope_._tables.length + 1;
    result.isDistinct = select.isDistinct;

    // Grouping
    result.isGrouped = select.groups.length > 0 || select.having !is null;
    foreach (item; items) {
      result.isGrouped = result.isGrouped || hasAggregate(item.expression);
    }
    foreach (item; order) {
      result.isGrouped = result.isGrouped || hasAggregate(item.expression);
    }
    if (result.isGrouped) {
      string[] names;
      foreach (group; select.groups) {
        auto source = groupSource(group, items, scope_);
        const name = canonical(source, scope_);
        if (name.length == 0) {
          throw new BindError(group.position, "GROUP BY cannot use a query");
        }
        if (names.canFind(name)) {
          continue;
        }
        auto key = bind(source, scope_);
        names ~= name;
        charge(names.length / 8);
        scope_._groupDepths[source.depth] = true;
        result.groupKeys ~= key;
        scope_._groupKinds ~= key.kind;
      }
      scope_._groupNames = names;
      scope_._isGrouped = true;
    }

    string[] outputNames;
    foreach (i, item; items) {
      auto output = bind(item.expression, scope_);
      result.outputs ~= output;
      outputNames ~= order.length ? canonical(item.expression, scope_) : null;
      result.columns ~= ResultColumn(item.label.length ? item.label : defaultLabel(item.expression, i), output.kind);
    }
    result.having = select.having is null ? null : bindCondition(select.having, scope_, "HAVING");
    foreach (item; order) {
      size_t index = findOutput(item.expression, result.columns);
      if (index == noRow) {
        const name = canonical(item.expression, scope_);
        index = indexOfName(outputNames, name);
        if (index == noRow) {
          if (select.isDistinct) {
            throw new BindError(item.expression.position, "ORDER BY of SELECT DISTINCT can only use result columns");
          }
          index = result.outputs.length;
          result.outputs ~= bind(item.expression, scope_);
          outputNames ~= name;
        }
      }
      keys ~= SortKey(index, item.isDescending, item.nullsFirst);
    }
    result.aggregates = scope_._aggregates;
    return result;
  }

  /// GROUP BY also accepts the number or the label of a result column.
  private Expression groupSource(Expression group, SelectItem[] items, Scope scope_) {
    if (auto literal = cast(LiteralExpression) group) {
      if (literal.value.kind == DataKind.integer) {
        const number = literal.value.integer;
        if (number < 1 || number > items.length) {
          throw new BindError(group.position, "There is no result column " ~ number.to!string);
        }
        return items[cast(size_t) number - 1].expression;
      }
    }
    auto column = cast(ColumnExpression) group;
    if (column !is null && column.table.length == 0) {
      try {
        resolve(column, scope_);
      } catch (BindError error) {
        foreach (item; items) {
          if (isSameName(item.label, column.name)) {
            return item.expression;
          }
        }
        throw error;
      }
    }
    return group;
  }

  private static string defaultLabel(const Expression expression, size_t index) {
    if (auto column = cast(const ColumnExpression) expression) {
      return column.name;
    }
    if (auto call = cast(const CallExpression) expression) {
      return call.name.toLower;
    }
    if (auto conversion = cast(const CastExpression) expression) {
      return defaultLabel(conversion.operand, index);
    }
    return "column" ~ (index + 1).to!string;
  }

  private SelectItem[] expandStars(SelectItem[] items, Scope scope_) {
    SelectItem[] result;
    foreach (item; items) {
      auto star = cast(StarExpression) item.expression;
      if (star is null) {
        result ~= item;
      } else {
        bool isFound;
        foreach (slot, ref table; scope_._tables) {
          if (star.table.length && !isSameName(star.table, table.name)) {
            continue;
          }
          isFound = true;
          charge(table.columns.length);
          foreach (i, ref column; table.columns) {
            if (column.name.length == 0 || (column.isShared && star.table.length == 0)) {
              continue;
            }
            auto expression = new ColumnExpression;
            expression.position = star.position;
            expression.name = column.name;
            expression.isResolved = true;
            expression.slot = slot;
            expression.index = i;
            result ~= SelectItem(expression);
          }
          checkWidth(result.length, star.position);
        }
        if (!isFound) {
          throw new BindError(star.position, star.table.length
              ? "Table '" ~ star.table ~ "' is not part of the query" : "SELECT * needs a FROM clause");
        }
      }
      checkWidth(result.length, item.expression.position);
    }
    return result;
  }

  private static void checkWidth(size_t count, Position position) {
    if (count > maxColumns) {
      throw new BindError(position, "The query has too many columns");
    }
  }

  // Tables of a query

  private SourceNode bindTables(TableReference reference, Scope scope_) {
    if (auto joined = cast(JoinedTable) reference) {
      return bindJoin(joined, scope_);
    }
    if (auto derived = cast(DerivedTable) reference) {
      auto inner = new Scope(scope_.outer);
      auto step = new QueryStep;
      step.plan = bindQuery(derived.query, inner);
      scope_._captured ~= inner._captured;
      addTable(scope_, step, derived.label, renamed(step.plan.columns, derived.columns, derived.position),
        derived.position);
      return new SourceNode(step);
    }

    auto named = cast(NamedTable) reference;
    const label = named.label.length ? named.label : named.name;
    foreach_reverse (ref stored; _stored) {
      if (isSameName(stored.query.name, named.name)) {
        if (stored.recursiveNesting && stored.recursiveNesting != _nesting) {
          throw new BindError(named.position, "A recursive query can only use itself directly in FROM");
        }
        return bindStored(stored.query, stored.recursiveNesting > 0, label, scope_, named.position);
      }
    }
    if (auto view = _catalog.view(named.name)) {
      return bindStored(bindView(view, named.position), false, label, scope_, named.position);
    }
    auto table = findTable(named.name, named.position);
    auto step = new ScanStep;
    step.schema = table.schema;
    addTable(scope_, step, label, table.schema.columns, named.position);
    return new SourceNode(step);
  }

  private SourceNode bindStored(StoredQuery query, bool readsWork, string label, Scope scope_, Position position) {
    auto step = new StoredStep;
    step.query = query;
    step.readsWork = readsWork;
    addTable(scope_, step, label, query.columns, position);
    return new SourceNode(step);
  }

  /// Give a leaf the next slot of the query.
  protected final void addTable(Column)(Scope scope_, LeafStep step, string label, const Column[] columns,
    Position position) {
    foreach (ref table; scope_._tables) {
      if (label.length && isSameName(table.name, label)) {
        throw new BindError(position, "The query uses the name '" ~ label ~ "' twice. Add an alias");
      }
    }
    if (scope_._tables.length >= maxTables) {
      throw new BindError(position, "The query uses too many tables");
    }
    charge(1 + columns.length);
    step.slot = scope_._tables.length;
    step.width = columns.length;
    step.name = label.length ? label : "without a name";
    scope_.add(label, columns);
  }

  protected final CatalogTable findTable(string name, Position position) {
    if (name.toLower in _brokenNames) {
      throw new SkippedStatement;
    }
    auto table = _catalog.table(name);
    if (table is null) {
      throw new BindError(position, _catalog.view(name) is null ? "Table '" ~ name ~ "' does not exist"
          : "'" ~ name ~ "' is a view and cannot be changed");
    }
    _usedNames[name.toLower] = true;
    return table;
  }

  private StoredQuery bindView(CatalogView view, Position position) {
    import std.algorithm : max;

    _usedNames[view.name.toLower] = true;
    _usedViewDepth = max(_usedViewDepth, view.depth + 1);
    if (_usedViewDepth > maxViewDepth) {
      throw new BindError(position, "Views are nested too deeply");
    }
    if (view.plan is null || view.planVersion != _catalog.version_) {
      // The view must not see the common tables of the statement that uses it
      auto stored = _stored;
      auto usedNames = _usedNames;
      _stored = null;
      scope (exit) {
        _stored = stored;
        _usedNames = usedNames;
      }
      auto result = new StoredQuery;
      result.id = nextId;
      result.name = view.name;
      result.plan = bindQuery(view.query, new Scope(null));
      result.columns = renamed(result.plan.columns, view.columns, position);
      view.plan = result;
      view.planVersion = _catalog.version_;
    }
    return view.plan;
  }

  private SourceNode bindJoin(JoinedTable joined, Scope scope_) {
    const first = scope_._tables.length;
    auto left = bindTables(joined.left, scope_);
    const middle = scope_._tables.length;
    auto right = bindTables(joined.right, scope_);

    // A condition can only use the tables of its join
    const visible = scope_._firstVisible;
    scope_._firstVisible = first;
    scope (exit) scope_._firstVisible = visible;
    BoundExpression[] conditions;
    foreach (name; joined.shared_) {
      if (joined.type == JoinType.full) {
        throw new BindError(joined.position, "FULL JOIN needs ON instead of USING");
      }
      auto a = findShared(scope_, name, first, middle, joined.position);
      auto b = findShared(scope_, name, middle, scope_._tables.length, joined.position);
      auto hidden = joined.type == JoinType.right ? a : b;
      scope_._tables[hidden.slot].columns[hidden.index].isShared = true;

      auto condition = new BinaryExpression;
      condition.position = joined.position;
      condition.operator = Operator.equal;
      condition.left = a;
      condition.right = b;
      conditions ~= bind(condition, scope_);
    }
    if (joined.condition !is null) {
      conditions ~= conjunctsOf(bindCondition(joined.condition, scope_, "ON"));
    }
    switch (joined.type) {
      case JoinType.left:
      case JoinType.full:
        return new SourceNode(joined.type, left, right, conditions);
      case JoinType.right:
        return new SourceNode(JoinType.left, right, left, conditions);
      default:
        return new SourceNode(JoinType.inner, left, right, conditions);
    }
  }

  private ColumnExpression findShared(Scope scope_, string name, size_t first, size_t end, Position position) {
    ColumnExpression result;
    foreach (slot; first .. end) {
      charge(1 + scope_._tables[slot].columns.length / 8);
      foreach (i, ref column; scope_._tables[slot].columns) {
        if (!column.isShared && column.name.length && isSameName(column.name, name)) {
          if (result !is null) {
            throw new BindError(position, "Column '" ~ name ~ "' is ambiguous");
          }
          result = new ColumnExpression;
          result.position = position;
          result.table = scope_._tables[slot].name;
          result.name = name;
          result.isResolved = true;
          result.slot = slot;
          result.index = i;
        }
      }
    }
    if (result is null) {
      throw new BindError(position, "Column '" ~ name ~ "' has to exist on both sides of the join");
    }
    return result;
  }
}
