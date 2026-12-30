module uim.compilers.python.domain.services.numbers;

import std.bigint : BigInt, divMod, powmod;
import std.format : format;
import std.math : copysign, floor, fmod, frexp, isInfinity, isNaN, ldexp, pow, signbit, trunc;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.registry : typeName;
import uim.compilers.python.domain.types;

@safe:

/// Larger integers would block the machine for too long.
enum maxIntegerBits = 65_536;
private enum maxDigits = 19_728;

// Conversion

/// Integer value with the smallest representation
Value toValue(BigInt value) {
  if (value >= long.min && value <= long.max) {
    return Value(value.toLong);
  }
  if (bitLength(value) > maxIntegerBits) {
    throw new LimitExceededException("The program created an integer that is too large");
  }
  return Value(new BigIntegerObject(value));
}

BigInt toBig(Value value) {
  return value.kind == ValueKind.bigInteger ? value.as!BigIntegerObject.value : BigInt(value.integer);
}

/// Any number as floating point. Throws: OverflowError
double toFloat(Value value) {
  switch (value.kind) {
    case ValueKind.floating: return value.floating;
    case ValueKind.bigInteger:
      const result = toDouble(value.as!BigIntegerObject.value);
      if (isInfinity(result)) {
        throw overflowError("int too large to convert to float");
      }
      return result;
    default: return value.integer;
  }
}

/// Rounds to the nearest value, infinite if the number is too large
private double toDouble(BigInt value) {
  const isNegative = value < 0;
  if (isNegative) {
    value = -value;
  }
  const bits = bitLength(value);
  if (bits > 1024) {
    return isNegative ? -double.infinity : double.infinity;
  }
  int shift = 0;
  if (bits > 64) {
    shift = cast(int) bits - 64;
    const top = value >> shift;
    // Remember lost bits, so that ties are rounded correctly
    const isExact = (top << shift) == value;
    value = top;
    if (!isExact) {
      value |= BigInt(1);
    }
  }
  ulong mantissa = value.getDigit!ulong(0);
  if (bits > 64) {
    // Round to 53 bits here, the conversion of the hardware would do it in extended precision
    const remainder = mantissa & 0x7FF;
    mantissa >>= 11;
    if (remainder > 0x400 || (remainder == 0x400 && (mantissa & 1))) {
      mantissa++;
    }
    shift += 11;
  }
  const result = ldexp(cast(double) mantissa, shift);
  return isNegative ? -result : result;
}

/// Integer part of a number. Throws: OverflowError or ValueError
Value truncate(double value) {
  if (isNaN(value)) {
    throw valueError("cannot convert float NaN to integer");
  }
  if (isInfinity(value)) {
    throw overflowError("cannot convert float infinity to integer");
  }
  value = trunc(value);
  if (value >= -0x1p63 && value < 0x1p63) {
    return Value(cast(long) value);
  }
  int exponent;
  const mantissa = frexp(value, exponent);
  return toValue(BigInt(cast(long) ldexp(mantissa, 53)) * (BigInt(1) << (exponent - 53)));
}

size_t bitLength(const BigInt value) {
  import core.bitop : bsr;

  const count = value.ulongLength;
  const top = value.getDigit!ulong(count - 1);
  return top == 0 ? 0 : (count - 1) * 64 + bsr(top) + 1;
}

/// Steps to charge for an operation with these operands
ulong costOf(Value a, Value b) {
  if (a.kind != ValueKind.bigInteger && b.kind != ValueKind.bigInteger) {
    return 0;
  }
  const x = a.kind == ValueKind.bigInteger ? a.as!BigIntegerObject.value.ulongLength : 1;
  const y = b.kind == ValueKind.bigInteger ? b.as!BigIntegerObject.value.ulongLength : 1;
  return 1 + (x + y) / 8 + x * y / 256;
}

// Text

/**
 * Parse an integer in the format of int(text, base).
 *
 * Params:
 *   base = 2 to 36, or 0 to detect it from the prefix
 *   isValid = false if the text is not an integer
 */
