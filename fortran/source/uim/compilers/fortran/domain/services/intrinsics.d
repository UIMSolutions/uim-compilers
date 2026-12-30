module uim.compilers.fortran.domain.services.intrinsics;

import std.math;
import std.utf : decode, encode, isValidDchar;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services.arithmetic;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types.value;

@safe:

/// Intrinsic functions, in the order of `intrinsics`.
enum Intrinsic {
  // Elemental functions, evaluated by `evaluate`
  abs, acos, adjustl, adjustr, aint, anint, asin, atan, atan2, btest, ceiling, char_, cos, cosh, dim, exp, floor,
  iand, ichar, ieor, index, int_, ior, ishft, len, len_trim, log, log10, max, merge, min, mod, modulo, nint, not,
  real_, repeat, sign, sin, sinh, sqrt, tan, tanh, trim,
  // Properties of types, replaced by constants
  epsilon, huge, tiny, kind, selected_int_kind, selected_real_kind,
  // Functions on whole arrays, translated by the code generator
  all, allocated, any, count, dot_product, lbound, maxval, minval, product, size, sum, ubound
}

/// What the result type of a function depends on.
enum ResultRule {
  fixed,
  sameAsArguments
}

/// Signature of an intrinsic function.
struct IntrinsicInfo {
  string name;
  /// One letter per argument: R real, I integer, N number, S string, L logical, X any. The last one is
  /// repeated if `maxArguments` is larger. All N and X arguments have the same type.
  string parameters;
  size_t minArguments;
  size_t maxArguments;
  ResultRule rule;
  DataType type;
}

private IntrinsicInfo same(string name, string parameters) {
  return IntrinsicInfo(name, parameters, parameters.length, parameters.length, ResultRule.sameAsArguments);
}

private IntrinsicInfo fixed(string name, string parameters, DataType type) {
  return IntrinsicInfo(name, parameters, parameters.length, parameters.length, ResultRule.fixed, type);
}

private IntrinsicInfo optional(IntrinsicInfo info, size_t minArguments) {
  info.minArguments = minArguments;
  return info;
}

immutable IntrinsicInfo[] intrinsics = [
  Intrinsic.abs: same("abs", "N"),
  Intrinsic.acos: fixed("acos", "R", DataType.real_),
  Intrinsic.adjustl: fixed("adjustl", "S", DataType.text),
  Intrinsic.adjustr: fixed("adjustr", "S", DataType.text),
  Intrinsic.aint: fixed("aint", "R", DataType.real_),
  Intrinsic.anint: fixed("anint", "R", DataType.real_),
  Intrinsic.asin: fixed("asin", "R", DataType.real_),
  Intrinsic.atan: fixed("atan", "R", DataType.real_),
  Intrinsic.atan2: fixed("atan2", "RR", DataType.real_),
  Intrinsic.btest: fixed("btest", "II", DataType.logical),
  Intrinsic.ceiling: fixed("ceiling", "R", DataType.integer),
  Intrinsic.char_: fixed("char", "I", DataType.text),
  Intrinsic.cos: fixed("cos", "R", DataType.real_),
  Intrinsic.cosh: fixed("cosh", "R", DataType.real_),
  Intrinsic.dim: same("dim", "NN"),
  Intrinsic.exp: fixed("exp", "R", DataType.real_),
  Intrinsic.floor: fixed("floor", "R", DataType.integer),
  Intrinsic.iand: fixed("iand", "II", DataType.integer),
  Intrinsic.ichar: fixed("ichar", "S", DataType.integer),
  Intrinsic.ieor: fixed("ieor", "II", DataType.integer),
  Intrinsic.index: optional(fixed("index", "SSL", DataType.integer), 2),
  Intrinsic.int_: fixed("int", "N", DataType.integer),
  Intrinsic.ior: fixed("ior", "II", DataType.integer),
  Intrinsic.ishft: fixed("ishft", "II", DataType.integer),
  Intrinsic.len: fixed("len", "S", DataType.integer),
  Intrinsic.len_trim: fixed("len_trim", "S", DataType.integer),
  Intrinsic.log: fixed("log", "R", DataType.real_),
  Intrinsic.log10: fixed("log10", "R", DataType.real_),
  Intrinsic.max: IntrinsicInfo("max", "NN", 2, 64, ResultRule.sameAsArguments),
  Intrinsic.merge: same("merge", "XXL"),
  Intrinsic.min: IntrinsicInfo("min", "NN", 2, 64, ResultRule.sameAsArguments),
  Intrinsic.mod: same("mod", "NN"),
  Intrinsic.modulo: same("modulo", "NN"),
  Intrinsic.nint: fixed("nint", "R", DataType.integer),
  Intrinsic.not: fixed("not", "I", DataType.integer),
  Intrinsic.real_: fixed("real", "N", DataType.real_),
  Intrinsic.repeat: fixed("repeat", "SI", DataType.text),
  Intrinsic.sign: same("sign", "NN"),
  Intrinsic.sin: fixed("sin", "R", DataType.real_),
  Intrinsic.sinh: fixed("sinh", "R", DataType.real_),
  Intrinsic.sqrt: fixed("sqrt", "R", DataType.real_),
  Intrinsic.tan: fixed("tan", "R", DataType.real_),
  Intrinsic.tanh: fixed("tanh", "R", DataType.real_),
  Intrinsic.trim: fixed("trim", "S", DataType.text),

  Intrinsic.epsilon: fixed("epsilon", "R", DataType.real_),
  Intrinsic.huge: same("huge", "N"),
  Intrinsic.tiny: fixed("tiny", "R", DataType.real_),
  Intrinsic.kind: fixed("kind", "X", DataType.integer),
  Intrinsic.selected_int_kind: fixed("selected_int_kind", "I", DataType.integer),
  Intrinsic.selected_real_kind: optional(fixed("selected_real_kind", "II", DataType.integer), 1),

  Intrinsic.all: fixed("all", "L", DataType.logical),
  Intrinsic.allocated: fixed("allocated", "X", DataType.logical),
  Intrinsic.any: fixed("any", "L", DataType.logical),
  Intrinsic.count: fixed("count", "L", DataType.integer),
  Intrinsic.dot_product: same("dot_product", "NN"),
  Intrinsic.lbound: fixed("lbound", "XI", DataType.integer),
  Intrinsic.maxval: same("maxval", "N"),
  Intrinsic.minval: same("minval", "N"),
  Intrinsic.product: same("product", "N"),
  Intrinsic.size: optional(fixed("size", "XI", DataType.integer), 1),
  Intrinsic.sum: same("sum", "N"),
  Intrinsic.ubound: fixed("ubound", "XI", DataType.integer)
];

