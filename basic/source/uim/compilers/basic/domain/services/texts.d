module uim.compilers.basic.domain.services.texts;

import std.ascii : isDigit, isHexDigit, isOctalDigit, toUpper;
import std.conv : ConvException, parse, to;
import std.format : format;
import std.math : isFinite;

@safe:

// BASIC counts characters while D strings count bytes. These helpers translate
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

/// Find `needle` at or after a byte offset in linear time. Returns -1 when missing.
ptrdiff_t findText(string haystack, string needle, size_t start) pure nothrow {
  if (start > haystack.length || needle.length > haystack.length - start) {
    return -1;
  }
  if (needle.length == 0) {
    return start;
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

  matched = 0;
  foreach (i; start .. haystack.length) {
    while (matched > 0 && haystack[i] != needle[matched]) {
      matched = fallback[matched - 1];
    }
    matched += haystack[i] == needle[matched];
    if (matched == needle.length) {
      return i + 1 - needle.length;
    }
  }
  return -1;
}

/// Length of the unsigned number literal at the start of `text`, 0 if there is none.
size_t numberLength(string text) pure nothrow @nogc {
  if (text.length > 2 && text[0] == '&') {
    const isHex = toUpper(text[1]) == 'H';
    if (!isHex && toUpper(text[1]) != 'O') {
      return 0;
    }
    size_t end = 2;
    while (end < text.length && (isHex ? isHexDigit(text[end]) : isOctalDigit(text[end]))) {
      end++;
    }
    return end > 2 ? end : 0;
  }

  size_t i, digits;
  for (; i < text.length && isDigit(text[i]); i++) {
    digits++;
  }
  if (i < text.length && text[i] == '.') {
    for (i++; i < text.length && isDigit(text[i]); i++) {
      digits++;
    }
  }
  if (digits == 0) {
    return 0;
  }
  if (i < text.length && toUpper(text[i]).isExponent) {
    size_t j = i + 1;
    if (j < text.length && (text[j] == '+' || text[j] == '-')) {
      j++;
    }
    if (j < text.length && isDigit(text[j])) {
      while (j < text.length && isDigit(text[j])) {
        j++;
      }
      i = j;
    }
  }
  return i;
}

private bool isExponent(char c) pure nothrow @nogc {
  return c == 'E' || c == 'D';
}

/// Convert a literal measured by `numberLength`. Returns false when it is out of range.
bool toNumber(string literal, out double value) {
  import std.array : replace;

  try {
    if (literal[0] == '&') {
      const radix = toUpper(literal[1]) == 'H' ? 16 : 8;
      // Like in classic BASIC, &HFFFFFFFF is -1
      value = cast(int) literal[2 .. $].to!uint(radix);
      return true;
    }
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

/// Convert user input or a DATA item. The whole text has to be a number.
bool parseNumber(string text, out double value) {
  import std.string : strip;

  text = text.strip;
  bool isNegative;
  if (text.length && (text[0] == '-' || text[0] == '+')) {
    isNegative = text[0] == '-';
    text = text[1 .. $];
  }
  const length = numberLength(text);
  if (length == 0 || length != text.length || !toNumber(text, value)) {
    return false;
  }
  if (isNegative) {
    value = -value;
  }
  return true;
}

/// Shortest usual notation with up to 15 significant digits.
string formatNumber(double value) {
  import std.math : abs, trunc;

  if (abs(value) < 1e15 && trunc(value) == value) {
    return (cast(long) value).to!string; // also turns -0 into 0
  }
  return format("%.15G", value);
}

unittest {
  assert(characterCount("äöü") == 3);
  assert(byteOffset("aäb", 2) == 3);
  assert(findText("aaab", "ab", 0) == 2);
  assert(findText("abab", "ab", 1) == 2);
  assert(findText("abc", "x", 0) == -1);
  assert(findText("abc", "", 3) == 3);

  double value;
  assert(numberLength("1.5E3x") == 5);
  assert(numberLength("1E") == 1);
  assert(numberLength(".") == 0);
  assert(parseNumber(" -1.5E3 ", value) && value == -1500);
  assert(parseNumber("&HFF", value) && value == 255);
  assert(!parseNumber("nan", value) && !parseNumber("1x", value) && !parseNumber("1E999", value));

  assert(formatNumber(0.1 + 0.2) == "0.3");
  assert(formatNumber(-0.0) == "0");
  assert(formatNumber(1e20) == "1E+20");
}
