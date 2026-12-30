module uim.compilers.java.domain.services.formatter;

import std.array : Appender;
import std.ascii : LetterCase, toUpper;
import std.conv : to;
import std.utf : toUTF16;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.texts;

@safe:

/// Argument of String.format() without its object.
struct FormatArgument {
  enum Kind {
    null_,
    boolean,
    character,
    integer,
    floating,
    text
  }

  Kind kind;
  string typeName; /// For messages
  long integer;
  double floating = 0;
  wstring text;
  uint bits = 64;  /// Size of integers, for negative hexadecimal numbers
  bool isFloat;
}

/// The format does not fit to its arguments.
final class FormatException : Exception {
  this(string message) pure nothrow {
    super(message);
  }
}

/// One specifier like `%-10.2f`.
private struct Specifier {
  int argument = -1; /// Explicit index
  bool isLeft, isZero, isPlus, isSpace, isGrouped, isParenthesized, isAlternate;
  int width = -1;
  int precision = -1;
  char conversion;
  bool isUpper;
  string source;
}

/// Implements java.util.Formatter with the rules of Locale.US.
wstring formatText(wstring format, FormatArgument[] arguments, size_t maxLength) {
  Appender!(wchar[]) output;
  size_t index;
  int next;
  while (index < format.length) {
    if (format[index] != '%') {
      const start = index;
      while (index < format.length && format[index] != '%') {
        index++;
      }
      output ~= format[start .. index];
      continue;
    }
    const specifier = parse(format, index);
    if (specifier.width > cast(long) maxLength || specifier.precision > cast(long) maxLength
        || output.data.length > maxLength) {
      throw new FormatException(null);
    }
    if (specifier.conversion == 'n') {
      output ~= '\n';
      continue;
    }
    if (specifier.conversion == '%') {
      output ~= pad("%", specifier);
      continue;
    }
    const position = specifier.argument >= 0 ? specifier.argument : next++;
    if (position >= arguments.length) {
      throw new FormatException("Format specifier '" ~ specifier.source ~ "'");
    }
    output ~= convert(specifier, arguments[position]);
  }
  return output.data.idup;
}

private Specifier parse(wstring format, ref size_t index) {
  Specifier result;
  const start = index++;

  wchar peek() {
    return index < format.length ? format[index] : 0;
  }

  int number() {
    int value;
    while (peek >= '0' && peek <= '9') {
      if (value > 100_000_000) {
        throw new FormatException(null);
      }
      value = value * 10 + (peek - '0');
      index++;
    }
    return value;
  }

  string source() {
    return format[start .. index < format.length ? index + 1 : $].to!string;
  }

  if (peek >= '1' && peek <= '9') {
    const saved = index;
    const value = number();
    if (peek == '$') {
      index++;
      result.argument = value - 1;
    } else {
      index = saved;
    }
  }
  flags: while (true) {
    switch (peek) {
      case '-': result.isLeft = true; break;
      case '0': result.isZero = true; break;
      case '+': result.isPlus = true; break;
      case ' ': result.isSpace = true; break;
      case ',': result.isGrouped = true; break;
      case '(': result.isParenthesized = true; break;
      case '#': result.isAlternate = true; break;
      default: break flags;
    }
    index++;
  }
  if (peek >= '1' && peek <= '9') {
    result.width = number();
  }
  if (peek == '.') {
    index++;
    if (peek < '0' || peek > '9') {
      throw new FormatException("Conversion = '" ~ source ~ "'");
    }
    result.precision = number();
  }
  const conversion = peek;
  switch (conversion) {
    case 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'n', 'o', 's', 'x', '%': break;
    case 'B', 'C', 'E', 'G', 'H', 'S', 'X': result.isUpper = true; break;
    default:
      throw new FormatException("Conversion = '" ~ (conversion ? [conversion].to!string : "%") ~ "'");
  }
  result.conversion = cast(char)(conversion == '%' ? '%' : conversion | 0x20);
  result.source = source;
  index++;
  if ((result.isLeft || result.isZero) && result.width < 0) {
    throw new FormatException(result.source);
  }
  if ((result.isLeft && result.isZero) || (result.isPlus && result.isSpace)) {
    throw new FormatException("Flags = '" ~ result.source ~ "'");
  }
  return result;
}

private wstring pad(string text, const Specifier specifier) {
  return pad(text.toUTF16, specifier);
}

private wstring pad(wstring text, const Specifier specifier) {
  if (specifier.width < 0 || text.length >= specifier.width) {
    return text;
  }
  auto spaces = new wchar[specifier.width - text.length];
  spaces[] = ' ';
  return specifier.isLeft ? text ~ spaces.idup : spaces.idup ~ text;
}

