/// Exact and approximate arithmetic. All functions throw if a result is out of range.
module uim.compilers.sql.domain.services.numbers;

import std.conv : ConvException, to;
import std.int128 : Int128;
import std.math : isFinite;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.types;

@safe:

enum maxScale = 18;

/// Fraction digits that a quotient has at least, and that rounding keeps if a number is too long.
private enum quotientScale = 6;

private static immutable long[maxScale + 1] powers = () {
  long[maxScale + 1] result;
  long power = 1;
  foreach (i; 0 .. maxScale + 1) {
    result[i] = power;
    if (i < maxScale) {
      power *= 10;
    }
  }
  return result;
}();

/// Calculate with two values of the same numeric kind.
Value calculate(Operator operator, Value a, Value b) {
  switch (a.kind) {
    case DataKind.integer:
      return Value.ofInteger(calculateIntegers(operator, a.integer, b.integer));
    case DataKind.decimal:
      return calculateDecimals(operator, a, b);
    default:
      return Value.ofFloating(calculateFloating(operator, a.floating, b.floating));
  }
}

private long calculateIntegers(Operator operator, long a, long b) {
  import core.checkedint : adds, muls, subs;

  bool overflow;
  long result;
  switch (operator) {
    case Operator.add:
      result = adds(a, b, overflow);
      break;
    case Operator.subtract:
      result = subs(a, b, overflow);
      break;
    case Operator.multiply:
      result = muls(a, b, overflow);
      break;
    default:
      checkDivisor(b == 0);
      if (b == -1) {
        // The processor fails for long.min / -1
        return operator == Operator.divide ? calculateIntegers(Operator.subtract, 0, a) : 0;
      }
      result = operator == Operator.divide ? a / b : a % b;
  }
  if (overflow) {
    throw outOfRange;
  }
  return result;
}

private Value calculateDecimals(Operator operator, Value a, Value b) {
  import std.algorithm : max, min;

  const scale = max(a.scale, b.scale);
  switch (operator) {
    case Operator.add:
      return fit(aligned(a, scale) + aligned(b, scale), scale);
    case Operator.subtract:
      return fit(aligned(a, scale) - aligned(b, scale), scale);
    case Operator.multiply:
      return fit(Int128(a.integer) * Int128(b.integer), a.scale + b.scale);
    case Operator.modulo:
      checkDivisor(b.integer == 0);
      return fit(aligned(a, scale) % aligned(b, scale), scale);
    default:
      checkDivisor(b.integer == 0);
      // The dividend is extended by at most 18 digits, so that it fits into 128 bits
      const digits = min(max(quotientScale, cast(int) scale), maxScale + a.scale - b.scale);
      return fit(roundedQuotient(Int128(a.integer) * Int128(powers[digits + b.scale - a.scale]), b.integer), digits);
  }
}

private double calculateFloating(Operator operator, double a, double b) {
  import std.math : fmod;

  switch (operator) {
    case Operator.add: return finite(a + b);
    case Operator.subtract: return finite(a - b);
    case Operator.multiply: return finite(a * b);
    case Operator.modulo: checkDivisor(b == 0); return finite(fmod(a, b));
    default: checkDivisor(b == 0); return finite(a / b);
  }
}

private void checkDivisor(bool isZero) {
  if (isZero) {
    throw new SqlRuntimeException("Division by zero");
  }
}

double finite(double value) {
  if (!isFinite(value)) {
    throw outOfRange;
  }
  return value;
}

private SqlRuntimeException outOfRange() {
  return new SqlRuntimeException("The number is out of range");
}

private Int128 aligned(Value value, uint scale) {
  return Int128(value.integer) * Int128(powers[scale - value.scale]);
}

/// Half is rounded away from zero.
private Int128 roundedQuotient(Int128 dividend, long divisor) {
  const isNegative = (dividend < Int128(0L)) != (divisor < 0);
  const a = dividend < Int128(0L) ? -dividend : dividend;
  const b = divisor < 0 ? -Int128(divisor) : Int128(divisor);
  Int128 quotient = a / b;
  if ((a % b) * Int128(2L) >= b) {
    quotient += Int128(1L);
  }
  return isNegative ? -quotient : quotient;
}

