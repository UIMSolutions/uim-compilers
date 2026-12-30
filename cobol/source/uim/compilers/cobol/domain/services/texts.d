module uim.compilers.cobol.domain.services.texts;

import std.algorithm : among, min;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;

@safe:

// All storage and all runtime texts consist of code points, so that one
// character of a picture is always one character of the text.

const(dchar)[] withoutTrailingBlanks(const(dchar)[] text) pure nothrow @nogc {
  while (text.length && text[$ - 1] == ' ') {
    text = text[0 .. $ - 1];
  }
  return text;
}

const(dchar)[] withoutLeadingBlanks(const(dchar)[] text) pure nothrow @nogc {
  while (text.length && text[0] == ' ') {
    text = text[1 .. $];
  }
  return text;
}

/// Order of two texts. The shorter one counts as padded with blanks.
int compareTexts(const(dchar)[] left, const(dchar)[] right) pure nothrow @nogc {
  const common = min(left.length, right.length);
  foreach (i; 0 .. common) {
    if (left[i] != right[i]) {
      return left[i] < right[i] ? -1 : 1;
    }
  }
  return left.length > common ? compareRepeated(left[common .. $], " "d) : -compareRepeated(right[common .. $], " "d);
}

/// Order of a text and a pattern that is repeated up to the same length.
int compareRepeated(const(dchar)[] text, const(dchar)[] pattern) pure nothrow @nogc {
  size_t j;
  foreach (c; text) {
    if (c != pattern[j]) {
      return c < pattern[j] ? -1 : 1;
    }
    j = j + 1 == pattern.length ? 0 : j + 1;
  }
  return 0;
}

bool startsWithText(const(dchar)[] text, const(dchar)[] prefix) pure nothrow @nogc {
  return text.length >= prefix.length && text[0 .. prefix.length] == prefix;
}

bool belongsTo(const(dchar)[] text, ClassKind kind) pure nothrow @nogc {
  import std.uni : isAlpha, isLower, isUpper;

  foreach (c; text) {
    bool fits;
    final switch (kind) {
      case ClassKind.numeric: fits = c >= '0' && c <= '9'; break;
      case ClassKind.alphabetic: fits = c == ' ' || isAlpha(c); break;
      case ClassKind.alphabeticLower: fits = c == ' ' || isLower(c); break;
      case ClassKind.alphabeticUpper: fits = c == ' ' || isUpper(c); break;
    }
    if (!fits) {
      return false;
    }
  }
  return true;
}

/**
 * Convert a text to a number. Blanks count as 0.
 *
 * Params: isEdited = ignore the characters that an edited picture can insert
 */
bool parseNumber(const(dchar)[] text, bool isEdited, out Decimal number) pure nothrow @nogc {
  text = text.withoutLeadingBlanks.withoutTrailingBlanks;
  bool isNegative, hasSign, hasPoint, hasDigits;
  if (text.length > 2 && text[$ - 2 .. $].among("CR"d, "DB"d, "cr"d, "db"d)) {
    isNegative = hasSign = true;
    text = text[0 .. $ - 2].withoutTrailingBlanks;
  }
  int count;
  foreach (i, c; text) {
    if (c >= '0' && c <= '9') {
      if (number.value != 0L || c != '0') {
        count++;
      }
      if (count > Decimal.maxDigits || number.scale == Decimal.maxDigits) {
        return false;
      }
      number.value = number.value * 10L + long(c - '0');
      number.scale += hasPoint;
      hasDigits = true;
    } else if (c == '.' && !hasPoint) {
      hasPoint = true;
    } else if ((c == '+' || c == '-') && !hasSign && (!hasDigits || i + 1 == text.length || isEdited)) {
      hasSign = true;
      isNegative = c == '-';
    } else if (c == ' ' && (isEdited || !hasDigits || hasOnlySign(text[i .. $]))) {
      continue;
    } else if (!isEdited || !c.among(',', '$', '*', '/')) {
      return false;
    }
  }
  if (isNegative) {
    number.value = -number.value;
  }
  return hasDigits || (text.length == 0) || isEdited;
}

private bool hasOnlySign(const(dchar)[] text) pure nothrow @nogc {
  text = text.withoutLeadingBlanks;
  return text.length == 1 && (text[0] == '+' || text[0] == '-');
}

unittest {
  assert(compareTexts("a"d, "a  "d) == 0 && compareTexts("a"d, "b"d) < 0 && compareTexts("ab"d, "a"d) > 0);
  assert(compareTexts(""d, "a"d) < 0);
  assert(compareRepeated("abab"d, "ab"d) == 0 && compareRepeated("abb"d, "ab"d) > 0);
  assert("aB "d.belongsTo(ClassKind.alphabetic) && !"a1"d.belongsTo(ClassKind.alphabetic));

  string convert(dstring text, bool isEdited = false) {
    Decimal number;
    return parseNumber(text, isEdited, number) ? number.toString : "error";
  }

  assert(convert(" -12.50 ") == "-12.5" && convert("12-") == "-12" && convert("12 -") == "-12" && convert("  ") == "0");
  assert(convert("007") == "7" && convert(".5") == "0.5" && convert("5CR") == "-5" && convert("- 5") == "-5");
  assert(convert("1 2") == "error" && convert("x") == "error" && convert("1,000") == "error" && convert("-") == "error");
  assert(convert("$1,234.50-", true) == "-1234.5" && convert("**12", true) == "12");
}
