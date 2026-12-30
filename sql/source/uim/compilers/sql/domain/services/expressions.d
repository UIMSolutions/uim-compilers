/// Expressions with resolved names and types, ready for the evaluation.
module uim.compilers.sql.domain.services.expressions;

import std.algorithm : map;
import std.array : join;
import std.conv : to;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.numbers;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.types;

@safe:

abstract class BoundExpression {
  DataKind kind;

  abstract Value evaluate(Frame frame);

  /// Direct operands
  BoundExpression[] children() {
    return null;
  }

  /// Does the value only depend on the operands?
  bool isPure() const {
    return true;
  }

  /// SQL-like text for execution plans
  abstract override string toString() const;
}

private string operandText(const BoundExpression item) {
  const text = item.toString;
  return cast(const CompareExpression) item || cast(const LogicExpression) item || cast(const ArithmeticExpression) item
    || cast(const NotExpression) item ? "(" ~ text ~ ")" : text;
}

private string listText(const BoundExpression[] items) {
  return items.map!(item => item.toString).join(", ");
}

final class ConstantExpression : BoundExpression {
  Value value;

  this(Value value) {
    this.value = value;
    kind = value.kind;
  }

  override Value evaluate(Frame frame) {
    return value;
  }

  override string toString() const {
    return toLiteral(value);
  }
}

/// Column of a current row
final class SlotExpression : BoundExpression {
  uint level; /// 0 is the query of the expression, 1 the query around it
  size_t slot;
  size_t column;
  string label;

  this(uint level, size_t slot, size_t column, DataKind kind, string label) {
    this.level = level;
    this.slot = slot;
    this.column = column;
    this.kind = kind;
    this.label = label;
  }

  override Value evaluate(Frame frame) {
    foreach (_; 0 .. level) {
      frame = frame.outer;
    }
    return frame.tuples[slot][column];
  }

  override bool isPure() const {
    return false;
  }

  override string toString() const {
    return label;
  }
}

final class NegateExpression : BoundExpression {
  BoundExpression operand;

  this(BoundExpression operand) {
    this.operand = operand;
    kind = operand.kind;
  }

  override Value evaluate(Frame frame) {
    const value = operand.evaluate(frame);
    return value.isNull ? value : negated(value);
  }

  override BoundExpression[] children() {
    return [operand];
  }

  override string toString() const {
    return "-" ~ operandText(operand);
  }
}

final class NotExpression : BoundExpression {
  BoundExpression operand;

  this(BoundExpression operand) {
    this.operand = operand;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    const value = operand.evaluate(frame);
    return value.isNull ? value : Value.ofBoolean(!value.integer);
  }

  override BoundExpression[] children() {
    return [operand];
  }

  override string toString() const {
    return "NOT " ~ operandText(operand);
  }
}

/// Both operands have the kind of the result.
final class ArithmeticExpression : BoundExpression {
  Operator operator;
  BoundExpression left;
  BoundExpression right;

  this(Operator operator, BoundExpression left, BoundExpression right) {
    this.operator = operator;
    this.left = left;
    this.right = right;
    kind = left.kind;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    const a = left.evaluate(frame), b = right.evaluate(frame);
    if (a.isNull || b.isNull) {
      return Value.init;
    }
    if (operator == Operator.concatenate) {
      frame.session.checkLength(a.text.length + b.text.length);
      return Value.ofText(a.text ~ b.text);
    }
    return calculate(operator, a, b);
  }

  override BoundExpression[] children() {
    return [left, right];
  }

  override string toString() const {
    return operandText(left) ~ " " ~ operator.symbolOf ~ " " ~ operandText(right);
  }
}

/// `date + days`, `date - days` or `date - date`
final class DateExpression : BoundExpression {
  BoundExpression left;
  BoundExpression right;
  bool isNegative;

  this(BoundExpression left, BoundExpression right, bool isNegative) {
    this.left = left;
    this.right = right;
    this.isNegative = isNegative;
    kind = right.kind == DataKind.date ? DataKind.integer : DataKind.date;
  }

