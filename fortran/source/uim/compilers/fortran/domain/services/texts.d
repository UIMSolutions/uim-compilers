module uim.compilers.fortran.domain.services.texts;

import std.algorithm : min;
import std.array : replace, replicate;
import std.ascii : isDigit, toLower;
import std.conv : ConvException, parse, to;
import std.format : format;
import std.math : isFinite;
import std.string : indexOf;

@safe:

// Fortran counts characters while D strings count bytes. These helpers translate
// between both, so that slicing never cuts a UTF-8 sequence apart.

/// Number of code points.
size_t characterCount(string text) pure nothrow @nogc {
  size_t count;
  foreach (i; 0 .. text.length) {
    count += (text[i] & 0xC0) != 0x80;
  }
  return count;
}

/// Byte offset of the character with the given zero-based index, clamped to the length.
size_t byteOffset(string text, size_t character) pure nothrow @nogc {
  size_t count;
  foreach (i; 0 .. text.length) {
    if ((text[i] & 0xC0) != 0x80) {
      if (count == character) {
        return i;
      }
      count++;
    }
  }
  return text.length;
}

/// Pad with blanks or cut to an exact number of characters.
string fit(string text, size_t length) pure nothrow {
  const count = characterCount(text);
  if (count == length) {
    return text;
  }
  return count > length ? text[0 .. byteOffset(text, length)] : text ~ " ".replicate(length - count);
}

string withoutTrailingBlanks(string text) pure nothrow @nogc {
  while (text.length && text[$ - 1] == ' ') {
    text = text[0 .. $ - 1];
  }
  return text;
}

/// Order of two strings. The shorter one counts as padded with blanks.
int compareTexts(string left, string right) pure nothrow @nogc {
  const common = min(left.length, right.length);
  foreach (i; 0 .. common) {
    if (left[i] != right[i]) {
      return left[i] < right[i] ? -1 : 1;
    }
  }
  foreach (c; left[common .. $]) {
    if (c != ' ') {
      return c < ' ' ? -1 : 1;
    }
  }
  foreach (c; right[common .. $]) {
    if (c != ' ') {
      return c < ' ' ? 1 : -1;
    }
  }
  return 0;
}

/// Find `needle` in linear time. Returns -1 when missing.
ptrdiff_t findText(string haystack, string needle, bool fromEnd = false) pure nothrow {
  if (needle.length > haystack.length) {
    return -1;
  }
  if (needle.length == 0) {
    return fromEnd ? haystack.length : 0;
  }

  // Knuth-Morris-Pratt keeps hostile inputs from causing quadratic work.
  auto fallback = new size_t[needle.length];
  size_t matched;
  foreach (i; 1 .. needle.length) {
    while (matched > 0 && needle[i] != needle[matched]) {
      matched = fallback[matched - 1];
    }
    matched += needle[i] == needle[matched];
    fallback[i] = matched;
  }

  ptrdiff_t result = -1;
  matched = 0;
  foreach (i; 0 .. haystack.length) {
    while (matched > 0 && (matched == needle.length || haystack[i] != needle[matched])) {
      matched = fallback[matched - 1];
    }
    matched += haystack[i] == needle[matched];
    if (matched == needle.length) {
      result = i + 1 - needle.length;
      if (!fromEnd) {
        break;
      }
    }
  }
  return result;
}

/// Length of the unsigned number at the start of `text`, 0 if there is none.
size_t numberLength(string text, out bool isReal) pure nothrow @nogc {
  size_t i, digits;
  for (; i < text.length && isDigit(text[i]); i++) {
    digits++;
  }
  if (i < text.length && text[i] == '.') {
    size_t j = i + 1;
    for (; j < text.length && isDigit(text[j]); j++) {
      digits++;
    }
    if (digits > 0) {
      isReal = true;
      i = j;
    }
  }
  if (digits == 0) {
    return 0;
  }
  if (i < text.length && (toLower(text[i]) == 'e' || toLower(text[i]) == 'd')) {
    size_t j = i + 1;
    if (j < text.length && (text[j] == '+' || text[j] == '-')) {
      j++;
    }
    if (j < text.length && isDigit(text[j])) {
      while (j < text.length && isDigit(text[j])) {
        j++;
      }
      i = j;
      isReal = true;
    }
  }
  return i;
}

/// Convert a literal measured by `numberLength`. Returns false when it is out of range.
bool toReal(string literal, out double value) {
  try {
    auto normalized = literal.replace("d", "e").replace("D", "e");
    if (normalized[0] == '.') {
      normalized = "0" ~ normalized;
    }
    value = parse!double(normalized);
    return isFinite(value);
  } catch (ConvException) {
    return false;
  }
}

private string withoutSign(string text, out bool isNegative) {
  if (text.length && (text[0] == '-' || text[0] == '+')) {
    isNegative = text[0] == '-';
    return text[1 .. $];
  }
  return text;
}

/// Convert user input. The whole text has to be an integer.
bool parseInteger(string text, out long value) {
  bool isNegative, isReal;
  const digits = withoutSign(text, isNegative);
  if (digits.length == 0 || numberLength(digits, isReal) != digits.length || isReal) {
    return false;
  }
  try {
    value = (isNegative ? "-" ~ digits : digits).to!long;
    return true;
  } catch (ConvException) {
    return false;
  }
}

/// Convert user input. The whole text has to be a number.
bool parseReal(string text, out double value) {
  bool isNegative, isReal;
  const digits = withoutSign(text, isNegative);
  if (digits.length == 0 || numberLength(digits, isReal) != digits.length || !toReal(digits, value)) {
    return false;
  }
  if (isNegative) {
    value = -value;
  }
  return true;
}

/// Shortest usual notation with up to 15 significant digits, always recognizable as a real number.
string formatReal(double value) {
  auto text = format("%.15G", value);
  if (text.indexOf('.') < 0) {
    const exponent = text.indexOf('E');
    text = exponent < 0 ? text ~ ".0" : text[0 .. exponent] ~ ".0" ~ text[exponent .. $];
  }
  return text;
}

unittest {
  assert(characterCount("äöü") == 3 && byteOffset("aäb", 2) == 3);
  assert(fit("ä", 3) == "ä  " && fit("äöü", 2) == "äö" && fit("abc", 0) == "");
  assert(compareTexts("a", "a  ") == 0 && compareTexts("a", "b") < 0 && compareTexts("ab", "a") > 0);
  assert(findText("aaab", "ab") == 2 && findText("abab", "ab", true) == 2 && findText("aaa", "aa", true) == 1);
  assert(findText("abc", "x") == -1 && findText("abc", "") == 0 && findText("abc", "", true) == 3);

  bool isReal;
  assert(numberLength("1.5e3x", isReal) == 5 && isReal);
  assert(numberLength("12e", isReal) == 2 && !isReal);
  assert(numberLength(".", isReal) == 0);
  long integer;
  assert(parseInteger("-9223372036854775808", integer) && integer == long.min);
  assert(!parseInteger("9223372036854775808", integer) && !parseInteger("1.0", integer) && !parseInteger("", integer));
  double real_;
  assert(parseReal("-1.5D3", real_) && real_ == -1500);
  assert(!parseReal("nan", real_) && !parseReal("1x", real_) && !parseReal("1e999", real_));

  assert(formatReal(3) == "3.0" && formatReal(0.1 + 0.2) == "0.3" && formatReal(1e20) == "1.0E+20");
}