/// Index of an intrinsic function, -1 for other names.
int findIntrinsic(string name) pure nothrow @nogc {
  // Names for specific types from older standards
  switch (name) {
    case "dabs", "iabs": return Intrinsic.abs;
    case "dsqrt": return Intrinsic.sqrt;
    case "dexp": return Intrinsic.exp;
    case "dlog", "alog": return Intrinsic.log;
    case "dsin": return Intrinsic.sin;
    case "dcos": return Intrinsic.cos;
    case "dble", "float": return Intrinsic.real_;
    case "ifix", "idint": return Intrinsic.int_;
    case "max0", "amax1", "dmax1": return Intrinsic.max;
    case "min0", "amin1", "dmin1": return Intrinsic.min;
    case "amod", "dmod": return Intrinsic.mod;
    case "achar": return Intrinsic.char_;
    case "iachar": return Intrinsic.ichar;
    default: break;
  }
  foreach (i, ref info; intrinsics) {
    if (info.name == name) {
      return cast(int) i;
    }
  }
  return -1;
}

private noreturn reject(string message) pure {
  throw new FortranRuntimeException(message);
}

/**
 * Evaluate an elemental function.
 *
 * Params:
 *   type = type of the first argument
 */
Value evaluate(Intrinsic intrinsic, DataType type, scope const(Value)[] arguments) {
  const isReal = type == DataType.real_;
  const x = arguments[0].real_;
  const i = arguments[0].integer;
  const text = arguments[0].text;

  switch (intrinsic) {
    case Intrinsic.abs: return isReal ? Value.of(fabs(x)) : Value.of(i < 0 ? subtract(0, i) : i);
    case Intrinsic.acos:
      return fabs(x) <= 1 ? Value.of(std.math.acos(x)) : reject("ACOS needs an argument between -1 and 1");
    case Intrinsic.adjustl:
      size_t blanks;
      while (blanks < text.length && text[blanks] == ' ') {
        blanks++;
      }
      return Value.of(text[blanks .. $] ~ text[0 .. blanks]);
    case Intrinsic.adjustr:
      const content = withoutTrailingBlanks(text);
      return Value.of(text[content.length .. $] ~ content);
    case Intrinsic.aint: return Value.of(trunc(x));
    case Intrinsic.anint: return Value.of(round(x));
    case Intrinsic.asin:
      return fabs(x) <= 1 ? Value.of(std.math.asin(x)) : reject("ASIN needs an argument between -1 and 1");
    case Intrinsic.atan: return Value.of(std.math.atan(x));
    case Intrinsic.atan2: return Value.of(std.math.atan2(x, arguments[1].real_));
    case Intrinsic.btest:
      const bit = arguments[1].integer;
      return bit >= 0 && bit < 64 ? Value.of(((i >>> bit) & 1) != 0) : reject("BTEST needs a bit between 0 and 63");
    case Intrinsic.ceiling: return Value.of(truncate(ceil(x)));
    case Intrinsic.char_:
      if (i < 0 || i > 0x10FFFF || !isValidDchar(cast(dchar) i)) {
        reject("CHAR needs a valid character code");
      }
      char[4] buffer;
      const length = encode(buffer, cast(dchar) i);
      return Value.of(buffer[0 .. length].idup);
    case Intrinsic.cos: return Value.of(std.math.cos(x));
    case Intrinsic.cosh: return Value.of(checked(std.math.cosh(x)));
    case Intrinsic.dim:
      if (isReal) {
        return Value.of(x > arguments[1].real_ ? checked(x - arguments[1].real_) : 0.0);
      }
      return Value.of(i > arguments[1].integer ? subtract(i, arguments[1].integer) : 0L);
    case Intrinsic.exp: return Value.of(checked(std.math.exp(x)));
    case Intrinsic.floor: return Value.of(truncate(std.math.floor(x)));
    case Intrinsic.iand: return Value.of(i & arguments[1].integer);
    case Intrinsic.ichar:
      if (text.length == 0) {
        reject("ICHAR needs a character");
      }
      size_t position;
      return Value.of(cast(long) decode(text, position));
    case Intrinsic.ieor: return Value.of(i ^ arguments[1].integer);
    case Intrinsic.index:
      const found = findText(text, arguments[1].text, arguments.length > 2 && arguments[2].integer);
      return Value.of(found < 0 ? 0L : cast(long) characterCount(text[0 .. found]) + 1);
    case Intrinsic.int_: return isReal ? Value.of(truncate(x)) : arguments[0];
    case Intrinsic.ior: return Value.of(i | arguments[1].integer);
    case Intrinsic.ishft:
      const shift = arguments[1].integer;
      if (shift <= -64 || shift >= 64) {
        return Value.of(0L);
      }
      return Value.of(shift >= 0 ? i << shift : cast(long)(cast(ulong) i >> -shift));
    case Intrinsic.len: return Value.of(cast(long) characterCount(text));
    case Intrinsic.len_trim: return Value.of(cast(long) characterCount(withoutTrailingBlanks(text)));
    case Intrinsic.log: return x > 0 ? Value.of(std.math.log(x)) : reject("LOG needs a positive argument");
    case Intrinsic.log10: return x > 0 ? Value.of(std.math.log10(x)) : reject("LOG10 needs a positive argument");
    case Intrinsic.max, Intrinsic.min:
      const comparison = intrinsic == Intrinsic.max ? Comparison.greater : Comparison.less;
      size_t best;
      foreach (k; 1 .. arguments.length) {
        if (compare(comparison, type, arguments[k], arguments[best])) {
          best = k;
        }
      }
      return arguments[best];
    case Intrinsic.merge: return arguments[2].integer ? arguments[0] : arguments[1];
    case Intrinsic.mod:
      if (!isReal) {
        return Value.of(integerRemainder(i, arguments[1].integer));
      }
      return arguments[1].real_ != 0 ? Value.of(fmod(x, arguments[1].real_)) : reject("Division by zero");
    case Intrinsic.modulo:
      if (!isReal) {
        const divisor = arguments[1].integer;
        const rest = integerRemainder(i, divisor);
        return Value.of(rest != 0 && (rest < 0) != (divisor < 0) ? rest + divisor : rest);
      }
      const divisor = arguments[1].real_;
      if (divisor == 0) {
        reject("Division by zero");
      }
      const rest = fmod(x, divisor);
      return Value.of(rest != 0 && (rest < 0) != (divisor < 0) ? rest + divisor : rest);
    case Intrinsic.nint: return Value.of(truncate(round(x)));
    case Intrinsic.not: return Value.of(~i);
    case Intrinsic.real_: return isReal ? arguments[0] : Value.of(cast(double) i);
    case Intrinsic.repeat:
      import std.array : replicate;

      // The caller has already checked the size of the result
      return Value.of(text.replicate(cast(size_t) arguments[1].integer));
    case Intrinsic.sign:
      if (isReal) {
        return Value.of(copysign(x, arguments[1].real_));
      }
      const magnitude = i < 0 ? subtract(0, i) : i;
      return Value.of(arguments[1].integer < 0 ? -magnitude : magnitude);
    case Intrinsic.sin: return Value.of(std.math.sin(x));
    case Intrinsic.sinh: return Value.of(checked(std.math.sinh(x)));
    case Intrinsic.sqrt: return x >= 0 ? Value.of(std.math.sqrt(x)) : reject("SQRT needs a non-negative argument");
    case Intrinsic.tan: return Value.of(checked(std.math.tan(x)));
    case Intrinsic.tanh: return Value.of(std.math.tanh(x));
    case Intrinsic.trim: return Value.of(withoutTrailingBlanks(text));
    default: assert(false, "Not an elemental function");
  }
}

unittest {
  assert(findIntrinsic("sqrt") == Intrinsic.sqrt && findIntrinsic("dsqrt") == Intrinsic.sqrt);
  assert(findIntrinsic("ubound") == Intrinsic.ubound && findIntrinsic("nope") == -1);
  const arguments = [Value.of(-7L), Value.of(3L)];
  assert(evaluate(Intrinsic.mod, DataType.integer, arguments).integer == -1);
  assert(evaluate(Intrinsic.modulo, DataType.integer, arguments).integer == 2);
  assert(evaluate(Intrinsic.max, DataType.integer, arguments).integer == 3);
}
