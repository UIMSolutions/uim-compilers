module uim.compilers.cobol.domain.services.functions;

import std.algorithm : reverse, sort, sum;
import std.datetime.date : Date, DateTimeException;
import std.math;
import std.uni : toLower, toUpper;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services.texts;
import uim.compilers.cobol.domain.types.decimal;

@safe:

enum FunctionId {
  abs, acos, asin, atan, char_, concatenate, cos, currentDate, dateOfInteger, exp, factorial, fractionPart, integer,
  integerOfDate, integerPart, length, log, log10, lowerCase, max, mean, median, min, mod, numval, numvalC, ord, pi,
  random, rem, reverse, sign, sin, sqrt, sum, tan, trim, upperCase
}

/// Signature of an intrinsic function. All arguments have the same type.
struct FunctionInfo {
  string name;
  FunctionId id;
  int minimum;
  int maximum;
  bool takesText;
  bool givesText;
}

private enum many = int.max;

immutable FunctionInfo[] functions = [
  FunctionInfo("ABS", FunctionId.abs, 1, 1),
  FunctionInfo("ACOS", FunctionId.acos, 1, 1),
  FunctionInfo("ASIN", FunctionId.asin, 1, 1),
  FunctionInfo("ATAN", FunctionId.atan, 1, 1),
  FunctionInfo("CHAR", FunctionId.char_, 1, 1, false, true),
  FunctionInfo("CONCATENATE", FunctionId.concatenate, 1, many, true, true),
  FunctionInfo("COS", FunctionId.cos, 1, 1),
  FunctionInfo("CURRENT-DATE", FunctionId.currentDate, 0, 0, false, true),
  FunctionInfo("DATE-OF-INTEGER", FunctionId.dateOfInteger, 1, 1),
  FunctionInfo("EXP", FunctionId.exp, 1, 1),
  FunctionInfo("FACTORIAL", FunctionId.factorial, 1, 1),
  FunctionInfo("FRACTION-PART", FunctionId.fractionPart, 1, 1),
  FunctionInfo("INTEGER", FunctionId.integer, 1, 1),
  FunctionInfo("INTEGER-OF-DATE", FunctionId.integerOfDate, 1, 1),
  FunctionInfo("INTEGER-PART", FunctionId.integerPart, 1, 1),
  FunctionInfo("LENGTH", FunctionId.length, 1, 1, true, false),
  FunctionInfo("LOG", FunctionId.log, 1, 1),
  FunctionInfo("LOG10", FunctionId.log10, 1, 1),
  FunctionInfo("LOWER-CASE", FunctionId.lowerCase, 1, 1, true, true),
  FunctionInfo("MAX", FunctionId.max, 1, many),
  FunctionInfo("MEAN", FunctionId.mean, 1, many),
  FunctionInfo("MEDIAN", FunctionId.median, 1, many),
  FunctionInfo("MIN", FunctionId.min, 1, many),
  FunctionInfo("MOD", FunctionId.mod, 2, 2),
  FunctionInfo("NUMVAL", FunctionId.numval, 1, 1, true, false),
  FunctionInfo("NUMVAL-C", FunctionId.numvalC, 1, 1, true, false),
  FunctionInfo("ORD", FunctionId.ord, 1, 1, true, false),
  FunctionInfo("PI", FunctionId.pi, 0, 0),
  FunctionInfo("RANDOM", FunctionId.random, 0, 1),
  FunctionInfo("REM", FunctionId.rem, 2, 2),
  FunctionInfo("REVERSE", FunctionId.reverse, 1, 1, true, true),
  FunctionInfo("SIGN", FunctionId.sign, 1, 1),
  FunctionInfo("SIN", FunctionId.sin, 1, 1),
  FunctionInfo("SQRT", FunctionId.sqrt, 1, 1),
  FunctionInfo("SUM", FunctionId.sum, 1, many),
  FunctionInfo("TAN", FunctionId.tan, 1, 1),
  FunctionInfo("TRIM", FunctionId.trim, 1, 1, true, true),
  FunctionInfo("UPPER-CASE", FunctionId.upperCase, 1, 1, true, true)
];

/// Index of a function, -1 if it does not exist.
int findFunction(string name) pure nothrow @nogc {
  foreach (i, ref info; functions) {
    if (info.name == name) {
      return cast(int) i;
    }
  }
  return -1;
}

