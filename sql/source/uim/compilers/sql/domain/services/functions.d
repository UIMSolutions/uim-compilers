/// Built-in scalar functions.
module uim.compilers.sql.domain.services.functions;

import std.algorithm : count, max, min;
import std.math : exp, log, log10, pow, sqrt;
import std.utf : toUTFindex;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.calendar;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.expressions : NativeFunction;
import uim.compilers.sql.domain.services.numbers;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.types;

@safe:

/**
 * Signature of a function.
 *
 * Every character of `parameters` is one parameter: `t` text, `i` integer, `n` any number, `f` double,
 * `d` date or timestamp, `s` the same kind for all of these, `a` any value. Parameters after `?` are optional.
 * `*` repeats the last one.
 *
 * `result` is `t`, `i`, `f`, or `=` for the kind of the first argument.
 */
struct FunctionInfo {
  string parameters;
  char result;
  NativeFunction implementation;
  bool acceptsNull;
}

private immutable FunctionInfo[string] functions;

/// Returns null if there is no such function. The name is in upper case.
immutable(FunctionInfo)* findFunction(string name) {
  return name in functions;
}

shared static this() {
  immutable FunctionInfo length = {"t", 'i', (a, s) => Value.ofInteger(a[0].text.count)};
  immutable FunctionInfo substring = {"ti?i", 't', &substringOf};
  immutable FunctionInfo ceiling = {"n", '=', (a, s) => roundedTowards(a[0], true)};
  immutable FunctionInfo power = {"ff", 'f', (a, s) => Value.ofFloating(finite(pow(a[0].floating, a[1].floating)))};

  functions = [
    "LENGTH": length,
    "CHAR_LENGTH": length,
    "UPPER": immutable FunctionInfo("t", 't', &upper),
    "LOWER": immutable FunctionInfo("t", 't', &lower),
    "TRIM": immutable FunctionInfo("t?t", 't', (a, s) => trim(a, s, true, true)),
    "LTRIM": immutable FunctionInfo("t?t", 't', (a, s) => trim(a, s, true, false)),
    "RTRIM": immutable FunctionInfo("t?t", 't', (a, s) => trim(a, s, false, true)),
    "SUBSTR": substring,
    "SUBSTRING": substring,
    "LEFT": immutable FunctionInfo("ti", 't', (a, s) => slice(a[0].text, 0, a[1].integer)),
    "RIGHT": immutable FunctionInfo("ti", 't', &right),
    "REPLACE": immutable FunctionInfo("ttt", 't', &replaceAll),
    "INSTR": immutable FunctionInfo("tt", 'i', &positionOf),
    "REPEAT": immutable FunctionInfo("ti", 't', &repeat),
    "REVERSE": immutable FunctionInfo("t", 't', &reverseText),
    "LPAD": immutable FunctionInfo("ti?t", 't', (a, s) => pad(a, s, true)),
    "RPAD": immutable FunctionInfo("ti?t", 't', (a, s) => pad(a, s, false)),
    "CONCAT": immutable FunctionInfo("a*", 't', &concat, true),
    "ABS": immutable FunctionInfo("n", '=', &absolute),
    "SIGN": immutable FunctionInfo("n", 'i', (a, s) => Value.ofInteger(signOf(a[0]))),
    "ROUND": immutable FunctionInfo("n?i", '=', (a, s) => rounded(a[0], a.length > 1 ? a[1].integer : 0)),
    "CEIL": ceiling,
    "CEILING": ceiling,
    "FLOOR": immutable FunctionInfo("n", '=', (a, s) => roundedTowards(a[0], false)),
    "MOD": immutable FunctionInfo("ss", '=', (a, s) => calculate(Operator.modulo, a[0], a[1])),
    "POWER": power,
    "POW": power,
    "SQRT": immutable FunctionInfo("f", 'f', (a, s) => Value.ofFloating(finite(sqrt(a[0].floating)))),
    "EXP": immutable FunctionInfo("f", 'f', (a, s) => Value.ofFloating(finite(exp(a[0].floating)))),
    "LN": immutable FunctionInfo("f", 'f', (a, s) => Value.ofFloating(finite(log(a[0].floating)))),
    "LOG10": immutable FunctionInfo("f", 'f', (a, s) => Value.ofFloating(finite(log10(a[0].floating)))),
    "NULLIF": immutable FunctionInfo("ss", '=', &nullIf, true),
    "GREATEST": immutable FunctionInfo("s*", '=', (a, s) => extreme(a, 1), true),
    "LEAST": immutable FunctionInfo("s*", '=', (a, s) => extreme(a, -1), true),
    "EXTRACT": immutable FunctionInfo("td", 'i', (a, s) => Value.ofInteger(datePart(a[0].text, a[1]))),
    "YEAR": immutable FunctionInfo("d", 'i', (a, s) => Value.ofInteger(datePart("YEAR", a[0]))),
    "MONTH": immutable FunctionInfo("d", 'i', (a, s) => Value.ofInteger(datePart("MONTH", a[0]))),
    "DAY": immutable FunctionInfo("d", 'i', (a, s) => Value.ofInteger(datePart("DAY", a[0])))
  ];
}

private Value upper(const(Value)[] a, Session session) {
  import std.uni : toUpper;

  session.checkLength(a[0].text.length);
  return Value.ofText(a[0].text.toUpper);
}