private wstring convert(const Specifier specifier, FormatArgument argument) {
  import std.uni : toUpper;

  noreturn mismatch() {
    throw new FormatException(specifier.conversion ~ " != " ~ argument.typeName);
  }

  with (FormatArgument.Kind) {
    wstring text;
    switch (specifier.conversion) {
      case 'b':
        text = argument.kind == null_ ? "false"w : argument.kind == boolean && !argument.integer ? "false"w : "true"w;
        break;
      case 's':
        text = plainText(argument);
        break;
      case 'c':
        if (argument.kind == null_) {
          text = "null";
        } else if (argument.kind == character || (argument.kind == integer && argument.bits <= 32)) {
          if (argument.integer < 0 || argument.integer > 0x10FFFF) {
            throw new FormatException("Code point = 0x" ~ (cast(uint) argument.integer).to!string(16));
          }
          if (argument.integer < 0x10000) {
            text = [cast(wchar) argument.integer];
          } else {
            text = [cast(dchar) argument.integer].to!wstring;
          }
        } else {
          mismatch();
        }
        break;
      case 'h':
        text = argument.kind == null_ ? "null"w : to!string(cast(uint) argument.integer, 16, LetterCase.lower).to!wstring;
        break;
      case 'd':
        if (argument.kind == null_) {
          text = "null";
          break;
        }
        if (argument.kind != integer) {
          mismatch();
        }
        if (specifier.precision >= 0) {
          throw new FormatException(specifier.precision.to!string);
        }
        return number(specifier, argument.integer < 0, integerText(argument.integer).to!string[argument.integer < 0 ? 1 : 0 .. $]);
      case 'x', 'o': {
        if (argument.kind == null_) {
          text = "null";
          break;
        }
        if (argument.kind != integer) {
          mismatch();
        }
        const value = argument.bits == 64 ? argument.integer : argument.integer & ((1L << argument.bits) - 1);
        auto digits = (cast(ulong) value).to!string(specifier.conversion == 'x' ? 16 : 8);
        if (specifier.conversion == 'x') {
          import std.string : toLower;

          digits = digits.toLower;
        }
        if (specifier.isAlternate) {
          digits = (specifier.conversion == 'x' ? "0x" : "0") ~ digits;
        }
        text = fillZeros(digits, specifier, 0).to!wstring;
        break;
      }
      case 'f', 'e', 'g': {
        if (argument.kind == null_) {
          text = "null";
          break;
        }
        if (argument.kind != floating) {
          mismatch();
        }
        const value = argument.floating;
        const isNegative = value < 0 || (value == 0 && 1 / value < 0);
        if (value != value || value == double.infinity || value == -double.infinity) {
          text = value != value ? "NaN"w : isNegative ? (specifier.isParenthesized ? "(Infinity)"w : "-Infinity"w)
            : specifier.isPlus ? "+Infinity"w : "Infinity"w;
          break;
        }
        const magnitude = isNegative ? -value : value;
        string digits;
        const precision = specifier.precision < 0 ? 6 : specifier.precision;
        if (specifier.conversion == 'f') {
          digits = fixed(magnitude, precision, argument.isFloat);
        } else if (specifier.conversion == 'e') {
          digits = scientific(magnitude, precision, argument.isFloat);
        } else {
          const significant = precision == 0 ? 1 : precision;
          if (magnitude == 0) {
            digits = fixed(0, significant - 1, false);
          } else {
            // The rounded number decides about the notation
            const rounded = round(shortestDigits(magnitude, argument.isFloat), significant);
            digits = rounded.exponent > -4 && rounded.exponent <= significant
              ? fixed(magnitude, significant - rounded.exponent, argument.isFloat)
              : scientific(magnitude, significant - 1, argument.isFloat);
          }
        }
        text = number(specifier, isNegative, digits);
        break;
      }
      default: assert(false);
    }
    if (specifier.precision >= 0 && (specifier.conversion == 's' || specifier.conversion == 'b')
        && text.length > specifier.precision) {
      text = text[0 .. specifier.precision];
    }
    if (specifier.isUpper) {
      text = text.toUpper;
    }
    return pad(text, specifier);
  }
}

private wstring plainText(FormatArgument argument) {
  final switch (argument.kind) with (FormatArgument.Kind) {
    case null_: return "null";
    case boolean: return argument.integer ? "true"w : "false"w;
    case character: return primitiveText(TypeKind.char_, argument.integer, 0);
    case integer: return integerText(argument.integer);
    case floating: return primitiveText(argument.isFloat ? TypeKind.float_ : TypeKind.double_, 0, argument.floating);
    case text: return argument.text;
  }
}

