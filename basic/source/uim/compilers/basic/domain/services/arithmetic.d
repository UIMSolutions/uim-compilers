module uim.compilers.basic.domain.services.arithmetic;

import std.math : floor, isFinite, pow, trunc;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.exceptions;

@safe:

// Number semantics shared by the constant folder and the virtual machine.

/// Reject infinity and NaN, BASIC has no notion of them.
double checked(double value) pure {
  if (!isFinite(value)) {
    throw new BasicRuntimeException("Overflow");
  }
  return value;
}

/// Round half to even and check the 32 bit range.
int toInteger(double value) pure {
  auto rounded = floor(value);
  const fraction = value - rounded;
  if (fraction > 0.5 || (fraction == 0.5 && rounded % 2 != 0)) {
    rounded += 1;
  }
  if (!(rounded >= int.min && rounded <= int.max)) {
    throw new BasicRuntimeException("Overflow");
  }
  return cast(int) rounded;
}

double divide(double left, double right) pure {
  if (right == 0) {
    throw new BasicRuntimeException("Division by zero");
  }
  return checked(left / right);
}

double integerDivide(double left, double right) pure {
  const divisor = toInteger(right);
  if (divisor == 0) {
    throw new BasicRuntimeException("Division by zero");
  }
  // long, because int.min \ -1 does not fit into an int
  return cast(long) toInteger(left) / divisor;
}

double modulo(double left, double right) pure {
  const divisor = toInteger(right);
  if (divisor == 0) {
    throw new BasicRuntimeException("Division by zero");
  }
  return cast(long) toInteger(left) % divisor;
}

double power(double left, double right) pure {
  if (left == 0 && right < 0) {
    throw new BasicRuntimeException("Division by zero");
  }
  if (left < 0 && trunc(right) != right) {
    throw new BasicRuntimeException("Illegal function call");
  }
  return checked(pow(left, right));
}

/// Evaluate a relational operator on numbers or strings.
bool compare(T)(Comparison comparison, T left, T right) pure nothrow @nogc {
  final switch (comparison) {
    case Comparison.equal: return left == right;
    case Comparison.notEqual: return left != right;
    case Comparison.less: return left < right;
    case Comparison.lessEqual: return left <= right;
    case Comparison.greater: return left > right;
    case Comparison.greaterEqual: return left >= right;
  }
}

/// BASIC represents true as -1, so that NOT works as a logical operator.
double truth(bool value) pure nothrow @nogc {
  return value ? -1 : 0;
}

/// Is this a relational operator?
bool toComparison(string operator, out Comparison comparison) pure nothrow @nogc {
  switch (operator) {
    case "=": comparison = Comparison.equal; return true;
    case "<>": comparison = Comparison.notEqual; return true;
    case "<": comparison = Comparison.less; return true;
    case "<=": comparison = Comparison.lessEqual; return true;
    case ">": comparison = Comparison.greater; return true;
    case ">=": comparison = Comparison.greaterEqual; return true;
    default: return false;
  }
}

unittest {
  import std.exception : assertThrown;

  assert(toInteger(2.5) == 2 && toInteger(3.5) == 4 && toInteger(-2.5) == -2 && toInteger(-2.6) == -3);
  assertThrown!BasicRuntimeException(toInteger(3e9));
  assertThrown!BasicRuntimeException(toInteger(double.nan));
  assert(integerDivide(int.min, -1) == 2_147_483_648.0);
  assert(modulo(-7, 3) == -1);
  assertThrown!BasicRuntimeException(divide(1, 0));
  assertThrown!BasicRuntimeException(power(-8, 0.5));
}