/// Shorten the fraction until the number fits into 64 bits.
private Value fit(Int128 unscaled, int scale) {
  int excess = scale > maxScale ? scale - maxScale : 0;
  while (true) {
    Int128 rounded = unscaled;
    if (excess > 0) {
      // Rounding once avoids to round a rounded number
      rounded = excess > maxScale ? roundedQuotient(unscaled / Int128(powers[excess - maxScale]), powers[maxScale])
        : roundedQuotient(unscaled, powers[excess]);
    }
    if (rounded <= Int128(long.max) && rounded >= Int128(-long.max)) {
      return Value.ofDecimal(cast(long) rounded, cast(ubyte)(scale - excess));
    }
    if (scale - excess <= quotientScale) {
      throw outOfRange;
    }
    excess++;
  }
}

/// Order of two values of the same kind: negative, zero or positive.
int compareNumbers(const Value a, const Value b) {
  if (a.kind == DataKind.floating) {
    return (a.floating > b.floating) - (a.floating < b.floating);
  }
  if (a.scale == b.scale) {
    return (a.integer > b.integer) - (a.integer < b.integer);
  }
  const scale = a.scale > b.scale ? a.scale : b.scale;
  const x = aligned(a, scale), y = aligned(b, scale);
  return x > y ? 1 : x < y ? -1 : 0;
}

Value negated(Value value) {
  switch (value.kind) {
    case DataKind.integer:
      return Value.ofInteger(calculateIntegers(Operator.subtract, 0, value.integer));
    case DataKind.floating:
      return Value.ofFloating(-value.floating);
    default:
      return Value.ofDecimal(-value.integer, value.scale);
  }
}

/// Convert between the numeric kinds.
Value toNumber(Value value, DataKind kind) {
  if (value.kind == kind) {
    return value;
  }
  switch (kind) {
    case DataKind.integer:
      if (value.kind == DataKind.decimal) {
        return Value.ofInteger(rescaled(value, 0).integer);
      }
      return Value.ofInteger(floatingToInteger(value.floating));
    case DataKind.decimal:
      if (value.kind == DataKind.integer) {
        return Value.ofDecimal(value.integer, 0);
      }
      return parseDecimal(formatFloating(value.floating));
    default:
      return Value.ofFloating(value.kind == DataKind.integer ? cast(double) value.integer
          : cast(double) value.integer / cast(double) powers[value.scale]);
  }
}

private long floatingToInteger(double value) {
  import std.math : round;

  const rounded = round(value);
  // 2^63 is the first double that does not fit
  if (!(rounded >= -0x1p63 && rounded < 0x1p63)) {
    throw outOfRange;
  }
  return cast(long) rounded;
}

/// Decimal with exactly this number of fraction digits
Value rescaled(Value value, ubyte scale) {
  if (scale >= value.scale) {
    const result = aligned(value, scale);
    if (result > Int128(long.max) || result < Int128(-long.max)) {
      throw outOfRange;
    }
    return Value.ofDecimal(cast(long) result, scale);
  }
  return Value.ofDecimal(cast(long) roundedQuotient(Int128(value.integer), powers[value.scale - scale]), scale);
}

/// Round to a number of digits after the decimal point, or before it if negative.
Value rounded(Value value, long digits) {
  if (value.kind == DataKind.floating) {
    import std.math : round;

    if (digits > 300 || digits < -300) {
      return digits > 0 ? value : Value.ofFloating(0);
    }
    const factor = 10.0 ^^ cast(int) digits;
    const scaled = value.floating * factor;
    return isFinite(scaled) ? Value.ofFloating(finite(round(scaled) / factor)) : value;
  }
  if (digits >= value.scale) {
    return value;
  }
  if (digits >= 0) {
    return rescaled(value, cast(ubyte) digits);
  }
  const removed = value.scale - digits;
  if (digits < -maxScale || removed > 2 * maxScale) {
    return Value.ofKind(value.kind, 0);
  }
  Int128 result = Int128(value.integer);
  result = removed > maxScale ? Int128(0L) : roundedQuotient(result, powers[cast(size_t) removed]);
  result = result * Int128(powers[cast(size_t)-digits]);
  if (result > Int128(long.max) || result < Int128(-long.max)) {
    throw outOfRange;
  }
  return Value.ofKind(value.kind, cast(long) result);
}

/// Next integer towards negative or positive infinity, in the kind of the argument
Value roundedTowards(Value value, bool up) {
  import std.math : ceil, floor;

  if (value.kind == DataKind.floating) {
    return Value.ofFloating(up ? ceil(value.floating) : floor(value.floating));
  }
  const power = powers[value.scale];
  long result = value.integer / power;
  const rest = value.integer % power;
  if (up && rest > 0) {
    result++;
  } else if (!up && rest < 0) {
    result--;
  }
  return value.kind == DataKind.integer ? Value.ofInteger(result) : Value.ofDecimal(result, 0);
}

