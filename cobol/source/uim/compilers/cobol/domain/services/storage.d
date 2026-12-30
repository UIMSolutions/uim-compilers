module uim.compilers.cobol.domain.services.storage;

import std.algorithm : copy, min;
import std.conv : to;
import std.int128 : Int128;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services.pictures;
import uim.compilers.cobol.domain.services.texts;
import uim.compilers.cobol.domain.types.decimal;
import uim.compilers.cobol.domain.types.field;

@safe:

// Conversion between values and the characters in the storage.

/// Characters that a number occupies.
int storageLength(FieldKind kind, int digits, SignKind sign) pure nothrow @nogc {
  switch (kind) {
    case FieldKind.binary:
      return digits <= 4 ? 2 : digits <= 9 ? 4 : digits <= 18 ? 8 : 16;
    case FieldKind.packed:
      return digits / 2 + 1;
    default:
      return digits + (sign >= SignKind.trailingSeparate);
  }
}

private bool isSeparate(SignKind sign) pure nothrow @nogc {
  return sign >= SignKind.trailingSeparate;
}

private bool isLeading(SignKind sign) pure nothrow @nogc {
  return sign == SignKind.leading || sign == SignKind.leadingSeparate;
}

/// Read a number. Returns false if the characters are not one.
bool tryDecode(const ref Field field, const(dchar)[] cells, out Decimal number) pure nothrow @nogc {
  switch (field.kind) {
    case FieldKind.display:
      return decodeDisplay(field, cells, number);
    case FieldKind.binary:
      Int128 value = Int128(cells[0] & 0x80 ? -1L : 0L);
      foreach (cell; cells) {
        value = (value << 8) | Int128(cast(long)(cell & 0xFF));
      }
      number = Decimal(value, field.decimals);
      return true;
    case FieldKind.packed:
      Int128 value;
      foreach (i, cell; cells) {
        const high = cell >> 4, low = cell & 0xF;
        if (high > 9 || (i + 1 < cells.length && low > 9)) {
          return false;
        }
        value = value * 10L + long(high);
        if (i + 1 < cells.length) {
          value = value * 10L + long(low);
        } else if (low == 0xD) {
          value = -value;
        } else if (low != 0xC && low != 0xF) {
          return false;
        }
      }
      number = Decimal(value, field.decimals);
      return true;
    default:
      return parseNumber(cells, field.kind == FieldKind.numericEdited, number);
  }
}

private bool decodeDisplay(const ref Field field, const(dchar)[] cells, out Decimal number) pure nothrow @nogc {
  bool isNegative;
  if (field.sign.isSeparate) {
    const sign = field.sign.isLeading ? cells[0] : cells[$ - 1];
    if (sign != '+' && sign != '-') {
      return false;
    }
    isNegative = sign == '-';
    cells = field.sign.isLeading ? cells[1 .. $] : cells[0 .. $ - 1];
  }
  const signPosition = field.sign.isLeading ? 0 : cells.length - 1;
  Int128 value;
  long part; // Most numbers fit into 18 digits
  foreach (i, cell; cells) {
    uint digit = cell - '0';
    if (digit > 9) {
      digit = cell - 'p';
      if (digit > 9 || i != signPosition || (field.sign != SignKind.trailing && field.sign != SignKind.leading)) {
        return false;
      }
      isNegative = true;
    }
    if (i == 18) {
      value = Int128(part);
    }
    if (i < 18) {
      part = part * 10 + digit;
    } else {
      value = value * 10L + long(digit);
    }
  }
  if (cells.length <= 18) {
    value = Int128(part);
  }
  number = Decimal(isNegative ? -value : value, field.decimals);
  return true;
}

/// Read a number. Throws: CobolRuntimeException
Decimal decode(const ref Field field, const(dchar)[] cells) {
  Decimal number;
  if (!tryDecode(field, cells, number)) {
    throw new CobolRuntimeException("'" ~ field.name ~ "' does not contain a number");
  }
  return number;
}

/**
 * Fit a number into digits and decimals. Superfluous digits are cut on both sides.
 *
 * Returns: false if digits in front of the decimal point were lost
 */
bool fitNumber(Decimal number, int digits, int decimals, bool isRounded, out Int128 result) pure nothrow @nogc {
  bool fits = true;
  Int128 value = number.value;
  const drop = number.scale - decimals;
  if (drop > 0) {
    const factor = powerOfTen(drop);
    const rest = magnitude(value % factor);
    const isNegative = value < 0L;
    value = value / factor;
    if (isRounded && rest >= factor - rest) {
      value = isNegative ? value - 1L : value + 1L;
    }
  } else if (drop < 0) {
    const room = 38 + drop;
    if (digitCount(value) > room) {
      fits = false;
      value = value % powerOfTen(room);
    }
    value = value * powerOfTen(-drop);
  }
  const limit = powerOfTen(digits);
  if (magnitude(value) >= limit) {
    fits = false;
    value = value % limit;
  }
  result = value;
  return fits;
}

