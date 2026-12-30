module uim.compilers.sql.domain.services.aggregates;

import std.algorithm : among;
import std.array : Appender;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.numbers;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.types;

@safe:

enum AggregateFunction {
  count,
  sum,
  average,
  minimum,
  maximum,
  concatenation
}

/// Returns false if this is not the name of an aggregate function.
bool findAggregate(string name, out AggregateFunction result) {
  switch (name) {
    case "COUNT": result = AggregateFunction.count; return true;
    case "SUM": result = AggregateFunction.sum; return true;
    case "AVG": result = AggregateFunction.average; return true;
    case "MIN": result = AggregateFunction.minimum; return true;
    case "MAX": result = AggregateFunction.maximum; return true;
    case "STRING_AGG", "GROUP_CONCAT": result = AggregateFunction.concatenation; return true;
    default: return false;
  }
}

/// Aggregate function in a query
struct AggregateCall {
  AggregateFunction function_;
  BoundExpression argument;  /// null for COUNT(*)
  BoundExpression separator; /// Only for concatenations
  bool isDistinct;
  string label;
}

/// Intermediate result of one aggregate function for one group
struct AggregateState {
  private long _count;
  private Value _value;
  private Appender!string _text;
  private bool[RowKey] _seen;

  void add(ref AggregateCall call, Frame frame) {
    if (call.argument is null) {
      _count++;
      return;
    }
    const value = call.argument.evaluate(frame);
    if (value.isNull) {
      return;
    }
    if (call.isDistinct) {
      const key = RowKey([value]);
      if (key in _seen) {
        return;
      }
      frame.session.hold([value]);
      _seen[key] = true;
    }
    _count++;
    final switch (call.function_) {
      case AggregateFunction.count:
        break;
      case AggregateFunction.sum:
      case AggregateFunction.average:
        _value = _count == 1 ? value : calculate(Operator.add, _value, value);
        break;
      case AggregateFunction.minimum:
        if (_count == 1 || compareValues(value, _value) < 0) {
          _value = value;
        }
        break;
      case AggregateFunction.maximum:
        if (_count == 1 || compareValues(value, _value) > 0) {
          _value = value;
        }
        break;
      case AggregateFunction.concatenation:
        const separator = _count == 1 ? Value.init : call.separator.evaluate(frame);
        if (_text.data.length + separator.text.length + value.text.length > frame.session.limits.maxTextBytes) {
          frame.session.checkLength(ulong.max);
        }
        // Texts are part of the memory that the groups use
        frame.session.hold((separator.text.length + value.text.length) / Value.sizeof);
        _text ~= separator.text;
        _text ~= value.text;
    }
  }

  Value result(const ref AggregateCall call) const {
    if (call.function_ == AggregateFunction.count) {
      return Value.ofInteger(_count);
    }
    if (_count == 0) {
      return Value.init;
    }
    if (call.function_ == AggregateFunction.average) {
      return calculate(Operator.divide, _value, convert(Value.ofInteger(_count), _value.kind));
    }
    return call.function_ == AggregateFunction.concatenation ? Value.ofText(_text.data) : _value;
  }
}