Value parseInteger(string text, int base, out bool isValid) {
  import std.ascii : isAlpha, isDigit;
  import std.string : replace, strip;

  text = text.strip;
  bool isNegative;
  if (text.length && (text[0] == '-' || text[0] == '+')) {
    isNegative = text[0] == '-';
    text = text[1 .. $];
  }
  if (text.length > 2 && text[0] == '0') {
    const letter = text[1] | 0x20;
    const prefix = letter == 'x' ? 16 : letter == 'o' ? 8 : letter == 'b' ? 2 : 0;
    if (prefix && (base == 0 || base == prefix)) {
      base = prefix;
      text = text[2 .. $];
      if (text[0] == '_') {
        text = text[1 .. $];
      }
    }
  }
  if (base == 0) {
    base = 10;
  }
  if (text.length == 0 || text[0] == '_' || text[$ - 1] == '_') {
    return Value.init;
  }
  if (text.length > maxDigits) {
    throw valueError("The integer has too many digits");
  }

  long small;
  bool isSmall = true;
  BigInt big;
  // Collect blocks of digits, so that long numbers need fewer operations on large integers
  long block;
  long scale = 1;
  void flush() {
    if (isSmall) {
      import core.checkedint : adds, muls;

      bool overflow;
      const next = adds(muls(small, scale, overflow), block, overflow);
      if (!overflow) {
        small = next;
        block = 0;
        scale = 1;
        return;
      }
      isSmall = false;
      big = small;
    }
    big = big * scale + block;
    block = 0;
    scale = 1;
  }
  foreach (i, c; text) {
    if (c == '_') {
      if (text[i - 1] == '_') {
        return Value.init;
      }
      continue;
    }
    const digit = c.isDigit ? c - '0' : c.isAlpha ? (c | 0x20) - 'a' + 10 : 99;
    if (digit >= base) {
      return Value.init;
    }
    block = block * base + digit;
    scale *= base;
    if (scale > 1_000_000_000_000_000) {
      flush();
    }
  }
  flush();
  isValid = true;
  if (isSmall) {
    return Value(isNegative ? -small : small);
  }
  return toValue(isNegative ? -big : big);
}

Value parseIntegerLiteral(string text) {
  bool isValid;
  auto result = parseInteger(text, 0, isValid);
  if (!isValid) {
    throw new PythonException("Invalid number");
  }
  return result;
}

/// Parse digits with optional fraction and exponent. The syntax has to be checked before.
double parseFloat(string text) @trusted {
  import core.stdc.stdlib : strtod;
  import std.string : toStringz;

  return strtod(text.toStringz, null);
}

/// Parse a number in the format of float(text).
double parseFloat(string text, out bool isValid) {
  import std.ascii : isDigit;
  import std.string : replace, strip, toLower;

  text = text.strip.toLower;
  size_t position = text.length && (text[0] == '-' || text[0] == '+') ? 1 : 0;
  const isNegative = position && text[0] == '-';
  switch (text[position .. $]) {
    case "inf", "infinity":
      isValid = true;
      return isNegative ? -double.infinity : double.infinity;
    case "nan":
      isValid = true;
      return double.nan;
    default:
  }
  bool digits() {
    const start = position;
    while (position < text.length && (text[position].isDigit
        || (text[position] == '_' && position > start && position + 1 < text.length && text[position + 1].isDigit))) {
      position++;
    }
    return position > start;
  }
  bool hasDigits = digits();
  if (position < text.length && text[position] == '.') {
    position++;
    hasDigits = digits() || hasDigits;
  }
  if (hasDigits && position < text.length && text[position] == 'e') {
    position++;
    if (position < text.length && (text[position] == '-' || text[position] == '+')) {
      position++;
    }
    hasDigits = digits();
  }
  isValid = hasDigits && position == text.length;
  return isValid ? parseFloat(text.replace("_", "")) : 0;
}

/// Shortest text that is read back as the same number
string floatToText(double value) {
  if (isNaN(value)) {
    return "nan";
  }
  if (isInfinity(value)) {
    return value < 0 ? "-inf" : "inf";
  }
  if (value == trunc(value) && value > -1e15 && value < 1e15) {
    return value == 0 && signbit(value) ? "-0.0" : format("%d.0", cast(long) value);
  }
  string text;
  // 15 digits are always exact, 17 always enough. Tiny numbers have fewer valid digits.
  const isTiny = value > -1e-300 && value < 1e-300;
  foreach (precision; (isTiny ? 0 : 14) .. 17) {
    text = format("%.*e", precision, value);
    if (parseFloat(text) == value) {
      break;
    }
  }
  return layoutDigits(text);
}

