module uim.compilers.fortran.domain.services.formatter;

import std.algorithm : max;
import std.array : Appender, replicate;
import std.ascii : isDigit, toUpper;
import std.conv : to;
import std.format : format;
import std.math : abs;
import std.string : indexOf;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types;

@safe:

/// List-directed output: `PRINT *`. Values are separated by one blank.
string formatList(const Constant[] items) {
  Appender!string output;
  foreach (i, item; items) {
    // Neighbouring strings are not separated
    if (i == 0 || item.type != DataType.text || items[i - 1].type != DataType.text) {
      output ~= ' ';
    }
    output ~= toText(item);
  }
  return output.data;
}

/// Shortest representation of a value.
string toText(const Constant item) {
  final switch (item.type) {
    case DataType.integer: return item.value.integer.to!string;
    case DataType.real_: return formatReal(item.value.real_);
    case DataType.logical: return item.value.integer ? "T" : "F";
    case DataType.text: return item.value.text;
  }
}

/// Element of a format such as `(I5, 3F8.2, 'text')`.
struct FormatItem {
  char kind;        /// I F E S(ES) G A L X T / : ' (
  int repeat = 1;   /// -1 for `*`
  int width = -1;   /// -1 if absent
  int digits = -1;  /// -1 if absent
  string text;      /// Literal text
  FormatItem[] group;

  bool isData() const pure nothrow @nogc {
    switch (kind) {
      case 'I', 'F', 'E', 'S', 'G', 'A', 'L': return true;
      case '(':
        foreach (ref item; group) {
          if (item.isData) {
            return true;
          }
        }
        return false;
      default: return false;
    }
  }
}

/// Parse a format string including its parentheses.
FormatItem[] parseFormat(string text) {
  auto parser = FormatParser(text);
  return parser.parse();
}

private struct FormatParser {
  private enum maxNumber = 10_000;
  private enum maxDepth = 20;

  private string _text;
  private size_t _index;

  FormatItem[] parse() {
    skipBlanks();
    if (!accept('(')) {
      fail("it has to start with '('");
    }
    auto result = parseGroup(1);
    skipBlanks();
    if (_index < _text.length) {
      fail("unexpected text after the last ')'");
    }
    return result;
  }

  private noreturn fail(string message) {
    throw new FortranRuntimeException("Invalid format " ~ _text ~ ": " ~ message);
  }

  private char current() const {
    return _index < _text.length ? toUpper(_text[_index]) : '\0';
  }

  private void skipBlanks() {
    while (current == ' ') {
      _index++;
    }
  }

  private bool accept(char c) {
    if (current != c) {
      return false;
    }
    _index++;
    return true;
  }

  /// Returns -1 if there is no number.
  private int parseNumber() {
    if (!isDigit(current)) {
      return -1;
    }
    int result;
    while (isDigit(current)) {
      result = result * 10 + (current - '0');
      if (result > maxNumber) {
        fail("a number is too large");
      }
      _index++;
    }
    return result;
  }

  private FormatItem[] parseGroup(int depth) {
    if (depth > maxDepth) {
      fail("it is nested too deeply");
    }
    FormatItem[] result;
    while (true) {
      skipBlanks();
      if (accept(')')) {
        return result;
      }
      if (accept(',')) {
        continue;
      }
      if (_index >= _text.length) {
        fail("')' is missing");
      }
      result ~= parseItem(depth);
    }
  }

