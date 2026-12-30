module uim.compilers.python.domain.services.texts;

import std.uni : isAlpha, isLower, isNumber, isUpper, isWhite, toLower, toUpper;

@safe:

/**
 * Byte offset of the first occurrence at or behind `start`, or -1.
 *
 * Long needles use the algorithm of Knuth, Morris and Pratt, because a simple
 * search could need the product of both lengths.
 */
ptrdiff_t findText(string text, string needle, size_t start = 0) {
  import std.string : indexOf;

  if (needle.length == 0) {
    return start;
  }
  if (start + needle.length > text.length) {
    return -1;
  }
  if (needle.length <= 16) {
    const found = (() @trusted => cast(immutable(ubyte)[]) text[start .. $])().findBytes(needle);
    return found < 0 ? -1 : found + start;
  }
  auto fallback = new int[needle.length];
  size_t length;
  foreach (i; 1 .. needle.length) {
    while (length > 0 && needle[i] != needle[length]) {
      length = fallback[length - 1];
    }
    length += needle[i] == needle[length];
    fallback[i] = cast(int) length;
  }
  length = 0;
  foreach (i; start .. text.length) {
    while (length > 0 && text[i] != needle[length]) {
      length = fallback[length - 1];
    }
    length += text[i] == needle[length];
    if (length == needle.length) {
      return i + 1 - length;
    }
  }
  return -1;
}

private ptrdiff_t findBytes(immutable(ubyte)[] text, string needle) {
  foreach (i; 0 .. text.length - needle.length + 1) {
    if (text[i] == needle[0]) {
      size_t matched = 1;
      while (matched < needle.length && text[i + matched] == needle[matched]) {
        matched++;
      }
      if (matched == needle.length) {
        return i;
      }
    }
  }
  return -1;
}

/// Byte offsets of all occurrences that do not overlap
size_t[] findAll(string text, string needle, long maximum = long.max) {
  size_t[] result;
  if (needle.length == 0) {
    return result;
  }
  if (needle.length <= 16) {
    size_t position;
    while (result.length < maximum) {
      const found = findText(text, needle, position);
      if (found < 0) {
        break;
      }
      result ~= found;
      position = found + needle.length;
    }
    return result;
  }
  // The table of long needles is only created once
  auto fallback = new int[needle.length];
  size_t length;
  foreach (i; 1 .. needle.length) {
    while (length > 0 && needle[i] != needle[length]) {
      length = fallback[length - 1];
    }
    length += needle[i] == needle[length];
    fallback[i] = cast(int) length;
  }
  length = 0;
  foreach (i; 0 .. text.length) {
    while (length > 0 && text[i] != needle[length]) {
      length = fallback[length - 1];
    }
    length += text[i] == needle[length];
    if (length == needle.length) {
      result ~= i + 1 - length;
      length = 0;
      if (result.length >= maximum) {
        break;
      }
    }
  }
  return result;
}

size_t countCodePoints(string text) pure nothrow @nogc {
  size_t result;
  foreach (unit; text) {
    result += (unit & 0xC0) != 0x80;
  }
  return result;
}

/// Remove whitespace, or the given characters, from the ends.
string stripText(string text, const(dchar)[] symbols, bool atStart, bool atEnd) {
  import std.algorithm : canFind;
  import std.range : back, empty, front, popBack, popFront;

  bool isStripped(dchar symbol) {
    return symbols is null ? isSpace(symbol) : symbols.canFind(symbol);
  }

  while (atStart && !text.empty && isStripped(text.front)) {
    text.popFront();
  }
  while (atEnd && !text.empty && isStripped(text.back)) {
    text.popBack();
  }
  return text;
}

bool isSpace(dchar symbol) {
  return symbol == ' ' || (symbol >= 9 && symbol <= 13) || (symbol >= 0x1C && symbol <= 0x1F)
    || (symbol >= 0x80 && isWhite(symbol));
}

/// First letter of every word in upper case, the others in lower case
string toTitle(string text) {
  import std.array : appender;

  auto result = appender!string;
  bool isInside;
  foreach (dchar symbol; text) {
    result ~= isInside ? symbol.toLower : symbol.toUpper;
    isInside = symbol.isAlpha;
  }
  return result.data;
}

/// Test every character of a text, which must not be empty.
bool allSymbols(string text, scope bool function(dchar) @safe test) {
  foreach (dchar symbol; text) {
    if (!test(symbol)) {
      return false;
    }
  }
  return text.length > 0;
}

/// Are all letters in the same case, and is there at least one?
bool hasCase(string text, bool upper) {
  bool hasLetter;
  foreach (dchar symbol; text) {
    if (upper ? symbol.isLower : symbol.isUpper) {
      return false;
    }
    hasLetter = hasLetter || (upper ? symbol.isUpper : symbol.isLower);
  }
  return hasLetter;
}

bool isDecimalDigit(dchar symbol) {
  return symbol >= '0' && symbol <= '9';
}

bool isLetterOrNumber(dchar symbol) {
  return symbol.isAlpha || symbol.isNumber;
}

bool isLetter(dchar symbol) {
  return symbol.isAlpha;
}

/// Lines with or without their line ending
string[] splitLines(string text, bool keepEnds) {
  string[] result;
  size_t start;
  size_t position;
  while (position < text.length) {
    const c = text[position];
    if (c == '\n' || c == '\r' || c == '\v' || c == '\f') {
      const end = position;
      position += c == '\r' && position + 1 < text.length && text[position + 1] == '\n' ? 2 : 1;
      result ~= text[start .. keepEnds ? position : end];
      start = position;
    } else {
      position++;
    }
  }
  if (start < text.length) {
    result ~= text[start .. $];
  }
  return result;
}

unittest {
  import std.array : replicate;

  assert(findText("aXbX", "X", 2) == 3 && findText("a", "ab") == -1 && findText("ab", "", 1) == 1);
  const needle = "ab".replicate(20) ~ "c";
  assert(findText("ab".replicate(50) ~ "c", needle) == 60);
  assert(findAll(needle ~ "-" ~ needle, needle) == [0, 42]);
  assert(findAll("aaaa", "aa") == [0, 2]);
  assert(stripText("  ä ", null, true, true) == "ä" && stripText("xyax", "xy"d, true, false) == "ax");
  assert(toTitle("hello wORLD") == "Hello World");
  assert(splitLines("a\r\nb\n\nc", false) == ["a", "b", "", "c"]);
}