private Value lower(const(Value)[] a, Session session) {
  import std.uni : toLower;

  session.checkLength(a[0].text.length);
  return Value.ofText(a[0].text.toLower);
}

/// Remove spaces, or the characters of the second argument.
private Value trim(const(Value)[] a, Session session, bool atStart, bool atEnd) {
  import std.string : stripLeft, stripRight;

  string text = a[0].text;
  const characters = a.length > 1 ? a[1].text : " ";
  session.step(text.length / 64 * (1 + characters.length / 64));
  if (atStart) {
    text = text.stripLeft(characters);
  }
  return Value.ofText(atEnd ? text.stripRight(characters) : text);
}

/// Characters from `start` to `end`, limited to the text
private Value slice(string text, long start, long end) {
  // There are at most as many characters as bytes
  const bytes = cast(long) text.length;
  start = min(max(start, 0), bytes);
  end = min(max(end, start), bytes);
  const length = cast(long) text.count;
  start = min(start, length);
  const first = text.toUTFindex(cast(size_t) start);
  const rest = text[first .. $];
  return Value.ofText(end >= length ? rest : rest[0 .. rest.toUTFindex(cast(size_t)(end - start))]);
}

private Value substringOf(const(Value)[] a, Session session) {
  // Positions before the text count, as in SUBSTRING('abc' FROM 0 FOR 2)
  const start = max(a[1].integer, -int.max) - 1;
  if (a.length < 3) {
    return slice(a[0].text, start, long.max);
  }
  if (a[2].integer < 0) {
    throw new SqlRuntimeException("The length of a substring must not be negative");
  }
  return start > int.max ? Value.ofText("") : slice(a[0].text, start, start + min(a[2].integer, int.max));
}

private Value right(const(Value)[] a, Session session) {
  const length = cast(long) a[0].text.count;
  return slice(a[0].text, length - max(min(a[1].integer, length), 0), length);
}

private Value replaceAll(const(Value)[] a, Session session) {
  import std.array : replace;

  if (a[1].text.length == 0) {
    return a[0];
  }
  session.step(a[0].text.length / 64);
  const found = a[0].text.count(a[1].text);
  session.checkLength(a[0].text.length + found * a[2].text.length);
  return Value.ofText(a[0].text.replace(a[1].text, a[2].text));
}

private Value positionOf(const(Value)[] a, Session session) {
  import std.string : indexOf;

  session.step(a[0].text.length / 64);
  const index = a[0].text.indexOf(a[1].text);
  return Value.ofInteger(index < 0 ? 0 : a[0].text[0 .. index].count + 1);
}

private Value repeat(const(Value)[] a, Session session) {
  import std.array : replicate;

  const times = max(a[1].integer, 0);
  if (times == 0 || a[0].text.length == 0) {
    return Value.ofText("");
  }
  session.checkLength(times > uint.max ? ulong.max : times * a[0].text.length);
  return Value.ofText(a[0].text.replicate(cast(size_t) times));
}

private Value reverseText(const(Value)[] a, Session session) {
  import std.array : array;
  import std.conv : to;
  import std.range : retro;

  session.checkLength(a[0].text.length);
  return Value.ofText(a[0].text.retro.to!string);
}

private Value pad(const(Value)[] a, Session session, bool atStart) {
  import std.array : appender;
  import std.range : cycle, take;

  const text = a[0].text;
  const filler = a.length > 2 ? a[2].text : " ";
  const length = cast(long) text.count, wanted = max(a[1].integer, 0);
  if (wanted <= length) {
    return slice(text, 0, wanted);
  }
  if (filler.length == 0) {
    return a[0];
  }
  session.checkLength(wanted > uint.max ? ulong.max : text.length + (wanted - length) * 4);
  auto result = appender!string;
  if (!atStart) {
    result ~= text;
  }
  foreach (dchar c; filler.cycleText(cast(size_t)(wanted - length))) {
    result ~= c;
  }
  if (atStart) {
    result ~= text;
  }
  return Value.ofText(result.data);
}

private dstring cycleText(string filler, size_t length) {
  import std.conv : to;

  const characters = filler.to!dstring;
  auto result = new dchar[length];
  foreach (i, ref c; result) {
    c = characters[i % characters.length];
  }
  return result.idup;
}

/// NULL counts as an empty text.
private Value concat(const(Value)[] a, Session session) {
  import std.array : appender;

  auto result = appender!string;
  foreach (ref value; a) {
    if (!value.isNull) {
      const text = toText(value);
      session.checkLength(result.data.length + text.length);
      result ~= text;
    }
  }
  return Value.ofText(result.data);
}

private int signOf(const Value value) {
  return value.kind == DataKind.floating ? (value.floating > 0) - (value.floating < 0)
    : (value.integer > 0) - (value.integer < 0);
}

private Value absolute(const(Value)[] a, Session session) {
  return signOf(a[0]) < 0 ? negated(a[0]) : a[0];
}

private Value nullIf(const(Value)[] a, Session session) {
  return !a[0].isNull && !a[1].isNull && compareValues(a[0], a[1]) == 0 ? Value.init : a[0];
}

/// NULL is ignored.
private Value extreme(const(Value)[] a, int sign) {
  Value result;
  foreach (ref value; a) {
    if (!value.isNull && (result.isNull || compareValues(value, result) * sign > 0)) {
      result = value;
    }
  }
  return result;
}
