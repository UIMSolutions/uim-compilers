module uim.compilers.cobol.domain.types.decimal;

import std.conv : to;
import std.format : format;
import std.int128 : Int128;
import std.math : isFinite;

@safe:

/// Exact decimal number `value / 10 ^^ scale` with up to 37 digits.
struct Decimal {
  enum maxDigits = 37;

  Int128 value;
  int scale; /// 0 to `maxDigits`

  this(long value, int scale = 0) pure nothrow @nogc {
    this(Int128(value), scale);
  }

  this(Int128 value, int scale = 0) pure nothrow @nogc {
    this.value = value;
    this.scale = scale;
  }

  bool isNegative() const pure nothrow @nogc {
    return value < 0L;
  }

  bool isZero() const pure nothrow @nogc {
    return value == 0L;
  }

  bool isInteger() const pure nothrow @nogc {
    return scale == 0 || value % powerOfTen(scale) == 0L;
  }

  Decimal negated() const pure nothrow @nogc {
    return Decimal(-value, scale);
  }

  /// Drop the digits after the given number of decimals.
  Decimal truncated(int decimals) const pure nothrow @nogc {
    return scale <= decimals ? this : Decimal(value / powerOfTen(scale - decimals), decimals);
  }

  /// Integer part. Returns false if it does not fit.
  bool toLong(out long result) const pure nothrow @nogc {
    const whole = truncated(0).value;
    if (!fitsLong(whole)) {
      return false;
    }
    result = cast(long) whole;
    return true;
  }

  double toDouble() const pure nothrow @nogc {
    const number = toDouble(magnitude(value)) / toDouble(powerOfTen(scale));
    return isNegative ? -number : number;
  }

  /// Negative numbers would lose their digits here, because `lo` is close to 2 ^^ 64.
  private static double toDouble(Int128 positive) pure nothrow @nogc {
    return cast(double) positive.data.hi * 0x1p64 + cast(double) positive.data.lo;
  }

  /// Usual notation without superfluous zeros.
  string toString() const {
    const number = withoutTrailingZeros(this);
    auto digits = digitsOf(magnitude(number.value));
    while (digits.length <= number.scale) {
      digits = "0" ~ digits;
    }
    const point = digits.length - number.scale;
    return (isNegative ? "-" : "") ~ digits[0 .. point] ~ (number.scale ? "." ~ digits[point .. $] : "");
  }

  /// Nearest decimal with 15 significant digits. Returns false if it is out of range.
  static bool fromDouble(double number, out Decimal result) {
    if (!isFinite(number)) {
      return false;
    }
    // Looks like -1.23456789012345e+02
    const text = format("%.14e", number);
    const start = text[0] == '-' ? 1 : 0;
    const digits = text[start .. start + 1] ~ text[start + 2 .. start + 16];
    const exponent = text[start + 17 .. $].to!int;
    result = Decimal(digits.to!long * (start ? -1 : 1), 0);
    const scale = 14 - exponent;
    if (scale < 0) {
      if (15 - scale > maxDigits) {
        return false;
      }
      result.value = result.value * powerOfTen(-scale);
    } else if (scale > maxDigits) {
      result = scale - maxDigits > 15 ? Decimal.init
        : Decimal(result.value / powerOfTen(scale - maxDigits), maxDigits);
    } else {
      result.scale = scale;
    }
    result = withoutTrailingZeros(result);
    return true;
  }
}

/// 10 ^^ exponent for exponents up to 38.
Int128 powerOfTen(int exponent) pure nothrow @nogc {
  return powers[exponent];
}

private immutable Int128[39] powers = () {
  Int128[39] result;
  result[0] = Int128(1L);
  foreach (i; 1 .. result.length) {
    result[i] = result[i - 1] * 10L;
  }
  return result;
}();

bool fitsLong(Int128 value) pure nothrow @nogc {
  return value >= long.min && value <= long.max;
}

