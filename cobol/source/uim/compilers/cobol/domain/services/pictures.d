module uim.compilers.cobol.domain.services.pictures;

import std.algorithm : among;
import std.ascii : isDigit;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;

@safe:

enum maxPictureDigits = 31;
private enum maxMaskLength = 1_000;

/// Meaning of a PICTURE clause.
struct Picture {
  FieldKind kind;
  int length;
  int digits;
  int decimals;
  bool isSigned;
  string mask;  /// Expanded picture of edited items
  string error; /// Empty if the picture is valid
}

/// Analyze a picture in upper case.
Picture parsePicture(string text) pure {
  static Picture failure(string message) {
    Picture result;
    result.error = message;
    return result;
  }

  int[char] counts;
  string mask;
  long total;
  int digits, decimals;
  bool hasPoint;
  for (size_t i = 0; i < text.length;) {
    char symbol = text[i++];
    if (i < text.length && ((symbol == 'C' && text[i] == 'R') || (symbol == 'D' && text[i] == 'B'))) {
      i++;
      counts[symbol]++;
      mask ~= symbol == 'C' ? "CR" : "DB";
      total += 2;
      if (i < text.length) {
        return failure("CR and DB have to be at the end of a picture");
      }
      break;
    }
    if (!symbol.among('9', 'X', 'A', 'S', 'V', 'Z', '*', '+', '-', '$', ',', '.', 'B', '0', '/')) {
      return failure(symbol == 'P' ? "P is not supported in a picture"
        : "Unexpected character '" ~ symbol ~ "' in the picture");
    }
    long repeat = 1;
    if (i < text.length && text[i] == '(') {
      repeat = 0;
      i++;
      const start = i;
      while (i < text.length && isDigit(text[i]) && repeat < 1_000_000_000) {
        repeat = repeat * 10 + (text[i++] - '0');
      }
      if (i == start || i == text.length || text[i] != ')' || repeat == 0 || repeat > 100_000_000) {
        return failure("The repeat count in the picture is not valid");
      }
      i++;
    }
    counts[symbol] += cast(int) repeat;
    if (symbol == 'S' || symbol == 'V' || symbol == '.') {
      if (counts[symbol] > 1 || (symbol == 'S' && mask.length + total > 0) || (symbol != 'S' && hasPoint)) {
        return failure("'" ~ symbol ~ "' is misplaced in the picture");
      }
      hasPoint |= symbol != 'S';
    }
    if (symbol != 'S' && symbol != 'V') {
      total += repeat;
    }
    if (symbol.among('9', 'Z', '*', '+', '-', '$')) {
      digits = cast(int)(digits + repeat > 1_000 ? 1_000 : digits + repeat);
      if (hasPoint) {
        decimals = cast(int)(decimals + repeat > 1_000 ? 1_000 : decimals + repeat);
      }
    }
    if (symbol != 'S' && mask.length + repeat <= maxMaskLength) {
      foreach (n; 0 .. repeat) {
        mask ~= symbol;
      }
    }
  }
  if (total > 100_000_000) {
    return failure("The picture is too long");
  }
  if (total == 0) {
    return failure("The picture is empty");
  }

  int amount(string symbols) {
    int sum;
    foreach (symbol; symbols) {
      sum += counts.get(symbol, 0);
    }
    return sum;
  }

  Picture result;
  result.length = cast(int) total;
  result.mask = mask;
  const others = amount("Z*+-$,.CD");
  const insertions = amount("B0/");
  if (amount("XA")) {
    if (others || amount("SV")) {
      return failure("X and A cannot be combined with symbols for numbers");
    }
    if (insertions) {
      result.kind = FieldKind.alphanumericEdited;
      return total > maxMaskLength ? failure("The picture is too long") : result;
    }
    result.mask = null;
    result.kind = amount("X9") ? FieldKind.alphanumeric : FieldKind.alphabetic;
    return result;
  }
  result.isSigned = amount("S") > 0;
  if (!others && !insertions) {
    result.kind = FieldKind.display;
    result.mask = null;
  } else {
    result.kind = FieldKind.numericEdited;
    if (total > maxMaskLength) {
      return failure("The picture is too long");
    }
    if (result.isSigned) {
      return failure("S is not possible in an edited picture. Use + or -");
    }
    int floating;
    foreach (symbol; "+-$") {
      // The first floating symbol and a single one are no digits
      const number = counts.get(symbol, 0);
      digits -= number > 0;
      if (number == 1 && hasPoint && isAfterPoint(mask, symbol)) {
        decimals--;
      }
      floating += number > 1;
    }
    if (floating + (counts.get('Z', 0) > 0) + (counts.get('*', 0) > 0) > 1) {
      return failure("The picture suppresses zeros in different ways");
    }
    if (amount("+-") > 0 && amount("CD") > 0 || (counts.get('+', 0) && counts.get('-', 0))) {
      return failure("The picture has more than one sign");
    }
  }
  if (digits == 0) {
    return failure("The picture has no digits");
  }
  if (digits > maxPictureDigits) {
    return failure("The picture has more than 31 digits");
  }
  result.digits = digits;
  result.decimals = decimals;
  return result;
}

private size_t occurrences(string mask, char symbol) pure nothrow @nogc {
  size_t result;
  foreach (c; mask) {
    result += c == symbol;
  }
  return result;
}