  override Value evaluate(Frame frame) {
    import uim.compilers.sql.domain.services.calendar : dateOfDay;

    const a = left.evaluate(frame), b = right.evaluate(frame);
    if (a.isNull || b.isNull) {
      return Value.init;
    }
    if (kind == DataKind.integer) {
      return Value.ofInteger(a.integer - b.integer);
    }
    const days = calculate(isNegative ? Operator.subtract : Operator.add, Value.ofInteger(a.integer), b);
    return dateOfDay(days.integer);
  }

  override BoundExpression[] children() {
    return [left, right];
  }

  override string toString() const {
    return operandText(left) ~ (isNegative ? " - " : " + ") ~ operandText(right);
  }
}

/// Comparison of two operands of the same kind
final class CompareExpression : BoundExpression {
  Operator operator;
  BoundExpression left;
  BoundExpression right;

  this(Operator operator, BoundExpression left, BoundExpression right) {
    this.operator = operator;
    this.left = left;
    this.right = right;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    const a = left.evaluate(frame), b = right.evaluate(frame);
    if (operator == Operator.distinctFrom || operator == Operator.notDistinctFrom) {
      const isSame = a.isNull || b.isNull ? a.isNull && b.isNull : compareValues(a, b) == 0;
      return Value.ofBoolean(isSame == (operator == Operator.notDistinctFrom));
    }
    if (a.isNull || b.isNull) {
      return Value.init;
    }
    const order = compareValues(a, b);
    bool result;
    switch (operator) {
      case Operator.equal: result = order == 0; break;
      case Operator.notEqual: result = order != 0; break;
      case Operator.less: result = order < 0; break;
      case Operator.lessEqual: result = order <= 0; break;
      case Operator.greater: result = order > 0; break;
      default: result = order >= 0;
    }
    return Value.ofBoolean(result);
  }

  override BoundExpression[] children() {
    return [left, right];
  }

  override string toString() const {
    return operandText(left) ~ " " ~ operator.symbolOf ~ " " ~ operandText(right);
  }
}

/// AND or OR with three-valued logic
final class LogicExpression : BoundExpression {
  bool isAnd;
  BoundExpression left;
  BoundExpression right;

  this(bool isAnd, BoundExpression left, BoundExpression right) {
    this.isAnd = isAnd;
    this.left = left;
    this.right = right;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    const a = left.evaluate(frame);
    // FALSE decides AND, TRUE decides OR
    if (!a.isNull && (a.integer != 0) != isAnd) {
      return a;
    }
    const b = right.evaluate(frame);
    if (!b.isNull && (b.integer != 0) != isAnd) {
      return b;
    }
    return a.isNull ? a : b;
  }

  override BoundExpression[] children() {
    return [left, right];
  }

  override string toString() const {
    return operandText(left) ~ (isAnd ? " AND " : " OR ") ~ operandText(right);
  }
}

/// `IS [NOT] NULL`, `TRUE` or `FALSE`
final class IsExpression : BoundExpression {
  BoundExpression operand;
  Value tested;
  bool isNegated;

  this(BoundExpression operand, Value tested, bool isNegated) {
    this.operand = operand;
    this.tested = tested;
    this.isNegated = isNegated;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    const value = operand.evaluate(frame);
    const matches = tested.isNull ? value.isNull : !value.isNull && value.integer == tested.integer;
    return Value.ofBoolean(matches != isNegated);
  }

  override BoundExpression[] children() {
    return [operand];
  }

  override string toString() const {
    return operandText(operand) ~ (isNegated ? " IS NOT " : " IS ") ~ toLiteral(tested);
  }
}

final class BetweenTest : BoundExpression {
  BoundExpression operand;
  BoundExpression low;
  BoundExpression high;

  this(BoundExpression operand, BoundExpression low, BoundExpression high) {
    this.operand = operand;
    this.low = low;
    this.high = high;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    const value = operand.evaluate(frame);
    const a = low.evaluate(frame), b = high.evaluate(frame);
    if (value.isNull) {
      return value;
    }
    if ((!a.isNull && compareValues(value, a) < 0) || (!b.isNull && compareValues(value, b) > 0)) {
      return Value.ofBoolean(false);
    }
    return a.isNull || b.isNull ? Value.init : Value.ofBoolean(true);
  }

