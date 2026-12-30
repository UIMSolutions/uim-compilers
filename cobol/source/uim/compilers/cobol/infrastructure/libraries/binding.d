module uim.compilers.cobol.infrastructure.libraries.binding;

import std.conv : ConvException, to;
import std.int128 : Int128;
import std.meta : staticMap;
import std.traits;
import std.typecons : Tuple;
import std.utf : byDchar;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.types.decimal;
import uim.compilers.cobol.domain.types.external;

@safe:

private enum isNumber(T) = is(T == Decimal) || isIntegral!T || isFloatingPoint!T || is(T == bool);
private enum isText(T) = is(T == string) || is(T == const(char)[]) || is(T == dstring) || is(T == const(dchar)[]);

/**
 * Make a D function available for COBOL programs.
 *
 * Parameters and result can be integers, floating-point numbers, `bool`, `Decimal`
 * for exact numbers, and `string`, `const(char)[]`, `dstring` or `const(dchar)[]`.
 * Changes of `ref` and `out` parameters are copied back. The function has to be
 * `@safe` or `@trusted`. Use a lambda to select an overload or a template:
 *
 * ---
 * externalFunction!((double x, double y) => hypot(x, y))("HYPOT")
 * ---
 */
ExternalFunction externalFunction(alias func)(string name) {
  static assert(isCallable!func, "Only functions can be used. Select overloads and templates with a lambda");
  static assert(isSafe!func, "The function has to be @safe or @trusted, because COBOL programs are not trusted");
  static assert(variadicFunctionStyle!func == Variadic.no, "Functions with a variable number of arguments need a lambda");

  alias Types = staticMap!(Unqual, Parameters!func);
  alias Result = Unqual!(ReturnType!func);
  alias storage = ParameterStorageClassTuple!func;
  alias names = ParameterIdentifierTuple!func;

  ExternalFunction result;
  result.name = name;
  static foreach (i, T; Types) {
    static assert(isNumber!T || isText!T, "The parameter type " ~ T.stringof ~ " is not supported");
    static assert(!(storage[i] & ParameterStorageClass.lazy_), "Lazy parameters are not supported");
    result.parameters ~= ExternalParameter(names[i], isText!T, isWritten!(storage[i]));
  }
  static if (!is(Result == void)) {
    static assert(isNumber!Result || isText!Result, "The result type " ~ Result.stringof ~ " is not supported");
    result.hasResult = true;
    result.givesText = isText!Result;
  }

  result.call = (ExternalValue[] arguments) @safe {
    Tuple!Types values;
    static foreach (i, T; Types) {
      static if (!(storage[i] & ParameterStorageClass.out_)) {
        values[i] = fromCobol!T(arguments[i], i + 1);
      }
    }
    static if (is(Result == void)) {
      func(values.expand);
      ExternalValue returned;
    } else {
      auto returned = toCobol(func(values.expand));
    }
    static foreach (i, T; Types) {
      static if (isWritten!(storage[i])) {
        arguments[i] = toCobol(values[i]);
      }
    }
    return returned;
  };
  return result;
}

private enum isWritten(uint storage) = (storage & (ParameterStorageClass.ref_ | ParameterStorageClass.out_)) != 0;

private T fromCobol(T)(ExternalValue value, size_t position) {
  static if (is(T == Decimal)) {
    return value.number;
  } else static if (is(T == bool)) {
    return !value.number.isZero;
  } else static if (isFloatingPoint!T) {
    return value.number.toDouble;
  } else static if (isIntegral!T) {
    long number;
    if (value.number.isInteger && value.number.toLong(number)) {
      try {
        return number.to!T;
      } catch (ConvException) {
      }
    }
    throw new CobolRuntimeException("The argument " ~ position.to!string ~ " with the value " ~ value.number.toString
        ~ " does not fit into the D type " ~ T.stringof);
  } else static if (is(T == const(dchar)[]) || is(T == dstring)) {
    return value.text.idup;
  } else {
    return value.text.to!string;
  }
}

private ExternalValue toCobol(T)(T value) {
  ExternalValue result;
  static if (is(T == Decimal)) {
    result.number = value;
  } else static if (is(T == bool)) {
    result.number = Decimal(value ? 1 : 0);
  } else static if (isFloatingPoint!T) {
    if (!Decimal.fromDouble(value, result.number)) {
      throw new CobolRuntimeException("The result is not a finite number of a usual size");
    }
  } else static if (isIntegral!T) {
    result.number = Decimal(Int128(cast(Select!(isUnsigned!T, ulong, long)) value));
  } else {
    // Damaged UTF-8 is replaced
    dchar[] text;
    text.reserve(value.length);
    foreach (c; value.byDchar) {
      text ~= c;
    }
    result.text = text;
  }
  return result;
}

unittest {
  import std.exception : assertThrown;

  static ExternalValue number(long value, int scale = 0) {
    return ExternalValue(Decimal(value, scale));
  }

  const sum = externalFunction!((int a, double b) => a + b)("SUM-UP");
  assert(sum.toString == "SUM-UP(number, number): number" && sum.isExpression);
  assert(sum.call([number(2), number(15, 1)]).number.toString == "3.5");
  assertThrown!CobolRuntimeException(sum.call([number(25, 1), number(1)]));
  assertThrown!CobolRuntimeException(sum.call([number(3_000_000_000), number(1)]));

  static void change(ref string text, out ulong count, in bool flag) @safe {
    count = flag ? ulong.max : text.length;
    text ~= "ß";
  }

  const changes = externalFunction!change("CHANGE");
  assert(changes.toString == "CHANGE(ref text: text, ref count: number, flag: number)" && !changes.isExpression);
  auto arguments = [ExternalValue(Decimal.init, "aä"d), number(7), number(1)];
  changes.call(arguments);
  assert(arguments[0].text == "aäß"d && arguments[1].number.toString == "18446744073709551615");

  const broken = externalFunction!(() => double.nan)("BROKEN");
  assertThrown!CobolRuntimeException(broken.call(null));
  const damaged = externalFunction!(() => "a\xFFb")("DAMAGED");
  assert(damaged.call(null).text[0 .. 2] == "a\uFFFD"d);
  const exact = externalFunction!((Decimal x) => x.negated)("EXACT");
  assert(exact.call([number(1, 30)]).number == Decimal(-1, 30));

  static void unsafe() @system {
  }

  static assert(!__traits(compiles, externalFunction!unsafe("X")));
  static assert(!__traits(compiles, externalFunction!((int[] x) => 1)("X")));
}