/// Digits with leading zeros, right-aligned.
private void writeDigits(Char)(Int128 value, Char[] target) pure nothrow @nogc {
  value = magnitude(value);
  size_t i = target.length;
  while (i > 0 && !fitsLong(value)) {
    target[--i] = cast(Char)('0' + cast(int)(value % 10L));
    value = value / 10L;
  }
  for (long part = cast(long) value; i > 0; part /= 10) {
    target[--i] = cast(Char)('0' + part % 10);
  }
}

/// Write a number in the format of the field. Returns false if it was cut.
bool encode(const ref Field field, dchar[] cells, Decimal number, bool isRounded = false) pure nothrow @nogc {
  Int128 value;
  const fits = fitNumber(number, field.digits, field.decimals, isRounded, value);
  if (field.kind != FieldKind.numericEdited && field.sign == SignKind.none) {
    value = magnitude(value);
  }
  encodeValue(field, cells, value);
  return fits;
}

private void encodeValue(const ref Field field, dchar[] cells, Int128 value) pure nothrow @nogc {
  const isNegative = value < 0L;
  switch (field.kind) {
    case FieldKind.binary:
      foreach_reverse (ref cell; cells) {
        cell = cast(dchar)(value.data.lo & 0xFF);
        value = value >> 8;
      }
      break;
    case FieldKind.packed:
      char[maxPictureDigits + 1] buffer;
      const count = cells.length * 2 - 1;
      writeDigits(value, buffer[0 .. count]);
      foreach (i, ref cell; cells) {
        const low = 2 * i + 1 < count ? buffer[2 * i + 1] - '0'
          : field.sign == SignKind.none ? 0xF : isNegative ? 0xD : 0xC;
        cell = cast(dchar)((buffer[2 * i] - '0') << 4 | low);
      }
      break;
    case FieldKind.numericEdited:
      if (field.isBlankWhenZero && value == 0L) {
        cells[] = ' ';
        break;
      }
      char[maxPictureDigits] buffer;
      writeDigits(value, buffer[0 .. field.digits]);
      editNumber(field.mask, buffer[0 .. field.digits], isNegative, cells);
      break;
    default:
      if (field.isBlankWhenZero && value == 0L) {
        cells[] = ' ';
        break;
      }
      auto digits = cells;
      if (field.sign.isSeparate) {
        const sign = isNegative ? '-' : '+';
        if (field.sign.isLeading) {
          cells[0] = sign;
          digits = cells[1 .. $];
        } else {
          cells[$ - 1] = sign;
          digits = cells[0 .. $ - 1];
        }
      }
      writeDigits(value, digits);
      if (isNegative && !field.sign.isSeparate) {
        auto last = field.sign.isLeading ? 0 : digits.length - 1;
        digits[last] = cast(dchar)(digits[last] - '0' + 'p');
      }
  }
}

/// Digits of the number without sign and decimal point, as used when it is moved to a text.
dchar[] digitsText(const ref Field field, const(dchar)[] cells) {
  auto result = new dchar[field.digits];
  writeDigits(decode(field, cells).value, result);
  return result;
}

/// Text that DISPLAY shows.
const(dchar)[] displayText(const ref Field field, const(dchar)[] cells) {
  Decimal number;
  if (!field.kind.isNumeric || !tryDecode(field, cells, number)) {
    return cells;
  }
  // A number that was read from the storage can have more digits than the picture
  const count = field.kind == FieldKind.binary && digitCount(number.value) > field.digits
    ? digitCount(number.value) : field.digits;
  const hasSign = field.sign != SignKind.none;
  auto result = new dchar[hasSign + count + (field.decimals > 0)];
  auto digits = result[hasSign .. hasSign + count];
  writeDigits(number.value, digits);
  if (field.decimals > 0) {
    foreach_reverse (i; hasSign + count - field.decimals .. result.length - 1) {
      result[i + 1] = result[i];
    }
    result[$ - 1 - field.decimals] = '.';
  }
  if (hasSign) {
    result[0] = number.isNegative ? '-' : '+';
  }
  return result;
}

/// Copy a text without conversion, cut or padded with blanks on the right.
void storeRaw(dchar[] cells, const(dchar)[] text) pure nothrow @nogc {
  const length = min(cells.length, text.length);
  // The areas may overlap
  if (length) {
    if (&cells[0] <= &text[0]) {
      foreach (i; 0 .. length) {
        cells[i] = text[i];
      }
    } else {
      foreach_reverse (i; 0 .. length) {
        cells[i] = text[i];
      }
    }
  }
  cells[length .. $] = ' ';
}

