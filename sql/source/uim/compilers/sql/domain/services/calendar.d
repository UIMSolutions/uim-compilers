/// Dates as days and timestamps as microseconds since 0001-01-01, without time zones.
module uim.compilers.sql.domain.services.calendar;

import std.ascii : isDigit;
import std.conv : ConvException, to;
import std.datetime : Date, DateTime, SysTime, DateTimeException;
import std.format : format;
import std.string : strip;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.types;

@safe:

enum long microsecondsPerDay = 86_400_000_000;
private enum maxDay = 3_652_059; // 9999-12-31

/// Date with a day number, which starts with 1
Value dateOfDay(long day) {
  if (day < 1 || day > maxDay) {
    throw new SqlRuntimeException("The date is out of range");
  }
  return Value.ofKind(DataKind.date, day);
}

/// Current time in UTC
Value timestampOf(SysTime time) {
  const utc = time.toUTC;
  const instant = cast(DateTime) utc;
  return Value.ofKind(DataKind.timestamp, instant.date.dayOfGregorianCal * microsecondsPerDay
      + (instant.hour * 3600L + instant.minute * 60 + instant.second) * 1_000_000 + utc.fracSecs.total!"usecs");
}

/// Convert between dates and timestamps.
Value toTemporal(Value value, DataKind kind) {
  if (value.kind == kind) {
    return value;
  }
  return Value.ofKind(kind, kind == DataKind.date ? value.integer / microsecondsPerDay
      : value.integer * microsecondsPerDay);
}

/// Parse `2026-01-31` or `2026-01-31 12:30[:15[.123456]]`. Throws: ConvException
Value parseTemporal(string text, DataKind kind) {
  text = text.strip;
  if (text.length < 10 || text[4] != '-' || text[7] != '-') {
    throw new ConvException("Invalid date");
  }
  long result;
  try {
    result = Date(digits(text[0 .. 4]), digits(text[5 .. 7]), digits(text[8 .. 10])).dayOfGregorianCal;
  } catch (DateTimeException) {
    throw new ConvException("Invalid date");
  }
  if (result < 1) {
    throw new ConvException("Invalid date");
  }
  const day = Value.ofKind(DataKind.date, result);
  text = text[10 .. $];
  if (text.length == 0) {
    return toTemporal(day, kind);
  }
  if ((text[0] != ' ' && text[0] != 'T') || text.length < 6 || text[3] != ':') {
    throw new ConvException("Invalid time");
  }
  const hour = digits(text[1 .. 3]), minute = digits(text[4 .. 6]);
  long second, fraction;
  text = text[6 .. $];
  if (text.length >= 3 && text[0] == ':') {
    second = digits(text[1 .. 3]);
    text = text[3 .. $];
    if (text.length >= 2 && text.length <= 7 && text[0] == '.') {
      fraction = digits(text[1 .. $]);
      foreach (_; text.length .. 7) {
        fraction *= 10;
      }
      text = null;
    }
  }
  if (text.length || hour > 23 || minute > 59 || second > 59) {
    throw new ConvException("Invalid time");
  }
  return toTemporal(Value.ofKind(DataKind.timestamp, day.integer * microsecondsPerDay
      + ((hour * 60L + minute) * 60 + second) * 1_000_000 + fraction), kind);
}

private int digits(string text) {
  foreach (char c; text) {
    if (!isDigit(c)) {
      throw new ConvException("Expected a digit");
    }
  }
  return text.to!int;
}

string formatTemporal(const Value value) {
  if (value.kind == DataKind.date) {
    return Date(cast(int) value.integer).toISOExtString;
  }
  const date = Date(cast(int)(value.integer / microsecondsPerDay));
  const rest = value.integer % microsecondsPerDay;
  const seconds = rest / 1_000_000;
  const text = format("%s %02d:%02d:%02d", date.toISOExtString, seconds / 3600, seconds / 60 % 60, seconds % 60);
  return rest % 1_000_000 == 0 ? text : text ~ format(".%06d", rest % 1_000_000);
}

/// Parts for EXTRACT
bool isDatePart(string name) {
  import std.algorithm : among;

  return name.among("YEAR", "QUARTER", "MONTH", "WEEK", "DAY", "DOW", "DOY", "HOUR", "MINUTE", "SECOND") > 0;
}

long datePart(string name, Value value) {
  const instant = toTemporal(value, DataKind.timestamp).integer;
  const date = Date(cast(int)(instant / microsecondsPerDay));
  const seconds = instant % microsecondsPerDay / 1_000_000;
  switch (name) {
    case "YEAR": return date.year;
    case "QUARTER": return (date.month + 2) / 3;
    case "MONTH": return date.month;
    case "WEEK": return date.isoWeek;
    case "DAY": return date.day;
    case "DOW": return date.dayOfWeek;
    case "DOY": return date.dayOfYear;
    case "HOUR": return seconds / 3600;
    case "MINUTE": return seconds / 60 % 60;
    default: return seconds % 60;
  }
}

unittest {
  import std.exception : assertThrown;

  static string normalize(string text, DataKind kind = DataKind.timestamp) {
    return formatTemporal(parseTemporal(text, kind));
  }

  assert(normalize("2026-02-28", DataKind.date) == "2026-02-28");
  assert(normalize("2026-02-28T12:30") == "2026-02-28 12:30:00");
  assert(normalize("2026-02-28 12:30:15.5") == "2026-02-28 12:30:15.500000");
  assert(normalize("2026-02-28 12:30:15", DataKind.date) == "2026-02-28");
  assert(normalize("0001-01-01 00:00:01") == "0001-01-01 00:00:01");
  foreach (bad; ["", "2026-02-30", "2026-2-3", "0000-01-01", "2026-01-01 24:00", "2026-01-01 1", "2026-01-01x"]) {
    assertThrown!ConvException(normalize(bad), bad);
  }
  assert(datePart("DOY", parseTemporal("2026-02-01", DataKind.date)) == 32);
  assert(dateOfDay(maxDay).formatTemporal == "9999-12-31");
}