/// Convert "1.2500e+03" into the notation of Python
private string layoutDigits(string text) {
  import std.array : replicate;
  import std.conv : to;
  import std.string : indexOf, replace, stripRight;

  string sign;
  if (text[0] == '-') {
    sign = "-";
    text = text[1 .. $];
  }
  const split = text.indexOf('e');
  const digits = text[0 .. split].replace(".", "").stripRight("0");
  const exponent = text[split + 1 .. $].to!int;
  if (exponent < -4 || exponent >= 16) {
    const fraction = digits.length > 1 ? "." ~ digits[1 .. $] : "";
    return format("%s%s%se%s%02d", sign, digits[0], fraction, exponent < 0 ? "-" : "+", exponent < 0 ? -exponent : exponent);
  }
  if (exponent < 0) {
    return sign ~ "0." ~ "0".replicate(-exponent - 1) ~ digits;
  }
  if (digits.length <= exponent + 1) {
    return sign ~ digits ~ "0".replicate(exponent + 1 - digits.length) ~ ".0";
  }
  return sign ~ digits[0 .. exponent + 1] ~ "." ~ digits[exponent + 1 .. $];
}

/// Digits of an integer in base 2, 8, 10 or 16, without prefix
string integerToText(Value value, int base = 10) {
  import std.conv : to;

  if (value.kind != ValueKind.bigInteger) {
    const number = value.integer;
    if (base == 10) {
      return number.to!string;
    }
    const digits = (number < 0 ? 0 - cast(ulong) number : cast(ulong) number).to!string(base, LetterCase.lower);
    return number < 0 ? "-" ~ digits : digits;
  }
  auto big = value.as!BigIntegerObject.value;
  if (base == 10) {
    return format("%d", big);
  }
  const isNegative = big < 0;
  if (isNegative) {
    big = -big;
  }
  string text;
  if (base == 16) {
    text = format("%x", big);
  } else {
    // Octal digits do not fit into the words of the integer, so take single bits
    const width = base == 8 ? 3 : 1;
    char[] digits;
    const bits = bitLength(big);
    for (size_t start = 0; start < bits; start += width) {
      int digit;
      foreach (bit; 0 .. width) {
        const at = start + bit;
        if (at < bits && (big.getDigit!ulong(at / 64) >> (at % 64)) & 1) {
          digit |= 1 << bit;
        }
      }
      digits ~= cast(char)('0' + digit);
    }
    foreach_reverse (digit; digits) {
      text ~= digit;
    }
  }
  return isNegative ? "-" ~ text : text;
}

private import std.ascii : LetterCase;

// Arithmetic

string symbolOf(BinaryOperator operator) {
  static immutable symbols = ["+", "-", "*", "/", "//", "%", "**", "@", "<<", ">>", "&", "|", "^"];
  return symbols[operator];
}

/// Apply an operator to two numbers. Throws: RaisedException
Value calculate(BinaryOperator operator, Value a, Value b) {
  if (a.kind == ValueKind.floating || b.kind == ValueKind.floating) {
    return calculateFloat(operator, a, b);
  }
  if (a.isInteger && b.isInteger) {
    Value result;
    if (calculateSmall(operator, a.integer, b.integer, result)) {
      if (a.kind == ValueKind.boolean && b.kind == ValueKind.boolean && (operator == BinaryOperator.bitAnd
          || operator == BinaryOperator.bitOr || operator == BinaryOperator.bitXor)) {
        return Value(result.integer != 0);
      }
      return result;
    }
  }
  return calculateBig(operator, a, b);
}