  override BoundExpression[] children() {
    return [operand, low, high];
  }

  override string toString() const {
    return operandText(operand) ~ " BETWEEN " ~ operandText(low) ~ " AND " ~ operandText(high);
  }
}

final class LikeTest : BoundExpression {
  BoundExpression operand;
  BoundExpression pattern;
  BoundExpression escape; /// null if not given
  bool ignoresCase;

  this(BoundExpression operand, BoundExpression pattern, BoundExpression escape, bool ignoresCase) {
    this.operand = operand;
    this.pattern = pattern;
    this.escape = escape;
    this.ignoresCase = ignoresCase;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    import std.uni : toLower;

    const text = operand.evaluate(frame), wanted = pattern.evaluate(frame);
    const escaping = escape is null ? Value.ofText("") : escape.evaluate(frame);
    if (text.isNull || wanted.isNull || escaping.isNull) {
      return Value.init;
    }
    // The worst case compares the whole pattern at every character
    frame.session.step(1 + text.text.length / 64 * (wanted.text.length / 4 + 1));
    return Value.ofBoolean(ignoresCase ? matches(text.text.toLower, wanted.text.toLower, escaping.text.toLower)
        : matches(text.text, wanted.text, escaping.text));
  }

  /// `%` matches any text and `_` one character.
  static bool matches(string text, string pattern, string escape) {
    import std.string : startsWith;
    import std.utf : stride;

    size_t i, p;
    size_t retryText = size_t.max, retryPattern;
    while (true) {
      if (p < pattern.length) {
        if (escape.length && pattern[p .. $].startsWith(escape)) {
          const start = p + escape.length;
          if (start >= pattern.length) {
            throw new SqlRuntimeException("The pattern ends with the escape character");
          }
          const length = stride(pattern, start);
          if (text[i .. $].startsWith(pattern[start .. start + length])) {
            i += length;
            p = start + length;
            continue;
          }
        } else if (pattern[p] == '%') {
          retryText = i;
          retryPattern = ++p;
          continue;
        } else if (i < text.length && (pattern[p] == '_' || pattern[p] == text[i])) {
          i += pattern[p] == '_' ? stride(text, i) : 1;
          p++;
          continue;
        }
      } else if (i == text.length) {
        return true;
      }
      // Let the last % match one more character
      if (retryText >= text.length) {
        return false;
      }
      retryText += stride(text, retryText);
      i = retryText;
      p = retryPattern;
    }
  }

  override BoundExpression[] children() {
    return escape is null ? [operand, pattern] : [operand, pattern, escape];
  }

  override string toString() const {
    return operandText(operand) ~ (ignoresCase ? " ILIKE " : " LIKE ") ~ operandText(pattern)
      ~ (escape is null ? "" : " ESCAPE " ~ operandText(escape));
  }
}

unittest {
  alias matches = LikeTest.matches;
  assert(matches("hello", "h%o", "") && matches("hello", "%", "") && matches("", "%%", "") && matches("aXbXc", "%X%c", ""));
  assert(!matches("hello", "h%x", "") && !matches("", "_", "") && !matches("ab", "a", ""));
  assert(matches("äb", "_b", "") && matches("50%", "50!%", "!") && !matches("500", "50!%", "!"));
  assert(matches("aab", "%ab", ""));
}

/// `x IN (1, 2, 3)`
final class InListTest : BoundExpression {
  BoundExpression operand;
  BoundExpression[] items;
  private bool[RowKey] _constants; // used if all items are constant
  private bool _hasNull;

  this(BoundExpression operand, BoundExpression[] items) {
    this.operand = operand;
    this.items = items;
    kind = DataKind.boolean;
    bool[RowKey] constants;
    foreach (item; items) {
      auto constant = cast(ConstantExpression) item;
      if (constant is null) {
        return;
      }
      _hasNull = _hasNull || constant.value.isNull;
      constants[RowKey([constant.value])] = true;
    }
    _constants = constants;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    const value = operand.evaluate(frame);
    if (value.isNull) {
      return value;
    }
    if (_constants !is null) {
      return RowKey([value]) in _constants ? Value.ofBoolean(true) : _hasNull ? Value.init : Value.ofBoolean(false);
    }
    bool hasNull;
    foreach (item; items) {
      frame.session.step();
      const candidate = item.evaluate(frame);
      if (candidate.isNull) {
        hasNull = true;
      } else if (compareValues(value, candidate) == 0) {
        return Value.ofBoolean(true);
      }
    }
    return hasNull ? Value.init : Value.ofBoolean(false);
  }