  private FormatItem parseItem(int depth) {
    FormatItem item;
    const c = current;
    if (c == '\'' || c == '"') {
      item.kind = '\'';
      item.text = parseLiteral();
      return item;
    }
    if (c == '*') {
      _index++;
      item.repeat = -1;
    } else if (isDigit(c)) {
      item.repeat = parseNumber();
      if (item.repeat == 0) {
        fail("a repeat count cannot be 0");
      }
    }
    skipBlanks();
    item.kind = current;
    _index++;
    switch (item.kind) {
      case '(':
        item.group = parseGroup(depth + 1);
        if (item.group.length == 0 || (item.repeat < 0 && !item.isData)) {
          fail("a group needs an item for data");
        }
        return item;
      case 'X', '/', ':': break;
      case 'T':
        item.width = parseNumber();
        if (item.width < 1) {
          fail("T needs a column");
        }
        break;
      case 'I', 'A', 'L', 'F', 'G', 'D', 'E':
        if (item.kind == 'E' && accept('S')) {
          item.kind = 'S';
        } else if (item.kind == 'D') {
          item.kind = 'E';
        }
        item.width = parseNumber();
        if (accept('.')) {
          item.digits = parseNumber();
          if (item.digits < 0) {
            fail("digits are missing after '.'");
          }
        }
        if (item.kind != 'I' && item.digits > 60) {
          fail("too many digits");
        }
        if ((item.kind == 'E' || item.kind == 'S') && current == 'E') {
          fail("the size of the exponent cannot be chosen");
        }
        const needsWidth = item.kind != 'A' && item.kind != 'L';
        const needsDigits = item.kind == 'F' || item.kind == 'E' || item.kind == 'S'
          || (item.kind == 'G' && item.width > 0);
        if ((needsWidth && item.width < 0) || (needsDigits && item.digits < 0)) {
          fail(item.kind == 'S' ? "ES needs a width and digits, for example ES12.4"
              : item.kind ~ " needs a width" ~ (needsDigits ? " and digits" : ""));
        }
        break;
      default:
        fail(item.kind == '\0' ? "')' is missing" : "'" ~ item.kind ~ "' is not supported");
    }
    if (item.repeat < 0) {
      fail("'*' has to be followed by '('");
    }
    return item;
  }

  private string parseLiteral() {
    const quote = _text[_index++];
    string result;
    while (true) {
      const start = _index;
      while (_index < _text.length && _text[_index] != quote) {
        _index++;
      }
      result ~= _text[start .. _index];
      if (_index >= _text.length) {
        fail("a closing quote is missing");
      }
      _index++;
      if (_index >= _text.length || _text[_index] != quote) {
        return result;
      }
      result ~= quote;
      _index++;
    }
  }
}

/**
 * Output with a parsed format.
 *
 * Params:
 *   maxBytes = the output is aborted when it gets longer
 */
string formatRecord(const FormatItem[] items, const Constant[] values, size_t maxBytes) {
  auto renderer = Renderer(values, maxBytes);
  return renderer.render(items);
}

private struct Renderer {
  private enum maxWork = 10_000_000;

  private const(Constant)[] _values;
  private size_t _maxBytes;
  private Appender!string _lines; /// Finished lines
  private string _line;
  private size_t _column;         /// Zero-based position of the next character
  private size_t _lineLength;     /// Characters in `_line`
  private Appender!string _tail;  /// Text appended to `_line`, joined when needed
  private size_t _work;
  private size_t _bytes;

  this(const(Constant)[] values, size_t maxBytes) {
    _values = values;
    _maxBytes = maxBytes;
  }

  string render(const FormatItem[] items) {
    const(FormatItem)[] rest = items;
    while (!process(rest) && _values.length) {
      // The format is repeated from its last group
      size_t start;
      foreach (i, ref item; items) {
        if (item.kind == '(') {
          start = i;
        }
      }
      rest = items[start .. $];
      bool hasData;
      foreach (ref item; rest) {
        hasData |= item.isData;
      }
      if (!hasData) {
        throw new FortranRuntimeException("The format has no item for the data");
      }
      newLine();
    }
    _lines ~= line();
    return _lines.data;
  }

  /// Returns true if the output ends before the end of the items.
  private bool process(const FormatItem[] items) {
    foreach (ref item; items) {
      for (int i; item.repeat < 0 || i < item.repeat; i++) {
        if (++_work > maxWork) {
          throw new LimitExceededException("The format takes too long");
        }
        switch (item.kind) {
          case '(':
            if (process(item.group)) {
              return true;
            }
            break;
          case '\'': put(item.text); break;
          case 'X': _column++; break;
          case 'T': _column = item.width - 1; break;
          case '/': newLine(); break;
          case ':':
            if (_values.length == 0) {
              return true;
            }
            break;
          default:
            if (_values.length == 0) {
              return true;
            }
            put(edit(item, _values[0]));
            _values = _values[1 .. $];
        }
      }
    }
    return false;
  }