/// Returns false if the result needs a big integer.
private bool calculateSmall(BinaryOperator operator, long a, long b, out Value result) {
  import core.checkedint : adds, muls, subs;

  bool overflow;
  long value;
  final switch (operator) with (BinaryOperator) {
    case add: value = adds(a, b, overflow); break;
    case subtract: value = subs(a, b, overflow); break;
    case multiply: value = muls(a, b, overflow); break;
    case divide:
      if (b == 0) {
        throw divisionError("division by zero");
      }
      enum exact = 1L << 53;
      if (a > exact || a < -exact || b > exact || b < -exact) {
        return false;
      }
      result = Value(cast(double) a / cast(double) b);
      return true;
    case floorDivide:
      if (b == 0) {
        throw divisionError("integer division or modulo by zero");
      }
      if (b == -1) {
        value = subs(0L, a, overflow);
        break;
      }
      value = a / b;
      value -= a % b != 0 && (a < 0) != (b < 0);
      break;
    case modulo:
      if (b == 0) {
        throw divisionError("integer modulo by zero");
      }
      if (b == -1) {
        value = 0;
        break;
      }
      value = a % b;
      if (value != 0 && (value < 0) != (b < 0)) {
        value += b;
      }
      break;
    case power:
      if (b < 0) {
        if (a == 0) {
          throw divisionError("0.0 cannot be raised to a negative power");
        }
        result = Value(pow(cast(double) a, cast(double) b));
        return true;
      }
      value = 1;
      long base = a;
      for (long exponent = b; exponent > 0 && !overflow;) {
        if (exponent & 1) {
          value = muls(value, base, overflow);
        }
        exponent >>= 1;
        if (exponent > 0) {
          base = muls(base, base, overflow);
        }
      }
      break;
    case shiftLeft:
      if (b < 0) {
        throw valueError("negative shift count");
      }
      if (a != 0 && b >= 63) {
        return false;
      }
      value = a == 0 ? 0 : a << b;
      overflow = a != 0 && value >> b != a;
      break;
    case shiftRight:
      if (b < 0) {
        throw valueError("negative shift count");
      }
      value = a >> (b > 63 ? 63 : b);
      break;
    case bitAnd: value = a & b; break;
    case bitOr: value = a | b; break;
    case bitXor: value = a ^ b; break;
    case matrixMultiply: throw typeError("unsupported operand type(s) for @: 'int' and 'int'");
  }
  result = Value(value);
  return !overflow;
}

private Value calculateBig(BinaryOperator operator, Value left, Value right) {
  auto a = toBig(left);
  auto b = toBig(right);
  void checkSize(ulong bits) {
    if (bits > maxIntegerBits + 64) {
      throw new LimitExceededException("The program created an integer that is too large");
    }
  }

  final switch (operator) with (BinaryOperator) {
    case add: return toValue(a + b);
    case subtract: return toValue(a - b);
    case multiply:
      checkSize(bitLength(a) + bitLength(b));
      return toValue(a * b);
    case divide:
      if (b == 0) {
        throw divisionError("division by zero");
      }
      return Value(divideExactly(a, b));
    case floorDivide:
      if (b == 0) {
        throw divisionError("integer division or modulo by zero");
      }
      return toValue(floorDivision(a, b));
    case modulo:
      if (b == 0) {
        throw divisionError("integer modulo by zero");
      }
      return toValue(a - floorDivision(a, b) * b);
    case power:
      if (b < 0) {
        return Value(pow(toFloat(left), toFloat(right)));
      }
      if (a == 0 || a == 1) {
        return b == 0 ? Value(1L) : left;
      }
      if (a == -1) {
        return Value((b.getDigit!ulong(0) & 1) ? -1L : 1L);
      }
      if (b > maxIntegerBits) {
        checkSize(ulong.max);
      }
      const exponent = b.toLong;
      checkSize((bitLength(a) - 1) * exponent);
      return toValue(a ^^ cast(ulong) exponent);
    case shiftLeft:
      if (b < 0) {
        throw valueError("negative shift count");
      }
      if (b > maxIntegerBits) {
        checkSize(ulong.max);
      }
      checkSize(bitLength(a) + b.toLong);
      return toValue(a * (BigInt(1) << b.toLong));
    case shiftRight:
      if (b < 0) {
        throw valueError("negative shift count");
      }
      if (b > maxIntegerBits) {
        return Value(a < 0 ? -1L : 0L);
      }
      return toValue(floorDivision(a, BigInt(1) << b.toLong));
    case bitAnd: return toValue(combineBits!"&"(a, b));
    case bitOr: return toValue(combineBits!"|"(a, b));
    case bitXor: return toValue(combineBits!"^"(a, b));
    case matrixMultiply: throw typeError("unsupported operand type(s) for @: 'int' and 'int'");
  }
}