Int128 magnitude(Int128 value) pure nothrow @nogc {
  return value < 0L ? -value : value;
}

/// Digits of a number that is not negative.
string digitsOf(Int128 value) pure {
  if (fitsLong(value)) {
    return (cast(long) value).to!string;
  }
  enum half = 1_000_000_000_000_000_000L;
  return digitsOf(value / half) ~ format("%018d", cast(long)(value % half));
}

/// Number of digits, 0 for zero.
int digitCount(Int128 value) pure nothrow @nogc {
  value = magnitude(value);
  int low = 0, high = 38;
  while (low < high) {
    const middle = (low + high) / 2;
    if (value < powers[middle]) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  return low;
}

private Decimal withoutTrailingZeros(Decimal number) pure nothrow @nogc {
  static immutable steps = [16, 8, 4, 2, 1];
  foreach (step; steps) {
    while (number.scale >= step && number.value % powers[step] == 0L) {
      number = Decimal(number.value / powers[step], number.scale - step);
    }
  }
  return number;
}

/// Drop decimals until the number has at most `maxDigits` digits. Returns false if it is too large.
private bool normalize(ref Decimal number) pure nothrow @nogc {
  const excess = digitCount(number.value) - Decimal.maxDigits;
  const drop = excess > number.scale - Decimal.maxDigits ? excess : number.scale - Decimal.maxDigits;
  if (drop > 0) {
    if (drop > number.scale) {
      return false;
    }
    number = drop > 38 ? Decimal.init : Decimal(number.value / powers[drop], number.scale - drop);
  }
  return true;
}

/// Bring both numbers to the same scale. Loses the last decimals if there are too many digits.
private void alignScales(ref Decimal left, ref Decimal right) pure nothrow @nogc {
  if (left.scale > right.scale) {
    alignScales(right, left);
    return;
  }
  const difference = right.scale - left.scale;
  if (difference == 0) {
    return;
  }
  const room = Decimal.maxDigits - digitCount(left.value);
  const shift = difference < room ? difference : room;
  left = Decimal(left.value * powers[shift], left.scale + shift);
  right = right.truncated(left.scale);
}

// These functions return false if the result is too large.

bool add(Decimal left, Decimal right, out Decimal result) pure nothrow @nogc {
  alignScales(left, right);
  result = Decimal(left.value + right.value, left.scale);
  return normalize(result);
}

bool multiply(Decimal left, Decimal right, out Decimal result) pure nothrow @nogc {
  if (fitsLong(left.value) && fitsLong(right.value)) {
    result = Decimal(left.value * right.value, left.scale + right.scale);
    // The product of two 19-digit numbers can have 38 digits
    return normalize(result);
  }
  int excess = digitCount(left.value) + digitCount(right.value) - 38;
  while (excess > 0) {
    // Shorten the number with more decimals
    if (left.scale < right.scale) {
      const other = left;
      left = right;
      right = other;
    }
    if (left.scale == 0) {
      return false;
    }
    left = Decimal(left.value / 10L, left.scale - 1);
    excess--;
  }
  result = Decimal(left.value * right.value, left.scale + right.scale);
  return normalize(result);
}

/// The divisor must not be 0.
bool divide(Decimal left, Decimal right, out Decimal result) pure nothrow @nogc {
  if (left.isZero) {
    return true;
  }
  if (left.scale >= right.scale && left.value % right.value == 0L) {
    result = Decimal(left.value / right.value, left.scale - right.scale);
    return true;
  }
  const shift = Decimal.maxDigits - digitCount(left.value);
  const quotient = left.value * powers[shift] / right.value;
  const scale = left.scale + shift - right.scale;
  if (scale < 0) {
    if (digitCount(quotient) - scale > Decimal.maxDigits) {
      return false;
    }
    result = Decimal(quotient * powers[-scale]);
    return true;
  }
  result = Decimal(quotient, scale);
  if (!normalize(result)) {
    return false;
  }
  result = withoutTrailingZeros(result);
  return true;
}

/// Returns false if the result is too large or not defined.
bool power(Decimal base, Decimal exponent, out Decimal result) {
  long count;
  if (exponent.isInteger && exponent.toLong(count) && count != long.min) {
    if (base.isZero && count <= 0) {
      result = Decimal(1);
      return count == 0;
    }
    auto factor = base;
    auto product = Decimal(1);
    for (long left = count < 0 ? -count : count; left > 0; left /= 2) {
      if (left % 2 && !multiply(product, factor, product)) {
        return false;
      }
      if (left > 1 && !multiply(factor, factor, factor)) {
        return false;
      }
    }
    if (count >= 0) {
      result = product;
      return true;
    }
    return !product.isZero && divide(Decimal(1), product, result);
  }
  import std.math : pow;

  return Decimal.fromDouble(pow(base.toDouble, exponent.toDouble), result);
}

int compareNumbers(Decimal left, Decimal right) pure nothrow @nogc {
  if (left.scale != right.scale) {
    // Without enough room for more zeros, the number with fewer decimals is the larger one
    if (left.scale < right.scale) {
      const difference = right.scale - left.scale;
      if (digitCount(left.value) + difference > 38) {
        return left.isNegative ? -1 : 1;
      }
      left.value = left.value * powers[difference];
    } else {
      return -compareNumbers(right, left);
    }
  }
  return left.value < right.value ? -1 : left.value > right.value;
}

unittest {
  Decimal r;
  assert(add(Decimal(15, 1), Decimal(25, 2), r) && r.toString == "1.75");
  assert(multiply(Decimal(-15, 1), Decimal(2), r) && r.toString == "-3");
  assert(divide(Decimal(10), Decimal(4), r) && r.toString == "2.5");
  assert(divide(Decimal(1), Decimal(3), r) && r.truncated(5).toString == "0.33333");
  assert(divide(Decimal(1), Decimal(1, 30), r) && r.value == powerOfTen(30) && r.scale == 0);
  assert(!divide(Decimal(powerOfTen(36)), Decimal(1, 30), r));
  assert(multiply(Decimal(long.max), Decimal(long.max), r) == false);
  assert(multiply(Decimal(powerOfTen(36), 30), Decimal(powerOfTen(36), 30), r) && r.toString == "1000000000000");
  assert(!multiply(Decimal(powerOfTen(20)), Decimal(powerOfTen(20)), r));
  assert(!add(Decimal(powerOfTen(37) - 1L), Decimal(1), r));
  assert(add(Decimal(powerOfTen(36)), Decimal(1, 5), r) && r.scale <= 1);
  assert(power(Decimal(2), Decimal(100), r) && r.toString == "1267650600228229401496703205376");
  assert(power(Decimal(2), Decimal(-2), r) && r.toString == "0.25");
  assert(power(Decimal(2), Decimal(5, 1), r) && r.toString == "1.4142135623731");
  assert(!power(Decimal(0), Decimal(-1), r) && !power(Decimal(-1), Decimal(5, 1), r));
  assert(compareNumbers(Decimal(10, 1), Decimal(1)) == 0 && compareNumbers(Decimal(-1), Decimal(1, 30)) < 0);
  assert(compareNumbers(Decimal(powerOfTen(36)), Decimal(1, 30)) > 0);
  assert(Decimal.fromDouble(0.1 + 0.2, r) && r.toString == "0.3");
  assert(Decimal.fromDouble(-1234.5, r) && r.toString == "-1234.5" && r.toDouble == -1234.5);
  assert(Decimal(-1).toDouble == -1 && Decimal(-3, 1).toDouble == -0.3);
  assert(Decimal.fromDouble(1e-60, r) && r.isZero && !Decimal.fromDouble(1e60, r));
  assert(digitCount(Int128(0L)) == 0 && digitCount(Int128(999L)) == 3 && digitCount(Int128(1000L)) == 4);
}
