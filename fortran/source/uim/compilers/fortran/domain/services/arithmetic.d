module uim.compilers.fortran.domain.services.arithmetic;

import core.checkedint : adds, muls, subs;
import std.math : isFinite, pow, trunc;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types.value;

@safe:

// Number semantics shared by the constant folder and the virtual machine.

private long checked(long value, bool overflow) pure {
  if (overflow) {
    throw new FortranRuntimeException("Integer overflow");
  }
  return value;
}

/// Reject infinity and NaN, they are always the result of a mistake here.
double checked(double value) pure {
  if (!isFinite(value)) {
    throw new FortranRuntimeException("Floating-point overflow");
  }
  return value;
}

long add(long left, long right) pure {
  bool overflow;
  const result = adds(left, right, overflow);
  return checked(result, overflow);
}

long subtract(long left, long right) pure {
  bool overflow;
  const result = subs(left, right, overflow);
  return checked(result, overflow);
}

long multiply(long left, long right) pure {
  bool overflow;
  const result = muls(left, right, overflow);
  return checked(result, overflow);
}

double add(double left, double right) pure {
  return checked(left + right);
}

double subtract(double left, double right) pure {
  return checked(left - right);
}

double multiply(double left, double right) pure {
  return checked(left * right);
}

long divide(long left, long right) pure {
  if (right == 0) {
    throw new FortranRuntimeException("Division by zero");
  }
  return right == -1 ? subtract(0, left) : left / right;
}

double divide(double left, double right) pure {
  if (right == 0) {
    throw new FortranRuntimeException("Division by zero");
  }
  return checked(left / right);
}

/// Remainder with the sign of the dividend (MOD).
long integerRemainder(long left, long right) pure {
  if (right == 0) {
    throw new FortranRuntimeException("Division by zero");
  }
  return right == -1 ? 0 : left % right;
}

long power(long base, long exponent) pure {
  if (exponent < 0) {
    if (base == 0) {
      throw new FortranRuntimeException("Division by zero");
    }
    return base == 1 ? 1 : base == -1 ? (exponent % 2 ? -1 : 1) : 0;
  }
  long result = 1;
  while (true) {
    if (exponent & 1) {
      result = multiply(result, base);
    }
    exponent >>= 1;
    if (exponent == 0) {
      return result;
    }
    base = multiply(base, base);
  }
}

double power(double base, long exponent) pure {
  if (base == 0 && exponent < 0) {
    throw new FortranRuntimeException("Division by zero");
  }
  return checked(pow(base, cast(double) exponent));
}

double power(double base, double exponent) pure {
  if (base == 0 && exponent < 0) {
    throw new FortranRuntimeException("Division by zero");
  }
  if (base < 0) {
    throw new FortranRuntimeException("A negative number cannot be raised to a REAL power");
  }
  return checked(pow(base, exponent));
}

/// Convert towards zero.
long truncate(double value) pure {
  const result = trunc(value);
  if (!(result >= -0x1p63 && result < 0x1p63)) {
    throw new FortranRuntimeException("Integer overflow");
  }
  return cast(long) result;
}

private bool holds(T)(Comparison comparison, T left, T right) pure nothrow @nogc {
  final switch (comparison) {
    case Comparison.equal: return left == right;
    case Comparison.notEqual: return left != right;
    case Comparison.less: return left < right;
    case Comparison.lessEqual: return left <= right;
    case Comparison.greater: return left > right;
    case Comparison.greaterEqual: return left >= right;
  }
}

/// Evaluate a relational operator on two values of the same type.
bool compare(Comparison comparison, DataType type, const ref Value left, const ref Value right) pure nothrow @nogc {
  final switch (type) {
    case DataType.integer, DataType.logical: return holds(comparison, left.integer, right.integer);
    case DataType.real_: return holds(comparison, left.real_, right.real_);
    case DataType.text: return holds(comparison, compareTexts(left.text, right.text), 0);
  }
}

/// The comparison that holds exactly when the given one does not.
Comparison opposite(Comparison comparison) pure nothrow @nogc {
  final switch (comparison) {
    case Comparison.equal: return Comparison.notEqual;
    case Comparison.notEqual: return Comparison.equal;
    case Comparison.less: return Comparison.greaterEqual;
    case Comparison.lessEqual: return Comparison.greater;
    case Comparison.greater: return Comparison.lessEqual;
    case Comparison.greaterEqual: return Comparison.less;
  }
}

/// Is this a relational operator?
bool toComparison(string operator, out Comparison comparison) pure nothrow @nogc {
  switch (operator) {
    case "==": comparison = Comparison.equal; return true;
    case "/=": comparison = Comparison.notEqual; return true;
    case "<": comparison = Comparison.less; return true;
    case "<=": comparison = Comparison.lessEqual; return true;
    case ">": comparison = Comparison.greater; return true;
    case ">=": comparison = Comparison.greaterEqual; return true;
    default: return false;
  }
}

unittest {
  import std.exception : assertThrown;

  assert(divide(-7L, 2L) == -3 && integerRemainder(-7, 3) == -1 && integerRemainder(long.min, -1) == 0);
  assert(power(2L, 10L) == 1024 && power(2L, -1L) == 0 && power(-1L, -3L) == -1 && power(3L, 39L) > 0);
  assert(power(2.0, -1L) == 0.5 && power(-2.0, 3L) == -8);
  assert(truncate(-2.9) == -2);
  assertThrown!FortranRuntimeException(add(long.max, 1));
  assertThrown!FortranRuntimeException(divide(long.min, -1L));
  assertThrown!FortranRuntimeException(power(10L, 19L));
  assertThrown!FortranRuntimeException(divide(1.0, 0.0));
  assertThrown!FortranRuntimeException(power(-8.0, 0.5));
  assertThrown!FortranRuntimeException(truncate(1e19));
  assertThrown!FortranRuntimeException(truncate(double.nan));
}
