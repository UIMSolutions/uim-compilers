module uim.compilers.java.domain.services.arithmetic;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types;

@safe:

// Number semantics of Java, shared by the constant folder and the virtual machine

/// Conversion that saturates and maps NaN to 0.
long toInteger(double value, long minimum, long maximum) pure nothrow {
  if (value != value) {
    return 0;
  }
  // The maximum of long is not a double, the comparison uses the next larger one
  if (value >= cast(double) maximum) {
    return maximum;
  }
  if (value <= cast(double) minimum) {
    return minimum;
  }
  return cast(long) value;
}

int toInt(double value) pure nothrow {
  return cast(int) toInteger(value, int.min, int.max);
}

long toLong(double value) pure nothrow {
  return toInteger(value, long.min, long.max);
}

/// Remainder with the sign of the dividend.
double remainder(double x, double y) nothrow {
  import core.stdc.math : fmod;

  return (() @trusted => fmod(x, y))();
}

/// Division without the overflow trap of the processor. `y` must not be 0.
long divide(long x, long y) pure nothrow {
  return y == -1 ? 0 - x : x / y;
}

/// ditto
long remainder(long x, long y) pure nothrow {
  return y == -1 ? 0 : x % y;
}

bool compare(T)(Comparison comparison, T x, T y) pure nothrow {
  final switch (comparison) {
    case Comparison.less: return x < y;
    case Comparison.lessOrEqual: return x <= y;
    case Comparison.greater: return x > y;
    case Comparison.greaterOrEqual: return x >= y;
    case Comparison.equal: return x == y;
    case Comparison.notEqual: return x != y;
  }
}

/// Convert a constant to a primitive type or String.
Constant convert(Constant value, Type target) {
  if (!value.isDefined || value.isText || value.kind == TypeKind.boolean) {
    const fits = value.isText ? target.isString : target.isBoolean;
    return fits ? value : Constant.init;
  }
  if (!target.isNumeric) {
    return Constant.init;
  }
  if (target.kind == TypeKind.double_) {
    return Constant.of(TypeKind.double_, value.asDouble);
  }
  if (target.kind == TypeKind.float_) {
    const float result = value.isFloating ? cast(float) value.floating : cast(float) value.integer;
    return Constant.of(TypeKind.float_, cast(double) result);
  }
  long number = value.integer;
  if (value.isFloating) {
    number = target.kind == TypeKind.long_ ? toLong(value.floating) : toInt(value.floating);
  }
  switch (target.kind) with (TypeKind) {
    case byte_: number = cast(byte) number; break;
    case short_: number = cast(short) number; break;
    case char_: number = cast(ushort) number; break;
    case int_: number = cast(int) number; break;
    default:
  }
  return Constant.of(target.kind, number);
}

/// Evaluate a unary operator, `type` is the promoted type of the operand.
Constant foldUnary(UnaryOperator operator, Constant operand, Type type) {
  if (!operand.isDefined) {
    return Constant.init;
  }
  if (operator == UnaryOperator.not) {
    return operand.kind == TypeKind.boolean ? Constant.of(!operand.isTrue) : Constant.init;
  }
  auto value = convert(operand, type);
  if (!value.isDefined) {
    return value;
  }
  switch (operator) with (UnaryOperator) {
    case plus: return value;
    case negate:
      return type.isFloating ? Constant.of(type.kind, -value.floating)
        : convert(Constant.of(TypeKind.long_, 0 - value.integer), type);
    case complement: return Constant.of(type.kind, ~value.integer);
    default: return Constant.init;
  }
}

/// Evaluate a binary operator, `type` is the common type of the operands.
Constant foldBinary(BinaryOperator operator, Constant left, Constant right, Type type) {
  if (!left.isDefined || !right.isDefined) {
    return Constant.init;
  }
  with (BinaryOperator) {
    if (type.isBoolean) {
      const x = left.isTrue;
      const y = right.isTrue;
      switch (operator) {
        case conditionalAnd, and: return Constant.of(x && y);
        case conditionalOr, or: return Constant.of(x || y);
        case xor, notEqual: return Constant.of(x != y);
        case equal: return Constant.of(x == y);
        default: return Constant.init;
      }
    }
    if (type.isString) {
      // Equal constants are the same object
      switch (operator) {
        case add: return Constant.of(constantText(left) ~ constantText(right));
        case equal: return Constant.of(left.text == right.text);
        case notEqual: return Constant.of(left.text != right.text);
        default: return Constant.init;
      }
    }
    if (!type.isNumeric) {
      return Constant.init;
    }
    if (operator == shiftLeft || operator == shiftRight || operator == shiftRightUnsigned) {
      const isLong = type.kind == TypeKind.long_;
      const x = left.integer;
      const count = cast(uint) right.integer & (isLong ? 63 : 31);
      long result;
      if (operator == shiftLeft) {
        result = x << count;
      } else if (operator == shiftRight) {
        result = x >> count;
      } else {
        result = isLong ? cast(long)(cast(ulong) x >>> count) : cast(uint) x >>> count;
      }
      return Constant.of(type.kind, isLong ? result : cast(int) result);
    }
    const l = convert(left, type);
    const r = convert(right, type);
    if (operator >= less && operator <= notEqual) {
      const comparison = cast(Comparison)(operator - less);
      return Constant.of(type.isFloating ? compare(comparison, l.floating, r.floating)
          : compare(comparison, l.integer, r.integer));
    }
    if (type.isFloating) {
      double result;
      switch (operator) {
        case add: result = l.floating + r.floating; break;
        case subtract: result = l.floating - r.floating; break;
        case multiply: result = l.floating * r.floating; break;
        case divide: result = l.floating / r.floating; break;
        case BinaryOperator.remainder: result = .remainder(l.floating, r.floating); break;
        default: return Constant.init;
      }
      return convert(Constant.of(TypeKind.double_, result), type);
    }
    long result;
    switch (operator) {
      case add: result = l.integer + r.integer; break;
      case subtract: result = l.integer - r.integer; break;
      case multiply: result = l.integer * r.integer; break;
      case BinaryOperator.divide, BinaryOperator.remainder:
        if (r.integer == 0) {
          return Constant.init;
        }
        result = operator == BinaryOperator.divide ? .divide(l.integer, r.integer) : .remainder(l.integer, r.integer);
        break;
      case and: result = l.integer & r.integer; break;
      case or: result = l.integer | r.integer; break;
      case xor: result = l.integer ^ r.integer; break;
      default: return Constant.init;
    }
    return convert(Constant.of(TypeKind.long_, result), type);
  }
}

private wstring constantText(Constant value) {
  import uim.compilers.java.domain.services.texts : primitiveText;

  return value.isText ? value.text : primitiveText(value.kind, value.integer, value.floating);
}

unittest {
  assert(toInt(double.nan) == 0 && toInt(1e10) == int.max && toLong(-1e30) == long.min && toInt(-1.9) == -1);
  assert(divide(long.min, -1) == long.min && remainder(-7, 3) == -1);
  auto product = foldBinary(BinaryOperator.multiply, Constant.of(TypeKind.int_, 1L << 30), Constant.of(TypeKind.int_, 4L), intType);
  assert(product.integer == 0);
  assert(foldBinary(BinaryOperator.shiftRightUnsigned, Constant.of(TypeKind.int_, -1L), Constant.of(TypeKind.int_, 28L), intType).integer == 15);
  assert(!foldBinary(BinaryOperator.divide, Constant.of(TypeKind.int_, 1L), Constant.of(TypeKind.int_, 0L), intType).isDefined);
}
