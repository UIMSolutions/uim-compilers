module uim.compilers.java.domain.services.texts;

import std.conv : to;
import uim.compilers.java.domain.enumerations;

@safe:

/// Decimal digits of a positive number without trailing zeros: 0.DIGITS * 10 ^^ exponent
struct Digits {
  char[] digits;
  int exponent;
}

/// Shortest digits that identify the number among all of its type. The number must be finite and positive.
Digits shortestDigits(double value, bool isFloat) {
  char[40] buffer;
  // Numbers with up to 15 (6) digits survive the conversion, so shorter ones only
  // differ in trailing zeros. This does not hold for subnormal numbers.
  const isSmall = isFloat ? value < float.min_normal : value < double.min_normal;
  const last = isFloat ? 9 : 17;
  char[] text;
  foreach (count; (isSmall ? 2 : isFloat ? 6 : 15) .. last + 1) {
    text = (() @trusted {
      import core.stdc.stdio : snprintf;

      // Several times faster than std.format, which matters for programs that print many numbers
      return buffer[0 .. snprintf(buffer.ptr, buffer.length, "%.*e", count - 1, value)];
    })();
    if (count == last || (isFloat ? parseFloating(text, true) == value : parseFloating(text, false) == value)) {
      break;
    }
  }
  Digits result;
  size_t end;
  while (text[end] != 'e') {
    end++;
  }
  result.exponent = text[end + 1 .. $].to!int + 1;
  foreach (c; text[0 .. end]) {
    if (c != '.') {
      result.digits ~= c;
    }
  }
  while (result.digits.length > 1 && result.digits[$ - 1] == '0') {
    result.digits = result.digits[0 .. $ - 1];
  }
  return result;
}

/// Value of a decimal number with a valid syntax, rounded to the nearest floating-point number.
double parseFloating(const(char)[] text, bool isFloat) {
  import core.stdc.stdlib : strtod, strtof;
  import std.string : toStringz;

  // Phobos rounds twice in some cases
  return (() @trusted => isFloat ? strtof(text.toStringz, null) : strtod(text.toStringz, null))();
}

/// Result of Double.toString() and Float.toString().
string floatingText(double value, bool isFloat) {
  if (value != value) {
    return "NaN";
  }
  const isNegative = value < 0 || (value == 0 && 1 / value < 0);
  const sign = isNegative ? "-" : "";
  if (isNegative) {
    value = -value;
  }
  if (value == double.infinity) {
    return sign ~ "Infinity";
  }
  if (value == 0) {
    return sign ~ "0.0";
  }
  // Whole numbers are common and do not need the search for digits
  if (value < 1e7 && value == cast(int) value) {
    return sign ~ (cast(int) value).to!string ~ ".0";
  }
  auto number = shortestDigits(value, isFloat);
  const digits = number.digits;
  const exponent = number.exponent;
  if (value >= 1e-3 && value < 1e7) {
    if (exponent <= 0) {
      string zeros;
      foreach (_; 0 .. -exponent) {
        zeros ~= '0';
      }
      return sign ~ "0." ~ zeros ~ digits.idup;
    }
    char[] result;
    foreach (i; 0 .. exponent) {
      result ~= i < digits.length ? digits[i] : '0';
    }
    return sign ~ result.idup ~ "." ~ (exponent < digits.length ? digits[exponent .. $].idup : "0");
  }
  return sign ~ digits[0 .. 1].idup ~ "." ~ (digits.length > 1 ? digits[1 .. $].idup : "0") ~ "E" ~ (exponent - 1).to!string;
}

/// Text of a primitive value.
wstring primitiveText(TypeKind kind, long integer, double floating) {
  switch (kind) with (TypeKind) {
    case boolean: return integer ? "true"w : "false"w;
    case char_: {
      const wchar[1] unit = [cast(wchar) integer];
      return unit.idup;
    }
    case float_: return floatingText(floating, true).to!wstring;
    case double_: return floatingText(floating, false).to!wstring;
    default: return integerText(integer);
  }
}

wstring integerText(long value) {
  wchar[20] buffer;
  size_t start = buffer.length;
  ulong rest = value < 0 ? 0UL - value : value;
  do {
    buffer[--start] = cast(wchar)('0' + rest % 10);
    rest /= 10;
  } while (rest);
  if (value < 0) {
    buffer[--start] = '-';
  }
  return buffer[start .. $].idup;
}

/// UTF-8 for the output. Single surrogates become a question mark, like in Java.
string toUtf8(const(wchar)[] text) {
  char[] result;
  result.reserve(text.length);
  size_t i;
  while (i < text.length) {
    const unit = text[i++];
    if (unit < 0x80) {
      result ~= cast(char) unit;
    } else if (unit < 0xD800 || unit > 0xDFFF) {
      result ~= cast(dchar) unit;
    } else if (unit < 0xDC00 && i < text.length && text[i] >= 0xDC00 && text[i] <= 0xDFFF) {
      result ~= cast(dchar)(((unit - 0xD800) << 10) + (text[i++] - 0xDC00) + 0x10000);
    } else {
      result ~= '?';
    }
  }
  return (() @trusted => cast(string) result)();
}

unittest {
  void check(double value, string expected) {
    assert(floatingText(value, false) == expected, floatingText(value, false) ~ " instead of " ~ expected);
  }

  check(0.30000000000000004, "0.30000000000000004");
  check(100, "100.0");
  check(1e7, "1.0E7");
  check(12345678.9, "1.23456789E7");
  check(0.001, "0.001");
  check(0.00012, "1.2E-4");
  check(-0.0, "-0.0");
  check(double.max, "1.7976931348623157E308");
  check(double.min_normal * double.epsilon, "4.9E-324");
  check(123456.789, "123456.789");
  check(2.0 / 3, "0.6666666666666666");
  assert(floatingText(0.1f, true) == "0.1" && floatingText(0.33333334f, true) == "0.33333334");
  assert(integerText(long.min) == "-9223372036854775808"w && integerText(0) == "0"w);
  assert(toUtf8("a\u00E4\U0001F600"w) == "aä😀");
}