immutable(FunctionInfo) findFunctionInfo(string name) pure nothrow @nogc {
  return functions[findFunction(name)];
}

private CobolRuntimeException failure(FunctionId id, string message) {
  foreach (ref info; functions) {
    if (info.id == id) {
      return new CobolRuntimeException("The function " ~ info.name ~ " " ~ message);
    }
  }
  assert(false);
}

private Decimal require(FunctionId id, bool isValid, Decimal result) {
  if (!isValid) {
    throw failure(id, "has no result for these arguments");
  }
  return result;
}

private Decimal fromReal(FunctionId id, double value) {
  Decimal result;
  const isValid = Decimal.fromDouble(value, result);
  return require(id, isValid, result);
}

/// Largest integer that is not greater.
private Decimal floorOf(Decimal number) pure nothrow @nogc {
  const whole = number.truncated(0);
  return number.isNegative && !number.isInteger ? Decimal(whole.value - 1L) : whole;
}

/// Functions with numeric arguments and a numeric result, except for RANDOM. Throws: CobolRuntimeException
Decimal evaluateNumbers(FunctionId id, const(Decimal)[] arguments) {
  Decimal result;
  switch (id) {
    case FunctionId.abs:
      return arguments[0].isNegative ? arguments[0].negated : arguments[0];
    case FunctionId.sign:
      return Decimal(arguments[0].isNegative ? -1 : arguments[0].isZero ? 0 : 1);
    case FunctionId.integer:
      return floorOf(arguments[0]);
    case FunctionId.integerPart:
      return arguments[0].truncated(0);
    case FunctionId.fractionPart:
      add(arguments[0], arguments[0].truncated(0).negated, result);
      return result;
    case FunctionId.mod, FunctionId.rem:
      if (arguments[1].isZero) {
        throw failure(id, "divides by zero");
      }
      Decimal quotient;
      bool isValid = divide(arguments[0], arguments[1], quotient);
      quotient = id == FunctionId.mod ? floorOf(quotient) : quotient.truncated(0);
      isValid = isValid && multiply(quotient, arguments[1], quotient) && add(arguments[0], quotient.negated, result);
      return require(id, isValid, result);
    case FunctionId.factorial:
      long count;
      if (!arguments[0].isInteger || !arguments[0].toLong(count) || count < 0 || count > 33) {
        throw failure(id, "needs an integer from 0 to 33");
      }
      result = Decimal(1);
      foreach (i; 2 .. count + 1) {
        result.value = result.value * i;
      }
      return result;
    case FunctionId.max, FunctionId.min:
      result = arguments[0];
      foreach (argument; arguments[1 .. $]) {
        const order = compareNumbers(argument, result);
        if (id == FunctionId.max ? order > 0 : order < 0) {
          result = argument;
        }
      }
      return result;
    case FunctionId.sum, FunctionId.mean:
      foreach (argument; arguments) {
        const isValid = add(result, argument, result);
        require(id, isValid, result);
      }
      if (id == FunctionId.mean) {
        const isValid = divide(result, Decimal(arguments.length), result);
        return require(id, isValid, result);
      }
      return result;
    case FunctionId.median:
      auto sorted = arguments.dup;
      sorted.sort!((x, y) => compareNumbers(x, y) < 0);
      const middle = sorted.length / 2;
      if (sorted.length % 2) {
        return sorted[middle];
      }
      const isValid = add(sorted[middle - 1], sorted[middle], result) && divide(result, Decimal(2), result);
      return require(id, isValid, result);
    case FunctionId.integerOfDate:
      long date;
      arguments[0].toLong(date);
      try {
        const days = (Date(cast(int)(date / 10_000 % 10_000), cast(int)(date / 100 % 100), cast(int)(date % 100))
            - Date(1600, 12, 31)).total!"days";
        if (days > 0 && date < 100_000_000) {
          return Decimal(days);
        }
      } catch (DateTimeException) {
      }
      throw failure(id, "needs a date from 16010101 as YYYYMMDD");
    case FunctionId.dateOfInteger:
      long days;
      if (!arguments[0].toLong(days) || days < 1 || days > 3_067_671) {
        throw failure(id, "needs a number of days from 1 to 3067671");
      }
      import core.time : dur;

      const date = Date(1600, 12, 31) + dur!"days"(days);
      return Decimal(date.year * 10_000 + date.month * 100 + date.day);
    case FunctionId.pi:
      return Decimal(3_141_592_653_589_793_238, 18);
    default:
      return fromReal(id, evaluateReal(id, arguments[0].toDouble));
  }
}