/// Store a text in the format of the field. Throws: CobolRuntimeException
void storeText(const ref Field field, dchar[] cells, const(dchar)[] text) {
  switch (field.kind) {
    case FieldKind.display, FieldKind.binary, FieldKind.packed, FieldKind.numericEdited:
      Decimal number;
      if (!parseNumber(text, true, number)) {
        throw new CobolRuntimeException("The text '" ~ text[0 .. min($, 40)].to!string ~ "' is not a number for '"
            ~ field.name ~ "'");
      }
      encode(field, cells, number);
      break;
    case FieldKind.alphanumericEdited:
      size_t next;
      text = text.dup;
      foreach (i, symbol; field.mask) {
        cells[i] = symbol == 'B' ? ' ' : symbol == '0' || symbol == '/' ? symbol
          : next < text.length ? text[next++] : ' ';
      }
      break;
    default:
      if (field.isJustified) {
        if (text.length >= cells.length) {
          storeRaw(cells, text[$ - cells.length .. $]);
        } else {
          const blanks = cells.length - text.length;
          storeRaw(cells[blanks .. $], text);
          cells[0 .. blanks] = ' ';
        }
      } else {
        storeRaw(cells, text);
      }
  }
}

/// Repeat a text up to the end.
void storeRepeated(dchar[] cells, const(dchar)[] text) pure nothrow @nogc {
  if (text.length == 1) {
    cells[] = text[0];
    return;
  }
  size_t j;
  foreach (ref cell; cells) {
    cell = text[j];
    j = j + 1 == text.length ? 0 : j + 1;
  }
}

/**
 * Set a field and everything below it to its first content.
 *
 * Params:
 *   cells = one element of the field
 *   usesValues = use the VALUE clauses and include FILLER, otherwise work like INITIALIZE
 */
void reset(const Field[] fields, int index, dchar[] cells, bool usesValues) {
  const field = &fields[index];
  if (usesValues) {
    final switch (field.valueKind) {
      case ValueKind.none:
        break;
      case ValueKind.number:
        encode(*field, cells, field.number);
        return;
      case ValueKind.text:
        storeRaw(cells, field.text);
        return;
      case ValueKind.fill:
        storeRepeated(cells, field.text);
        return;
    }
  }
  if (field.kind == FieldKind.group) {
    foreach (childIndex; field.children) {
      const child = &fields[childIndex];
      if (child.isRedefinition || (!usesValues && (child.isIndex
          || (child.name.length == 0 && child.kind != FieldKind.group)))) {
        continue;
      }
      const start = child.offset - field.offset;
      auto all = cells[start .. start + cast(size_t) child.totalLength];
      reset(fields, childIndex, all[0 .. child.length], usesValues);
      if (child.occurs > 1) {
        if (usesValues) {
          // All elements are the same, so the first one can be copied
          for (size_t next = child.length; next < all.length; next += child.length) {
            all[next .. next + child.length] = all[0 .. child.length];
          }
        } else {
          foreach (n; 1 .. child.occurs) {
            reset(fields, childIndex, all[n * child.length .. (n + 1) * child.length], false);
          }
        }
      }
    }
  } else if (field.kind.isNumeric || (field.kind == FieldKind.numericEdited && !usesValues)) {
    encode(*field, cells, Decimal(0));
  } else {
    storeText(*field, cells, null);
  }
}

unittest {
  Field field(FieldKind kind, int digits, int decimals, SignKind sign) {
    Field result;
    result.name = "X";
    result.kind = kind;
    result.digits = digits;
    result.decimals = decimals;
    result.sign = sign;
    result.length = storageLength(kind, digits, sign);
    return result;
  }

  foreach (kind; [FieldKind.display, FieldKind.binary, FieldKind.packed]) {
    foreach (sign; [SignKind.trailing, SignKind.leading, SignKind.trailingSeparate, SignKind.leadingSeparate]) {
      foreach (digits; [1, 4, 5, 9, 10, 18, 19, 30, 31]) {
        foreach (value; [0L, 1L, -1L, 5L, -9L]) {
          const item = field(kind, digits, digits / 3, sign);
          auto cells = new dchar[item.length];
          const largest = powerOfTen(digits) - 1L;
          foreach (number; [Decimal(value, item.decimals), Decimal(value < 0 ? -largest : largest, item.decimals)]) {
            assert(encode(item, cells, number));
            assert(decode(item, cells) == number);
          }
        }
      }
    }
  }

  const signed = field(FieldKind.display, 5, 2, SignKind.trailing);
  auto cells = new dchar[5];
  assert(encode(signed, cells, Decimal(-12345, 3)) && cells == "0123t"d && displayText(signed, cells) == "-012.34"d);
  assert(encode(signed, cells, Decimal(-12345, 3), true) && displayText(signed, cells) == "-012.35"d);
  assert(!encode(signed, cells, Decimal(123_456)) && displayText(signed, cells) == "+456.00"d);
  assert(digitsText(signed, cells) == "45600"d);

  auto overlapping = "abcdef"d.dup;
  storeRaw(overlapping[1 .. 5], overlapping[0 .. 4]);
  assert(overlapping == "aabcdf"d);
}