  private string line() {
    if (_tail.data.length) {
      _line ~= _tail.data;
      _tail = Appender!string.init;
    }
    return _line;
  }

  private void newLine() {
    _lines ~= line();
    _lines ~= '\n';
    count(1);
    _line = null;
    _column = 0;
    _lineLength = 0;
  }

  private void count(size_t bytes) {
    _bytes += bytes;
    if (_bytes > _maxBytes) {
      throw new LimitExceededException("The program printed too much");
    }
  }

  /// Write at the current column, which X and T can move.
  private void put(string text) {
    if (text.length == 0) {
      return;
    }
    if (_column > _lineLength) {
      const gap = _column - _lineLength;
      count(gap);
      _tail ~= " ".replicate(gap);
      _lineLength = _column;
    }
    count(text.length);
    const length = characterCount(text);
    if (_column == _lineLength) {
      _tail ~= text;
      _lineLength += length;
    } else {
      const existing = line();
      _work += existing.length / 16;
      _line = existing[0 .. byteOffset(existing, _column)] ~ text ~ existing[byteOffset(existing, _column + length) .. $];
      _lineLength = max(_lineLength, _column + length);
    }
    _column += length;
  }
}

private noreturn mismatch(char kind, DataType type) {
  throw new FortranRuntimeException("The format " ~ (kind == 'S' ? "ES" : [kind].idup) ~ " does not fit to a value of type "
      ~ type.displayName);
}

/// Right-aligned text, or asterisks if it does not fit. A width of 0 means the minimum.
private string align_(string text, int width) {
  if (width <= 0) {
    return text;
  }
  const length = characterCount(text);
  return length > width ? "*".replicate(width) : " ".replicate(width - length) ~ text;
}

private string edit(const ref FormatItem item, const ref Constant value) {
  const type = value.type;
  switch (item.kind) {
    case 'I':
      if (type != DataType.integer) {
        mismatch('I', type);
      }
      return editInteger(item, value.value.integer);
    case 'F':
      if (type != DataType.real_) {
        mismatch('F', type);
      }
      return editFixed(value.value.real_, item.width, item.digits);
    case 'E', 'S':
      if (type != DataType.real_) {
        mismatch(item.kind, type);
      }
      return align_(editExponent(value.value.real_, item.digits, item.kind == 'S'), item.width);
    case 'L':
      if (type != DataType.logical) {
        mismatch('L', type);
      }
      return align_(toText(value), item.width);
    case 'A':
      return editText(item, value);
    default:
      if (type == DataType.real_ && item.width > 0) {
        return editGeneral(value.value.real_, item.width, item.digits);
      }
      return align_(toText(value), item.width);
  }
}

private string editInteger(const ref FormatItem item, long value) {
  auto text = value.to!string;
  const isNegative = value < 0;
  auto digits = isNegative ? text[1 .. $] : text;
  if (item.digits > cast(int) digits.length) {
    digits = "0".replicate(item.digits - digits.length) ~ digits;
  }
  return align_(isNegative ? "-" ~ digits : digits, item.width);
}

private string editFixed(double value, int width, int digits) {
  auto text = format("%.*f", digits, value);
  if (digits == 0) {
    text ~= ".";
  }
  // The zero before the point is optional and dropped if there is no room for it
  if (width == 0 || characterCount(text) > width) {
    if (text.length > 2 && text[0 .. 2] == "0.") {
      text = text[1 .. $];
    } else if (text.length > 3 && text[0 .. 3] == "-0.") {
      text = "-" ~ text[2 .. $];
    }
  }
  return align_(text, width);
}

private string editExponent(double value, int digits, bool isScientific) {
  if (!isScientific && digits == 0) {
    throw new FortranRuntimeException("The format E needs at least one digit");
  }
  // D writes d.ddde+xx, which is already the form of ES. E uses 0.dddd with the next exponent.
  const text = format("%.*e", isScientific ? digits : digits - 1, abs(value));
  const position = text.indexOf('e');
  auto mantissa = text[0 .. position];
  auto exponent = text[position + 1 .. $].to!int;
  if (isScientific) {
    if (digits == 0) {
      mantissa ~= ".";
    }
  } else {
    mantissa = "0." ~ mantissa[0 .. 1] ~ (mantissa.length > 2 ? mantissa[2 .. $] : "");
    if (value != 0) {
      exponent++;
    }
  }
  const sign = exponent < 0 ? "-" : "+";
  // Large exponents push out the letter
  const suffix = abs(exponent) < 100 ? format("E%s%02d", sign, abs(exponent)) : format("%s%03d", sign, abs(exponent));
  return (value < 0 ? "-" : "") ~ mantissa ~ suffix;
}

