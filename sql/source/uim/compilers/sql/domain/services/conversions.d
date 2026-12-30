module uim.compilers.sql.domain.services.conversions;

import std.conv : ConvException, to;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.calendar;
import uim.compilers.sql.domain.services.numbers;
import uim.compilers.sql.domain.types;

@safe:

/// Text for output and for casts. NULL has none, it is shown by the callers.
string toText(const Value value) {
  final switch (value.kind) {
    case DataKind.none: return "NULL";
    case DataKind.boolean: return value.integer ? "true" : "false";
    case DataKind.integer: return value.integer.to!string;
    case DataKind.decimal: return formatDecimal(value);
    case DataKind.floating: return formatFloating(value.floating);
    case DataKind.text: return value.text;
    case DataKind.date:
    case DataKind.timestamp: return formatTemporal(value);
  }
}

/// SQL notation of a value
string toLiteral(const Value value) {
  import std.array : replace;

  switch (value.kind) {
    case DataKind.boolean:
      return value.integer ? "TRUE" : "FALSE";
    case DataKind.text:
      return "'" ~ value.text.replace("'", "''") ~ "'";
    case DataKind.date:
      return "DATE '" ~ toText(value) ~ "'";
    case DataKind.timestamp:
      return "TIMESTAMP '" ~ toText(value) ~ "'";
    case DataKind.floating:
      import std.algorithm : canFind;

      const text = toText(value);
      return text.canFind('e') ? text : text ~ "e0";
    case DataKind.decimal:
      return value.scale ? toText(value) : toText(value) ~ ".";
    default:
      return toText(value);
  }
}

/// Can a cast between these kinds succeed?
bool isConvertible(DataKind from, DataKind to) {
  if (from == to || from == DataKind.none || from == DataKind.text || to == DataKind.text) {
    return true;
  }
  return (from.isNumeric && to.isNumeric) || (from.isTemporal && to.isTemporal)
    || (from == DataKind.boolean && to == DataKind.integer) || (from == DataKind.integer && to == DataKind.boolean);
}

/// Change the kind of a value. The kinds have to be convertible.
Value convert(Value value, DataKind kind) {
  if (value.kind == kind || value.isNull) {
    return value;
  }
  if (kind == DataKind.text) {
    return Value.ofText(toText(value));
  }
  if (value.kind == DataKind.text) {
    try {
      return parse(value.text, kind);
    } catch (ConvException) {
      throw new SqlRuntimeException("'" ~ excerpt(value.text) ~ "' is not a valid " ~ kind.nameOf);
    }
  }
  if (kind == DataKind.boolean) {
    return Value.ofBoolean(value.integer != 0);
  }
  if (value.kind == DataKind.boolean) {
    return Value.ofInteger(value.integer);
  }
  return kind.isNumeric ? toNumber(value, kind) : toTemporal(value, kind);
}

/// Change the kind and apply the restrictions of a declared type.
Value convert(Value value, const DataType type) {
  import std.algorithm : count;

  value = convert(value, type.kind);
  switch (value.kind) {
    case DataKind.integer:
      const limit = type.bits == 64 ? long.max : (1L << (type.bits - 1)) - 1;
      if (value.integer > limit || value.integer < -limit - 1) {
        throw new SqlRuntimeException(value.integer.to!string ~ " is out of range for " ~ type.name);
      }
      return value;
    case DataKind.decimal:
      if (type.length == 0) {
        return value;
      }
      const result = rescaled(value, type.scale);
      if (!fitsDigits(result, type.length)) {
        throw new SqlRuntimeException(formatDecimal(value) ~ " is out of range for " ~ type.name);
      }
      return result;
    case DataKind.text:
      // The number of bytes is an upper bound for the number of characters
      if (type.length > 0 && value.text.length > type.length && value.text.count > type.length) {
        throw new SqlRuntimeException("'" ~ excerpt(value.text) ~ "' is too long for " ~ type.name);
      }
      return value;
    default:
      return value;
  }
}

private Value parse(string text, DataKind kind) {
  import std.string : strip;
  import std.uni : toLower;

  text = text.strip;
  switch (kind) {
    case DataKind.boolean:
      switch (text.length > 5 ? null : text.toLower) {
        case "true", "t", "yes", "1": return Value.ofBoolean(true);
        case "false", "f", "no", "0": return Value.ofBoolean(false);
        default: throw new ConvException("Invalid boolean");
      }
    case DataKind.integer:
      return Value.ofInteger(text.to!long);
    case DataKind.decimal:
      return parseDecimal(text);
    case DataKind.floating:
      return Value.ofFloating(finite(text.to!double));
    default:
      return parseTemporal(text, kind);
  }
}

/// Beginning of a text for messages
private string excerpt(string text) {
  import std.utf : toUTFindex;
  import std.algorithm : count;

  enum maxLength = 40;
  return text.length <= maxLength || text.count <= maxLength ? text : text[0 .. text.toUTFindex(maxLength)] ~ "...";
}

/// Order of two values of the same kind, which are not NULL: negative, zero or positive.
int compareValues(const Value a, const Value b) {
  import std.algorithm : cmp;

  if (a.kind == DataKind.text) {
    return cmp(a.text, b.text);
  }
  return compareNumbers(a, b);
}

unittest {
  import std.exception : assertThrown;

  assert(toLiteral(Value.ofText("it's")) == "'it''s'");
  assert(convert(Value.ofText(" 12 "), DataKind.integer).integer == 12);
  assert(convert(Value.ofFloating(2.5), DataKind.decimal) == Value.ofDecimal(25, 1));
  const price = DataType(DataKind.decimal, "DECIMAL(4, 2)", 4, 2);
  assert(toText(convert(Value.ofInteger(5), price)) == "5.00");
  assertThrown!SqlRuntimeException(convert(Value.ofInteger(100), price));
  const name = DataType(DataKind.text, "VARCHAR(2)", 2);
  assert(convert(Value.ofText("äö"), name).text == "äö");
  assertThrown!SqlRuntimeException(convert(Value.ofText("abc"), name));
  assertThrown!SqlRuntimeException(convert(Value.ofText("x"), DataKind.integer));
}