BigInt floorDivision(BigInt a, BigInt b) {
  BigInt quotient, remainder;
  divMod(a, b, quotient, remainder);
  if (remainder != 0 && (remainder < 0) != (b < 0)) {
    quotient -= 1;
  }
  return quotient;
}

/// Correctly rounded quotient
private double divideExactly(BigInt a, BigInt b) {
  const isNegative = (a < 0) != (b < 0);
  if (a < 0) {
    a = -a;
  }
  if (b < 0) {
    b = -b;
  }
  if (a == 0) {
    return 0;
  }
  // Scale the quotient to at least 66 bits, one more marks a remainder
  const shift = 66 + cast(long) bitLength(b) - cast(long) bitLength(a);
  if (shift > 0) {
    a <<= shift;
  } else {
    b <<= -shift;
  }
  BigInt quotient, remainder;
  divMod(a, b, quotient, remainder);
  quotient = quotient * 2 + (remainder != 0 ? 1 : 0);
  const result = ldexp(toDouble(quotient), cast(int)(-shift - 1));
  if (isInfinity(result)) {
    throw overflowError("integer division result too large for a float");
  }
  return isNegative ? -result : result;
}

/// Bitwise operation in two's complement
private BigInt combineBits(string operator)(BigInt a, BigInt b) {
  const width = (bitLength(a) > bitLength(b) ? bitLength(a) : bitLength(b)) + 1;
  const modulus = BigInt(1) << width;
  if (a < 0) {
    a += modulus;
  }
  if (b < 0) {
    b += modulus;
  }
  BigInt result = mixin("a " ~ operator ~ " b");
  return result >= (modulus >> 1) ? result - modulus : result;
}

private Value calculateFloat(BinaryOperator operator, Value left, Value right) {
  const a = toFloat(left);
  const b = toFloat(right);
  RaisedException unsupported() {
    return typeError("unsupported operand type(s) for " ~ symbolOf(operator) ~ ": '" ~ typeName(left) ~ "' and '"
        ~ typeName(right) ~ "'");
  }
  switch (operator) with (BinaryOperator) {
    case add: return Value(a + b);
    case subtract: return Value(a - b);
    case multiply: return Value(a * b);
    case divide:
      if (b == 0) {
        throw divisionError("float division by zero");
      }
      return Value(a / b);
    case floorDivide:
      if (b == 0) {
        throw divisionError("float floor division by zero");
      }
      const remainder = floatModulo(a, b);
      const quotient = (a - remainder) / b;
      double result = floor(quotient);
      if (quotient - result > 0.5) {
        result += 1;
      }
      return Value(result == 0 ? copysign(0.0, a / b) : result);
    case modulo:
      if (b == 0) {
        throw divisionError("float modulo");
      }
      return Value(floatModulo(a, b));
    case power:
      if (a == 0 && b < 0) {
        throw divisionError("0.0 cannot be raised to a negative power");
      }
      if (a < 0 && b != trunc(b) && !isInfinity(a) && !isInfinity(b)) {
        throw valueError("complex numbers are not supported");
      }
      const result = powerOf(a, b);
      if (isInfinity(result) && !isInfinity(a) && !isInfinity(b)) {
        throw overflowError("(34, 'Numerical result out of range')");
      }
      return Value(result);
    default:
      throw unsupported;
  }
}

private double floatModulo(double a, double b) {
  const result = fmod(a, b);
  if (result == 0) {
    return copysign(0.0, b);
  }
  return (result < 0) != (b < 0) ? result + b : result;
}

/// The C library rounds better than std.math
double powerOf(double a, double b) @trusted {
  import core.stdc.math : cPow = pow;

  return cPow(a, b);
}