private bool isAfterPoint(string mask, char symbol) pure nothrow @nogc {
  foreach (c; mask) {
    if (c == symbol) {
      return false;
    }
    if (c == '.' || c == 'V') {
      return true;
    }
  }
  return false;
}

/**
 * Format a number.
 *
 * Params:
 *   digits = all digits of the picture, including zeros
 *   target = as long as the mask without V
 */
void editNumber(string mask, const(char)[] digits, bool isNegative, dchar[] target) pure nothrow @nogc {
  char floating = '\0';
  foreach (symbol; "+-$") {
    if (mask.occurrences(symbol) > 1) {
      floating = symbol;
    }
  }
  bool isZero = true;
  foreach (digit; digits) {
    isZero = isZero && digit == '0';
  }
  if (isZero) {
    isNegative = false;
  }

  dchar signOf(char symbol) {
    return symbol == '$' ? '$' : isNegative ? '-' : symbol == '+' ? '+' : ' ';
  }

  const hasFixedDigits = mask.occurrences('9') > 0;
  const fill = mask.occurrences('*') ? '*' : ' ';
  if (isZero && !hasFixedDigits && (floating != '\0' || mask.occurrences('Z') || fill == '*')) {
    size_t i;
    foreach (symbol; mask) {
      if (symbol != 'V') {
        target[i++] = fill == '*' && symbol == '.' ? '.' : fill;
      }
    }
    return;
  }

  size_t next, position;
  bool isSuppressing, hasStarted, hasFloated;

  // The first digit that is shown ends the suppression. The floating symbol goes in front of it.
  void show() {
    if (isSuppressing && floating != '\0') {
      target[position - 1] = signOf(floating);
    }
    isSuppressing = false;
    hasStarted = true;
  }

  foreach (i, symbol; mask) {
    if (symbol == floating && !hasFloated) {
      hasFloated = true;
      isSuppressing = !hasStarted;
      target[position++] = ' ';
      continue;
    }
    if (symbol == 'V') {
      show();
      continue;
    }
    if (symbol == '9' || symbol == 'Z' || symbol == '*' || symbol == floating) {
      const digit = digits[next++];
      if (symbol != '9' && !hasStarted) {
        isSuppressing = true;
      }
      if (symbol == '9' || digit != '0') {
        show();
      }
      target[position++] = isSuppressing ? fill : digit;
      continue;
    }
    switch (symbol) {
      case '.':
        show();
        target[position++] = '.';
        break;
      case '+', '-', '$':
        target[position++] = signOf(symbol);
        break;
      case 'C', 'R', 'D':
        target[position++] = isNegative ? symbol : ' ';
        break;
      case 'B':
        // Either a blank or the end of DB
        target[position++] = i > 0 && mask[i - 1] == 'D' && isNegative ? 'B' : isSuppressing ? fill : ' ';
        break;
      default:
        target[position++] = isSuppressing ? fill : symbol;
    }
  }
}

unittest {
  import std.conv : to;

  string edit(string picture, string digits, bool isNegative = false) {
    const info = parsePicture(picture);
    assert(info.error.length == 0 && info.digits == digits.length, picture ~ info.error ~ info.digits.to!string);
    auto target = new dchar[info.length];
    editNumber(info.mask, digits, isNegative, target);
    return target.to!string;
  }

  void check(string actual, string expected) {
    assert(actual == expected, "'" ~ actual ~ "' instead of '" ~ expected ~ "'");
  }

  check(edit("ZZ9", "005"), "  5");
  check(edit("Z,ZZ9.99", "001234"), "   12.34");
  check(edit("Z,ZZ9.99", "123456"), "1,234.56");
  check(edit("$$,$$9.99", "001250"), "   $12.50");
  check(edit("$$,$$9.99", "123450"), "$1,234.50");
  check(edit("$(6)9", "000005"), "     $5");
  check(edit("***,**9.99", "00012345"), "****123.45");
  check(edit("-(4)9", "0042", true), "  -42");
  check(edit("+++9", "042"), " +42");
  check(edit("---9", "042"), "  42");
  check(edit("ZZ9-", "012", true), " 12-");
  check(edit("-ZZ9", "012", true), "- 12");
  check(edit("9(3)CR", "012", true), "012CR");
  check(edit("9(3)DB", "012", true), "012DB");
  check(edit("9(3)DB", "012"), "012  ");
  check(edit("99/99/9999", "12312026"), "12/31/2026");
  check(edit("9B9", "12"), "1 2");
  check(edit("ZZZ", "000"), "   ");
  check(edit("ZZ.ZZ", "0005"), "  .05");
  check(edit("$$$.$$", "0005"), "  $.05");
  check(edit("-9.99", "000", true), " 0.00");
  check(edit("*,**9", "0000"), "****0");

  assert(parsePicture("S9(5)V99") == Picture(FieldKind.display, 7, 7, 2, true));
  assert(parsePicture("X(10)").length == 10 && parsePicture("AAA").kind == FieldKind.alphabetic);
  assert(parsePicture("XXBXX").kind == FieldKind.alphanumericEdited);
  assert(parsePicture("$ZZ9.99").digits == 5 && parsePicture("ZZ9.99-").decimals == 2);
  foreach (picture; ["", "9(", "9()", "Q", "9V9V9", "9S", "X9V", "Z*9", "9(32)", "+9-", "S", "X(999999999)", "9P"]) {
    assert(parsePicture(picture).error.length, picture);
  }
}