/// Has a decimal at most this number of digits?
bool fitsDigits(Value value, uint digits) {
  return digits > maxScale || (value.integer < powers[digits] && value.integer > -powers[digits]);
}

/// Parse digits with an optional sign, fraction and exponent. Throws: ConvException, SqlRuntimeException
Value parseDecimal(string text) {
  import std.algorithm : canFind;
  import std.ascii : isDigit;

  string rest = text;
  const isNegative = rest.length > 0 && rest[0] == '-';
  if (rest.length > 0 && (rest[0] == '-' || rest[0] == '+')) {
    rest = rest[1 .. $];
  }
  if (rest.canFind('e') || rest.canFind('E')) {
    return parseExponent(text);
  }
  Int128 unscaled = 0L;
  int scale = -1;
  bool hasDigits;
  foreach (char c; rest) {
    if (c == '.' && scale < 0) {
      scale = 0;
      continue;
    }
    if (!isDigit(c)) {
      throw new ConvException("Invalid number");
    }
    hasDigits = true;
    if (scale >= 0) {
      if (scale == maxScale) {
        continue;
      }
      scale++;
    }
    unscaled = unscaled * Int128(10L) + Int128(cast(long)(c - '0'));
    if (unscaled > Int128(long.max) * Int128(powers[maxScale])) {
      throw outOfRange;
    }
  }
  if (!hasDigits) {
    throw new ConvException("Invalid number");
  }
  return fit(isNegative ? -unscaled : unscaled, scale < 0 ? 0 : scale);
}

private Value parseExponent(string text) {
  import std.format : format;

  const value = text.to!double;
  if (!(value > -1e18 && value < 1e18)) {
    throw outOfRange;
  }
  return parseDecimal(format("%.*f", maxScale, value)).trimmed;
}

private Value trimmed(Value value) {
  while (value.scale > 0 && value.integer % 10 == 0) {
    value.integer /= 10;
    value.scale--;
  }
  return value;
}

string formatDecimal(const Value value) {
  import std.format : format;

  if (value.scale == 0) {
    return value.integer.to!string;
  }
  const power = powers[value.scale];
  const whole = value.integer / power;
  const fraction = value.integer % power;
  return format("%s%s.%0*d", value.integer < 0 ? "-" : "", whole < 0 ? -whole : whole, value.scale,
    fraction < 0 ? -fraction : fraction);
}

/// Shortest of the common formats that keeps the value
string formatFloating(double value) {
  import std.format : format;

  foreach (digits; [15, 16]) {
    const text = format("%.*g", digits, value);
    if (text.to!double == value) {
      return text;
    }
  }
  return format("%.17g", value);
}

unittest {
  import std.exception : assertThrown;

  static string compute(string a, Operator operator, string b) {
    return formatDecimal(calculate(operator, parseDecimal(a), parseDecimal(b)));
  }

  assert(compute("0.1", Operator.add, "0.2") == "0.3");
  assert(compute("99.99", Operator.multiply, "3") == "299.97");
  assert(compute("1", Operator.divide, "3") == "0.333333");
  assert(compute("-2", Operator.divide, "3") == "-0.666667");
  assert(compute("-7.5", Operator.modulo, "2") == "-1.5");
  assert(compute("1", Operator.divide, "0.000000000000000001") == "1000000000000000000");
  assert(compute("0.123456789", Operator.multiply, "0.123456789123") == "0.015241578765375706");
  assertThrown!SqlRuntimeException(compute("999999999999999999", Operator.multiply, "100"));
  assertThrown!SqlRuntimeException(calculate(Operator.add, Value.ofInteger(long.max), Value.ofInteger(1)));
  assertThrown!SqlRuntimeException(calculate(Operator.divide, Value.ofInteger(long.min), Value.ofInteger(-1)));
  assertThrown!ConvException(parseDecimal("1.2.3"));
  assert(formatDecimal(rounded(parseDecimal("2.345"), 2)) == "2.35");
  assert(rounded(Value.ofInteger(1250), -2).integer == 1300);
  assert(formatDecimal(rounded(parseDecimal("1250.55"), -2)) == "1300");
  assert(formatDecimal(roundedTowards(parseDecimal("-1.5"), false)) == "-2");
  assert(formatDecimal(parseDecimal("1.5e3")) == "1500");
  assert(compareNumbers(parseDecimal("1.50"), parseDecimal("1.5")) == 0);
  assert(formatFloating(0.1) == "0.1");
}