private double evaluateReal(FunctionId id, double x) pure nothrow @nogc {
  switch (id) {
    case FunctionId.acos: return acos(x);
    case FunctionId.asin: return asin(x);
    case FunctionId.atan: return atan(x);
    case FunctionId.cos: return cos(x);
    case FunctionId.exp: return exp(x);
    case FunctionId.log: return x > 0 ? log(x) : double.nan;
    case FunctionId.log10: return x > 0 ? log10(x) : double.nan;
    case FunctionId.sin: return sin(x);
    case FunctionId.sqrt: return sqrt(x);
    case FunctionId.tan: return tan(x);
    default: assert(false);
  }
}

/// Functions with a text as argument and a numeric result. Throws: CobolRuntimeException
Decimal evaluateText(FunctionId id, const(dchar)[] text) {
  switch (id) {
    case FunctionId.length:
      return Decimal(text.length);
    case FunctionId.ord:
      if (text.length == 0) {
        throw failure(id, "needs a character");
      }
      return Decimal(text[0] + 1L);
    case FunctionId.numval, FunctionId.numvalC:
      Decimal result;
      const isValid = parseNumber(text, id == FunctionId.numvalC, result);
      return require(id, isValid, result);
    default:
      assert(false);
  }
}

/// Functions with texts as arguments and result.
const(dchar)[] transformTexts(FunctionId id, const(dchar[])[] texts, int option) pure {
  switch (id) {
    case FunctionId.concatenate:
      dchar[] result;
      foreach (text; texts) {
        result ~= text;
      }
      return result;
    case FunctionId.lowerCase, FunctionId.upperCase:
      auto result = texts[0].dup;
      foreach (ref c; result) {
        c = id == FunctionId.lowerCase ? toLower(c) : toUpper(c);
      }
      return result;
    case FunctionId.reverse:
      auto result = texts[0].dup;
      result.reverse;
      return result;
    case FunctionId.trim:
      const(dchar)[] result = texts[0];
      if (option != 2) {
        result = result.withoutLeadingBlanks;
      }
      return option == 1 ? result : result.withoutTrailingBlanks;
    default:
      assert(false);
  }
}

/// CHAR: the character with this one-based position in the character set. Throws: CobolRuntimeException
dchar characterAt(Decimal position) {
  import std.utf : isValidDchar;

  long code;
  if (!position.toLong(code) || code < 1 || code > dchar.max + 1L || !isValidDchar(cast(dchar)(code - 1))) {
    throw failure(FunctionId.char_, "needs the position of a character");
  }
  return cast(dchar)(code - 1);
}

unittest {
  string number(FunctionId id, Decimal[] arguments...) {
    return evaluateNumbers(id, arguments).toString;
  }

  foreach (i, info; functions) {
    assert(info.id == i, info.name);
  }
  assert(number(FunctionId.mod, Decimal(-7), Decimal(3)) == "2" && number(FunctionId.rem, Decimal(-7), Decimal(3)) == "-1");
  assert(number(FunctionId.integer, Decimal(-15, 1)) == "-2" && number(FunctionId.integerPart, Decimal(-15, 1)) == "-1");
  assert(number(FunctionId.max, Decimal(1), Decimal(25, 1), Decimal(2)) == "2.5");
  assert(number(FunctionId.mean, Decimal(1), Decimal(2)) == "1.5");
  assert(number(FunctionId.median, Decimal(9), Decimal(1), Decimal(5)) == "5");
  assert(number(FunctionId.factorial, Decimal(33)) == "8683317618811886495518194401280000000");
  assert(number(FunctionId.sqrt, Decimal(2)) == "1.4142135623731" && number(FunctionId.sqrt, Decimal(144)) == "12");
  assert(number(FunctionId.integerOfDate, Decimal(16_010_101)) == "1");
  assert(number(FunctionId.dateOfInteger, Decimal(1)) == "16010101");
  assert(number(FunctionId.dateOfInteger, Decimal(3_067_671)) == "99991231");
}