private string editGeneral(double value, int width, int digits) {
  double limit = 0.1;
  const magnitude = abs(value);
  if (value == 0) {
    return width > 4 ? editFixed(value, width - 4, max(digits - 1, 0)) ~ "    " : "*".replicate(width);
  }
  if (magnitude >= limit && width > 4) {
    foreach (integerDigits; 0 .. digits + 1) {
      if (magnitude < 10.0 ^^ integerDigits) {
        return editFixed(value, width - 4, digits - integerDigits) ~ "    ";
      }
    }
  }
  return align_(editExponent(value, max(digits, 1), false), width);
}

private string editText(const ref FormatItem item, const ref Constant value) {
  if (value.type != DataType.text) {
    mismatch('A', value.type);
  }
  const text = value.value.text;
  if (item.width < 0) {
    return text;
  }
  return characterCount(text) > item.width ? fit(text, item.width) : align_(text, item.width);
}

version (unittest) {
  private string formatted(T...)(string format, T values) {
    Constant[] items;
    foreach (value; values) {
      static if (is(typeof(value) == string)) {
        items ~= Constant(DataType.text, Value.of(value));
      } else static if (is(typeof(value) == bool)) {
        items ~= Constant(DataType.logical, Value.of(value));
      } else static if (is(typeof(value) == double)) {
        items ~= Constant(DataType.real_, Value.of(value));
      } else {
        items ~= Constant(DataType.integer, Value.of(cast(long) value));
      }
    }
    return formatRecord(parseFormat(format), items, 1000);
  }
}

unittest {
  import std.exception : assertThrown;

  void same(string actual, string expected) {
    assert(actual == expected, "'" ~ actual ~ "' instead of '" ~ expected ~ "'");
  }

  same(formatted("(I5,I0,I5.3,I2)", 42, -7, 5, 100), "   42-7  005**");
  same(formatted("(F8.3,F0.2,F5.1,F4.0)", 3.14159, 0.5, -0.04, 2.0), "   3.142.50 -0.0  2.");
  same(formatted("(F4.3,F3.1)", 0.5, 100.0), ".500***");
  same(formatted("(E12.4,ES12.4,E10.3)", 1234.56, 1234.56, 0.0), "  0.1235E+04  1.2346E+03 0.000E+00");
  same(formatted("(ES10.2)", 1e-120), "  1.00-120");
  same(formatted("(G12.4,G12.4,G0)", 12.5, 1e10, 7), "   12.50      0.1000E+117");
  same(formatted("(A,A3,A5,L2)", "ab", "wxyz", "ä", true), "abwxy    ä T");
  same(formatted("(1X,A,T1,'x',T6,A)", "abc", "z"), "xabc z");
  same(formatted("(2(I2,','),'end')", 1, 2), " 1, 2,end");
  same(formatted("(I2,',')", 1, 2), " 1,\n 2,");
  same(formatted("('a',3(I2))", 1, 2, 3, 4), "a 1 2 3\n 4");
  same(formatted("(*(I0,:,', '))", 1, 2, 3), "1, 2, 3");
  same(formatted("(I1/I1)", 1, 2), "1\n2");
  same(formatted("('it''s')"), "it's");
  foreach (bad; ["", "I5", "(I5", "(I)", "(F5)", "(Q5)", "('a)", "(I5))", "(*I5)", "(*('a'))", "(0I5)", "(F5.)", "(I99999)"]) {
    assertThrown!FortranRuntimeException(parseFormat(bad), bad);
  }
  assertThrown!FortranRuntimeException(formatted("(I5)", 1.0));
  assertThrown!FortranRuntimeException(formatted("('a')", 1));
  assertThrown!LimitExceededException(formatted("(9999('aaaa'))"));
  assertThrown!LimitExceededException(formatted("(9999(9999(9999(T1))))"));
}