private string fillZeros(string digits, const Specifier specifier, size_t others) {
  if (!specifier.isZero || specifier.width < 0) {
    return digits;
  }
  import std.array : replicate;

  const length = digits.length + others;
  return length < specifier.width ? "0".replicate(specifier.width - length) ~ digits : digits;
}

/// Add grouping, sign and padding to the digits of a decimal number.
private wstring number(const Specifier specifier, bool isNegative, string digits) {
  if (specifier.isGrouped) {
    size_t end;
    while (end < digits.length && digits[end] != '.') {
      end++;
    }
    string grouped;
    foreach (i, c; digits[0 .. end]) {
      if (i && (end - i) % 3 == 0) {
        grouped ~= ',';
      }
      grouped ~= c;
    }
    digits = grouped ~ digits[end .. $];
  }
  const prefix = isNegative ? (specifier.isParenthesized ? "(" : "-") : specifier.isPlus ? "+" : specifier.isSpace ? " " : "";
  const suffix = isNegative && specifier.isParenthesized ? ")" : "";
  return pad(prefix ~ fillZeros(digits, specifier, prefix.length + suffix.length) ~ suffix, specifier);
}

/// Round half up in the decimal system, based on the shortest digits like Java does.
private Digits round(Digits number, long count) {
  if (count >= cast(long) number.digits.length) {
    return number;
  }
  if (count < 0) {
    return Digits("0".dup, number.exponent);
  }
  const isUp = number.digits[cast(size_t) count] >= '5';
  auto digits = number.digits[0 .. cast(size_t) count].dup;
  if (isUp) {
    size_t i = digits.length;
    while (i > 0 && digits[i - 1] == '9') {
      digits[--i] = '0';
    }
    if (i > 0) {
      digits[i - 1]++;
    } else {
      digits = '1' ~ digits;
      number.exponent++;
    }
  }
  return Digits(digits.length ? digits : "0".dup, number.exponent);
}

private string fixed(double value, int precision, bool isFloat) {
  auto digits = value == 0 ? Digits("0".dup, 1) : shortestDigits(value, isFloat);
  digits = round(digits, cast(long) digits.exponent + precision);
  char[] result;
  foreach (i; 0 .. digits.exponent) {
    result ~= i < digits.digits.length ? digits.digits[i] : '0';
  }
  if (digits.exponent <= 0) {
    result ~= '0';
  }
  if (precision) {
    result ~= '.';
    foreach (i; 0 .. precision) {
      const position = digits.exponent + i;
      result ~= position >= 0 && position < digits.digits.length ? digits.digits[position] : '0';
    }
  }
  return result.idup;
}

private string scientific(double value, int precision, bool isFloat) {
  auto digits = value == 0 ? Digits("0".dup, 1) : round(shortestDigits(value, isFloat), precision + 1L);
  char[] result = digits.digits[0 .. 1].dup;
  if (precision) {
    result ~= '.';
    foreach (i; 1 .. precision + 1) {
      result ~= i < digits.digits.length ? digits.digits[i] : '0';
    }
  }
  const exponent = digits.exponent - 1;
  const magnitude = (exponent < 0 ? -exponent : exponent).to!string;
  return result.idup ~ "e" ~ (exponent < 0 ? "-" : "+") ~ (magnitude.length < 2 ? "0" : "") ~ magnitude;
}

unittest {
  FormatArgument integer(long value) {
    auto result = FormatArgument(FormatArgument.Kind.integer, "java.lang.Integer", value);
    result.bits = 32;
    return result;
  }

  FormatArgument floating(double value) {
    return FormatArgument(FormatArgument.Kind.floating, "java.lang.Double", 0, value);
  }

  void check(wstring format, FormatArgument argument, wstring expected) {
    const actual = formatText(format, [argument], 1000);
    assert(actual == expected, actual.to!string ~ " instead of " ~ expected.to!string);
  }

  check("%5d|", integer(42), "   42|");
  check("%-5d|", integer(42), "42   |");
  check("%05d", integer(-42), "-0042");
  check("%,d", integer(1234567), "1,234,567");
  check("%x", integer(-1), "ffffffff");
  check("%.2f", floating(1.005), "1.01");
  check("%.0f", floating(2.5), "3");
  check("%8.3f", floating(3.14159), "   3.142");
  check("%.1f", floating(0.04), "0.0");
  check("%.1f", floating(0.05), "0.1");
  check("%.2f", floating(0.999), "1.00");
  check("%f", floating(1e10), "10000000000.000000");
  check("%e", floating(12345.678), "1.234568e+04");
  check("%.3g", floating(0.00012345), "0.000123");
  check("%(,.2f", floating(-1234.5), "(1,234.50)");
}