/// pow(a, b, modulus)
Value powerModulo(Value a, Value b, Value modulus) {
  auto m = toBig(modulus);
  if (m == 0) {
    throw valueError("pow() 3rd argument cannot be 0");
  }
  auto exponent = toBig(b);
  const isNegative = m < 0;
  if (isNegative) {
    m = -m;
  }
  auto base = toBig(a);
  base = base - floorDivision(base, m) * m;
  if (exponent < 0) {
    base = invert(base, m);
    exponent = -exponent;
  }
  auto result = powmod(base, exponent, m) % m;
  return toValue(isNegative && result != 0 ? result - m : result);
}

private BigInt invert(BigInt value, BigInt modulus) {
  BigInt r0 = modulus, r1 = value, t0 = 0, t1 = 1;
  while (r1 != 0) {
    const quotient = r0 / r1;
    BigInt next = r0 - quotient * r1;
    r0 = r1;
    r1 = next;
    next = t0 - quotient * t1;
    t0 = t1;
    t1 = next;
  }
  if (r0 != 1) {
    throw valueError("base is not invertible for the given modulus");
  }
  return t0 < 0 ? t0 + modulus : t0;
}

Value negate(Value value) {
  if (value.kind == ValueKind.floating) {
    return Value(-value.floating);
  }
  if (value.kind == ValueKind.bigInteger || value.integer == long.min) {
    return toValue(-toBig(value));
  }
  return Value(-value.integer);
}

/// Order of two numbers: negative, zero, positive, or NaN if they are not comparable
double compareNumbers(Value a, Value b) {
  if (a.kind == ValueKind.floating && b.kind == ValueKind.floating) {
    return isNaN(a.floating) || isNaN(b.floating) ? double.nan
      : a.floating < b.floating ? -1 : a.floating > b.floating ? 1 : 0;
  }
  if (a.isInteger && b.isInteger) {
    return a.integer < b.integer ? -1 : a.integer > b.integer ? 1 : 0;
  }
  if (a.kind == ValueKind.floating) {
    return -compareNumbers(b, a);
  }
  if (b.kind == ValueKind.floating) {
    const other = b.floating;
    if (isNaN(other)) {
      return double.nan;
    }
    if (isInfinity(other)) {
      return other > 0 ? -1 : 1;
    }
    const order = compareNumbers(a, truncate(other));
    const fraction = other - trunc(other);
    return order != 0 ? order : fraction > 0 ? -1 : fraction < 0 ? 1 : 0;
  }
  const x = toBig(a);
  const y = toBig(b);
  return x < y ? -1 : x > y ? 1 : 0;
}

/// Equal numbers of different types have the same hash.
ulong hashNumber(Value value) {
  if (value.kind == ValueKind.floating) {
    const number = value.floating;
    if (isNaN(number) || isInfinity(number) || number != trunc(number)) {
      return (() @trusted => *cast(const ulong*) &number)() * 0x9E3779B97F4A7C15;
    }
    value = truncate(number);
  }
  return value.kind == ValueKind.bigInteger ? value.as!BigIntegerObject.value.toHash : value.integer;
}

/// round(value, digits) for floating point numbers. Rounds the exact decimal value.
double roundTo(double value, long digits) {
  if (isNaN(value) || isInfinity(value) || digits > 323) {
    return value;
  }
  if (digits >= 0) {
    return parseFloat(format("%.*f", cast(int) digits, value));
  }
  if (digits < -308) {
    return copysign(0.0, value);
  }
  const scale = powerOf(10, -digits);
  import std.math : rint;

  return rint(value / scale) * scale;
}

unittest {
  assert(floatToText(0.1) == "0.1" && floatToText(1e16) == "1e+16" && floatToText(-1.5e-7) == "-1.5e-07");
  assert(floatToText(123456789012345680.0) == "1.2345678901234568e+17" && floatToText(5e-324) == "5e-324");
  assert(floatToText(calculate(BinaryOperator.add, Value(0.1), Value(0.2)).floating) == "0.30000000000000004" && floatToText(1e15) == "1000000000000000.0");
  bool isValid;
  assert(parseInteger(" -0x_ff ", 0, isValid).integer == -255 && isValid);
  assert(parseInteger("9223372036854775808", 10, isValid).kind == ValueKind.bigInteger);
  parseInteger("1__0", 10, isValid);
  assert(!isValid);
  parseFloat("1e", isValid);
  assert(!isValid);
}