  override BoundExpression[] children() {
    return [operand] ~ items;
  }

  override string toString() const {
    return operandText(operand) ~ " IN (" ~ listText(items) ~ ")";
  }
}

/// Base of the expressions with a query
abstract class QueryTest : BoundExpression {
  uint id;
  QueryPlan plan;
  SlotExpression[] captured; /// Columns of outer queries used inside, relative to the query of this expression

  /// The result is always the same if no outer columns are used.
  final bool isConstant() const {
    return captured.length == 0;
  }

  override bool isPure() const {
    return false;
  }

  private string planText() const {
    return "subquery " ~ id.to!string;
  }
}

final class ExistsTest : QueryTest {
  this() {
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    auto session = frame.session;
    if (isConstant) {
      if (auto known = id in session.scalars) {
        return *known;
      }
    }
    session.step();
    bool found;
    plan.run(session, frame, (const(Value)[] row) {
      found = true;
      return false;
    });
    const result = Value.ofBoolean(found);
    if (isConstant) {
      session.scalars[id] = result;
    }
    return result;
  }

  override string toString() const {
    return "EXISTS (" ~ planText ~ ")";
  }
}

/// Query with one column and at most one row
final class ScalarQuery : QueryTest {
  override Value evaluate(Frame frame) {
    auto session = frame.session;
    if (isConstant) {
      if (auto known = id in session.scalars) {
        return *known;
      }
    }
    session.step();
    Value result;
    bool found;
    plan.run(session, frame, (const(Value)[] row) {
      if (found) {
        throw new SqlRuntimeException("A query used as a value returned more than one row");
      }
      found = true;
      result = row[0];
      return true;
    });
    if (isConstant) {
      session.scalars[id] = result;
    }
    return result;
  }

  override string toString() const {
    return "(" ~ planText ~ ")";
  }
}

/// `x IN (SELECT ...)`. Operand and column have the same kind.
final class InQueryTest : QueryTest {
  BoundExpression operand;

  this(BoundExpression operand) {
    this.operand = operand;
    kind = DataKind.boolean;
  }

  override Value evaluate(Frame frame) {
    auto session = frame.session;
    session.step();
    const value = operand.evaluate(frame);
    if (isConstant) {
      auto set = id in session.sets;
      if (set is null) {
        bool[RowKey] keys;
        plan.run(session, frame, (const(Value)[] row) {
          const key = RowKey(row);
          if (key !in keys) {
            session.holdBuffered(row);
            keys[key] = true;
          }
          return true;
        });
        session.sets[id] = keys;
        set = id in session.sets;
      }
      if (set.length == 0) {
        return Value.ofBoolean(false);
      }
      if (value.isNull) {
        return value;
      }
      return RowKey([value]) in *set ? Value.ofBoolean(true)
        : RowKey([Value.init]) in *set ? Value.init : Value.ofBoolean(false);
    }

    bool hasNull, found;
    plan.run(session, frame, (const(Value)[] row) {
      if (value.isNull || row[0].isNull) {
        hasNull = true;
      } else if (compareValues(value, row[0]) == 0) {
        found = true;
      }
      return !found;
    });
    return found ? Value.ofBoolean(true) : hasNull ? Value.init : Value.ofBoolean(false);
  }

  override BoundExpression[] children() {
    return [operand];
  }

  override string toString() const {
    return operandText(operand) ~ " IN (" ~ planText ~ ")";
  }
}

/// CASE. With an operand, the conditions are values of the same kind.
final class ChoiceExpression : BoundExpression {
  BoundExpression operand; /// null for conditions
  BoundExpression[] conditions;
  BoundExpression[] results;
  BoundExpression otherwise;

  this(BoundExpression operand, BoundExpression[] conditions, BoundExpression[] results, BoundExpression otherwise,
    DataKind kind) {
    this.operand = operand;
    this.conditions = conditions;
    this.results = results;
    this.otherwise = otherwise;
    this.kind = kind;
  }

  override Value evaluate(Frame frame) {
    const value = operand is null ? Value.init : operand.evaluate(frame);
    foreach (i, condition; conditions) {
      frame.session.step();
      const candidate = condition.evaluate(frame);
      if (operand is null ? candidate.isTrue
        : !value.isNull && !candidate.isNull && compareValues(value, candidate) == 0) {
        return results[i].evaluate(frame);
      }
    }
    return otherwise.evaluate(frame);
  }

  override BoundExpression[] children() {
    return (operand is null ? [] : [operand]) ~ conditions ~ results ~ otherwise;
  }

  override string toString() const {
    string result = operand is null ? "CASE" : "CASE " ~ operand.toString;
    foreach (i, condition; conditions) {
      result ~= " WHEN " ~ condition.toString ~ " THEN " ~ results[i].toString;
    }
    return result ~ " ELSE " ~ otherwise.toString ~ " END";
  }
}

final class CoalesceExpression : BoundExpression {
  BoundExpression[] items;

  this(BoundExpression[] items, DataKind kind) {
    this.items = items;
    this.kind = kind;
  }

  override Value evaluate(Frame frame) {
    foreach (item; items) {
      frame.session.step();
      const value = item.evaluate(frame);
      if (!value.isNull) {
        return value;
      }
    }
    return Value.init;
  }

  override BoundExpression[] children() {
    return items;
  }

  override string toString() const {
    return "COALESCE(" ~ listText(items) ~ ")";
  }
}

final class ConvertExpression : BoundExpression {
  BoundExpression operand;
  DataType type;

  this(BoundExpression operand, DataType type) {
    this.operand = operand;
    this.type = type;
    kind = type.kind;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    const value = convert(operand.evaluate(frame), type);
    frame.session.checkLength(value.text.length);
    return value;
  }

  override BoundExpression[] children() {
    return [operand];
  }

  override string toString() const {
    return "CAST(" ~ operand.toString ~ " AS " ~ type.name ~ ")";
  }
}

/// CURRENT_DATE or CURRENT_TIMESTAMP, the same for the whole script
final class NowExpression : BoundExpression {
  this(DataKind kind) {
    this.kind = kind;
  }

  override Value evaluate(Frame frame) {
    const now = frame.session.now;
    if (now.isNull) {
      throw new SqlRuntimeException("The current time is not available");
    }
    return convert(now, kind);
  }

  override bool isPure() const {
    return false;
  }

  override string toString() const {
    return kind == DataKind.date ? "CURRENT_DATE" : "CURRENT_TIMESTAMP";
  }
}

alias NativeFunction = Value function(const(Value)[] arguments, Session session) @safe;

/// Call of a built-in function. The result is NULL if an argument is NULL, unless the function accepts it.
final class CallNative : BoundExpression {
  string name;
  NativeFunction implementation;
  bool acceptsNull;
  BoundExpression[] arguments;

  this(string name, NativeFunction implementation, bool acceptsNull, BoundExpression[] arguments, DataKind kind) {
    this.name = name;
    this.implementation = implementation;
    this.acceptsNull = acceptsNull;
    this.arguments = arguments;
    this.kind = kind;
  }

  override Value evaluate(Frame frame) {
    frame.session.step();
    Value[4] buffer;
    // No function keeps its arguments
    auto values = arguments.length <= buffer.length ? (() @trusted => buffer[0 .. arguments.length])()
      : new Value[arguments.length];
    foreach (i, argument; arguments) {
      values[i] = argument.evaluate(frame);
      if (values[i].isNull && !acceptsNull) {
        return Value.init;
      }
    }
    return implementation(values, frame.session);
  }

  override BoundExpression[] children() {
    return arguments;
  }

  override string toString() const {
    return name ~ "(" ~ listText(arguments) ~ ")";
  }
}
