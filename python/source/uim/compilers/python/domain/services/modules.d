module uim.compilers.python.domain.services.modules;

import std.math : E, PI;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.builtins;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Can programs import this module?
bool isModule(string name) pure nothrow @nogc {
  return name == "math" || name == "random" || name == "time" || name == "sys";
}

Value createModule(string name) {
  auto result = new ModuleObject(name);
  void add(string member, NativeFunction implementation) {
    result.attributes[member] = Value(new NativeObject(member, implementation));
  }

  switch (name) {
    case "math":
      result.attributes["pi"] = Value(double(PI));
      result.attributes["e"] = Value(double(E));
      result.attributes["tau"] = Value(double(2 * PI));
      result.attributes["inf"] = Value(double.infinity);
      result.attributes["nan"] = Value(double.nan);
      addMathFunctions(&add);
      break;
    case "random": addRandomFunctions(&add); break;
    case "time":
      add("time", (machine, a) { a.expect(0, 0); return Value(machine.secondsSinceEpoch); });
      add("perf_counter", (machine, a) { a.expect(0, 0); return Value(machine.secondsSinceEpoch); });
      add("monotonic", (machine, a) { a.expect(0, 0); return Value(machine.secondsSinceEpoch); });
      break;
    case "sys":
      result.attributes["maxsize"] = Value(long.max);
      result.attributes["version"] = Value(new TextObject("3.12 (uim-python)"));
      result.attributes["argv"] = Value(new ListObject([Value(new TextObject(""))]));
      result.attributes["exit"] = findBuiltin("exit");
      break;
    default: assert(false, "the analyzer only accepts known modules");
  }
  return Value(result);
}

private alias Registration = void delegate(string name, NativeFunction implementation) @safe;

// math

private double numberOf(VirtualMachine machine, Value value) {
  if (!value.isNumber) {
    auto special = findSpecial(value, "__float__");
    if (special.isUndefined) {
      throw typeError("must be real number, not " ~ typeName(value));
    }
    value = machine.callSpecial(value, special);
  }
  return toFloat(value);
}

private double checkResult(double result, bool hasFiniteInput) {
  import std.math : isInfinity, isNaN;

  if (hasFiniteInput && isNaN(result)) {
    throw valueError("math domain error");
  }
  if (hasFiniteInput && isInfinity(result)) {
    throw overflowError("math range error");
  }
  return result;
}

/// Function of the C library with one argument
private NativeFunction unary(string name)() {
  return (machine, a) {
    import std.math : isFinite;
    static import core.stdc.math;

    a.expect(1, 1);
    const x = machine.numberOf(a[0]);
    const result = (() @trusted => __traits(getMember, core.stdc.math, name)(x))();
    return Value(checkResult(result, isFinite(x)));
  };
}

private NativeFunction logarithm(string name)() {
  return (machine, a) {
    static import core.stdc.math;

    a.expect(1, 1);
    return Value(machine.logarithmOf(a[0], (x) @trusted => __traits(getMember, core.stdc.math, name)(x), name == "log2" ? 1
        : name == "log10" ? 0.30102999566398119521 : 0.69314718055994530942));
  };
}

/// Logarithms also work for integers that are too large for floating point numbers.
private double logarithmOf(VirtualMachine machine, Value value, double function(double) @safe calculate, double ofTwo) {
  if (value.kind == ValueKind.bigInteger && compareNumbers(value, Value(0L)) > 0) {
    const bits = bitLength(value.as!BigIntegerObject.value);
    if (bits > 1000) {
      const shift = long(bits) - 64;
      auto top = .calculate(BinaryOperator.shiftRight, value, Value(shift));
      return calculate(toFloat(top)) + shift * ofTwo;
    }
  }
  const x = machine.numberOf(value);
  if (x <= 0) {
    throw valueError("math domain error");
  }
  return calculate(x);
}

private double naturalLogarithm(double x) @trusted {
  static import core.stdc.math;

  return core.stdc.math.log(x);
}

private void addMathFunctions(scope Registration add) {
  static foreach (name; ["sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
      "exp", "sqrt", "fabs", "expm1", "cbrt", "erf"]) {
    add(name, unary!name);
  }
  add("log2", logarithm!"log2");
  add("log10", logarithm!"log10");
  add("log", (machine, a) {
    a.expect(1, 2);
    const result = machine.logarithmOf(a[0], &naturalLogarithm, 0.69314718055994530942);
    if (a.count < 2) {
      return Value(result);
    }
    const base = machine.logarithmOf(a[1], &naturalLogarithm, 0.69314718055994530942);
    if (base == 0) {
      throw divisionError("float division by zero");
    }
    return Value(result / base);
  });
  add("floor", &roundDirected!"__floor__");
  add("ceil", &roundDirected!"__ceil__");
  add("trunc", &roundDirected!"__trunc__");
  add("atan2", (machine, a) {
    static import core.stdc.math;

    a.expect(2, 2);
    const y = machine.numberOf(a[0]);
    const x = machine.numberOf(a[1]);
    return Value((() @trusted => core.stdc.math.atan2(y, x))());
  });
  add("pow", (machine, a) {
    import std.math : isFinite;

    a.expect(2, 2);
    const x = machine.numberOf(a[0]);
    const y = machine.numberOf(a[1]);
    if (x == 0 && y < 0) {
      throw valueError("math domain error");
    }
    return Value(checkResult(powerOf(x, y), isFinite(x) && isFinite(y)));
  });
  add("fmod", (machine, a) {
    import std.math : fmod, isFinite;

    a.expect(2, 2);
    const x = machine.numberOf(a[0]);
    const y = machine.numberOf(a[1]);
    return Value(checkResult(y == 0 ? double.nan : fmod(x, y), isFinite(x) && isFinite(y)));
  });
  add("copysign", (machine, a) {
    import std.math : copysign;

    a.expect(2, 2);
    return Value(copysign(machine.numberOf(a[0]), machine.numberOf(a[1])));
  });
  add("hypot", (machine, a) {
    static import core.stdc.math;

    a.expect(0, size_t.max);
    double result = 0;
    foreach (value; a.values) {
      const x = machine.numberOf(value);
      result = (() @trusted => core.stdc.math.hypot(result, x))();
    }
    return Value(result);
  });
  add("degrees", (machine, a) { a.expect(1, 1); return Value(machine.numberOf(a[0]) * (180 / double(PI))); });
  add("radians", (machine, a) { a.expect(1, 1); return Value(machine.numberOf(a[0]) * (double(PI) / 180)); });
  add("isnan", (machine, a) { import std.math : isNaN; a.expect(1, 1); return Value(isNaN(machine.numberOf(a[0]))); });
  add("isinf", (machine, a) { import std.math : isInfinity; a.expect(1, 1); return Value(isInfinity(machine.numberOf(a[0]))); });
  add("isfinite", (machine, a) { import std.math : isFinite; a.expect(1, 1); return Value(isFinite(machine.numberOf(a[0]))); });
  add("isclose", (machine, a) {
    import std.algorithm : max;
    import std.math : fabs, isInfinity;

    a.expect(2, 2, "rel_tol", "abs_tol");
    const x = machine.numberOf(a[0]);
    const y = machine.numberOf(a[1]);
    const relative = machine.numberOf(a.named("rel_tol", Value(1e-9)));
    const absolute = machine.numberOf(a.named("abs_tol", Value(0.0)));
    if (x == y) {
      return Value(true);
    }
    return Value(!isInfinity(x) && !isInfinity(y) && fabs(x - y) <= max(relative * max(fabs(x), fabs(y)), absolute));
  });
  add("gcd", (machine, a) {
    a.expect(0, size_t.max);
    auto result = Value(0L);
    foreach (value; a.values) {
      result = machine.greatestDivisor(result, value);
    }
    return result;
  });
  add("lcm", (machine, a) {
    a.expect(0, size_t.max);
    auto result = Value(1L);
    foreach (value; a.values) {
      auto divisor = machine.greatestDivisor(result, value);
      if (!machine.truthOf(divisor) || !machine.truthOf(value)) {
        return Value(0L);
      }
      result = machine.applyBinary(BinaryOperator.multiply, machine.applyBinary(BinaryOperator.floorDivide, result, divisor), value);
      if (compareNumbers(result, Value(0L)) < 0) {
        result = negate(result);
      }
    }
    return result;
  });
  add("factorial", (machine, a) {
    a.expect(1, 1);
    const n = machine.toIndex(a[0]);
    if (n < 0) {
      throw valueError("factorial() not defined for negative values");
    }
    return machine.product(2, n);
  });
  add("comb", (machine, a) {
    a.expect(2, 2);
    const n = machine.toIndex(a[0]);
    long k = machine.toIndex(a[1]);
    if (n < 0 || k < 0) {
      throw valueError("n and k must be non-negative integers");
    }
    if (k > n) {
      return Value(0L);
    }
    k = k > n - k ? n - k : k;
    auto result = Value(1L);
    foreach (i; 0 .. k) {
      machine.charge(1);
      result = machine.applyBinary(BinaryOperator.multiply, result, Value(n - i));
      result = machine.applyBinary(BinaryOperator.floorDivide, result, Value(i + 1));
    }
    return result;
  });
  add("perm", (machine, a) {
    a.expect(1, 2);
    const n = machine.toIndex(a[0]);
    const k = a.count > 1 ? machine.toIndex(a[1]) : n;
    if (n < 0 || k < 0) {
      throw valueError("n and k must be non-negative integers");
    }
    return k > n ? Value(0L) : machine.product(n - k + 1, n);
  });
  add("isqrt", (machine, a) {
    a.expect(1, 1);
    auto value = a[0].kind == ValueKind.bigInteger ? a[0] : Value(machine.toIndex(a[0]));
    if (compareNumbers(value, Value(0L)) < 0) {
      throw valueError("isqrt() argument must be nonnegative");
    }
    return machine.integerRoot(value);
  });
  add("prod", (machine, a) {
    a.expect(1, 1, "start");
    auto result = a.named("start", Value(1L));
    machine.each(a[0], (Value item) {
      result = machine.applyBinary(BinaryOperator.multiply, result, item);
      return true;
    });
    return result;
  });
  add("dist", (machine, a) {
    static import core.stdc.math;

    a.expect(2, 2);
    auto p = machine.collect(a[0]);
    auto q = machine.collect(a[1]);
    if (p.length != q.length) {
      throw valueError("both points must have the same number of dimensions");
    }
    double result = 0;
    foreach (i, value; p) {
      const difference = machine.numberOf(value) - machine.numberOf(q[i]);
      result = (() @trusted => core.stdc.math.hypot(result, difference))();
    }
    return Value(result);
  });
  add("fsum", (machine, a) {
    a.expect(1, 1);
    // Exact partial sums that do not overlap
    double[] parts;
    machine.each(a[0], (Value item) {
      import std.math : fabs;

      double x = machine.numberOf(item);
      double[] next;
      foreach (part; parts) {
        double y = part;
        if (fabs(x) < fabs(y)) {
          const swap = x;
          x = y;
          y = swap;
        }
        const high = x + y;
        const low = y - (high - x);
        if (low != 0) {
          next ~= low;
        }
        x = high;
      }
      parts = next ~ x;
      machine.charge(parts.length);
      return true;
    });
    double result = 0;
    foreach (part; parts) {
      result += part;
    }
    return Value(result);
  });
}

private Value roundDirected(string special)(VirtualMachine machine, Arguments a) {
  import std.math : ceil, floor;

  a.expect(1, 1);
  auto value = a[0];
  if (value.isInteger) {
    return Value(value.integer);
  }
  if (value.kind == ValueKind.bigInteger) {
    return value;
  }
  auto method = findSpecial(value, special);
  if (!method.isUndefined) {
    return machine.callSpecial(value, method);
  }
  const number = machine.numberOf(value);
  static if (special == "__floor__") {
    return truncate(floor(number));
  } else static if (special == "__ceil__") {
    return truncate(ceil(number));
  } else {
    return truncate(number);
  }
}

private Value greatestDivisor(VirtualMachine machine, Value a, Value b) {
  Value integer(Value value) {
    auto result = value.kind == ValueKind.bigInteger ? value : Value(machine.toIndex(value));
    return compareNumbers(result, Value(0L)) < 0 ? negate(result) : result;
  }

  a = integer(a);
  b = integer(b);
  while (machine.truthOf(b)) {
    machine.charge(1);
    auto remainder = machine.applyBinary(BinaryOperator.modulo, a, b);
    a = b;
    b = remainder;
  }
  return a;
}

/// Product of all integers from `first` to `last`
private Value product(VirtualMachine machine, long first, long last) {
  auto result = Value(1L);
  for (long i = first; i <= last; i++) {
    machine.charge(1);
    result = machine.applyBinary(BinaryOperator.multiply, result, Value(i));
  }
  return result;
}

private Value integerRoot(VirtualMachine machine, Value value) {
  if (!machine.truthOf(value)) {
    return Value(0L);
  }
  // Newton's method from above
  auto x = calculate(BinaryOperator.shiftLeft, Value(1L), Value(long(bitLength(toBig(value)) + 1) / 2));
  while (true) {
    machine.charge(4);
    auto sum = machine.applyBinary(BinaryOperator.add, x, machine.applyBinary(BinaryOperator.floorDivide, value, x));
    auto next = machine.applyBinary(BinaryOperator.shiftRight, sum, Value(1L));
    if (compareNumbers(next, x) >= 0) {
      return x;
    }
    x = next;
  }
}

// random

/// SplitMix64, good enough for games and simulations but not for secrets
private ulong nextRandom(VirtualMachine machine) {
  machine.randomState += 0x9E3779B97F4A7C15;
  ulong z = machine.randomState;
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EB;
  return z ^ (z >> 31);
}

/// Number from 0 up to but not including 1
private double nextFraction(VirtualMachine machine) {
  return (machine.nextRandom >> 11) * 0x1p-53;
}

/// Evenly distributed number below the limit
private ulong nextBelow(VirtualMachine machine, ulong limit) {
  const rest = (ulong.max % limit + 1) % limit;
  ulong result;
  do {
    result = machine.nextRandom;
  } while (result > ulong.max - rest);
  return result % limit;
}

private void addRandomFunctions(scope Registration add) {
  add("seed", (machine, a) {
    a.expect(0, 1);
    machine.randomState = a.get(0).isNone ? cast(ulong)(machine.secondsSinceEpoch * 1000) : machine.hashOf(a[0]);
    return Value.none;
  });
  add("random", (machine, a) { a.expect(0, 0); return Value(machine.nextFraction); });
  add("uniform", (machine, a) {
    a.expect(2, 2);
    const low = machine.numberOf(a[0]);
    return Value(low + (machine.numberOf(a[1]) - low) * machine.nextFraction);
  });
  add("randint", (machine, a) {
    a.expect(2, 2);
    const low = machine.toIndex(a[0]);
    const high = machine.toIndex(a[1]);
    if (high < low) {
      throw valueError("empty range for randint()");
    }
    const size = cast(ulong) high - cast(ulong) low + 1;
    return Value(cast(long)(cast(ulong) low + (size == 0 ? machine.nextRandom : machine.nextBelow(size))));
  });
  add("randrange", (machine, a) {
    const range = machine.toRange(a);
    if (range.length == 0) {
      throw valueError("empty range for randrange()");
    }
    return Value(range.at(machine.nextBelow(range.length)));
  });
  add("choice", (machine, a) {
    a.expect(1, 1);
    const length = machine.lengthOf(a[0]);
    if (length == 0) {
      throw indexError("Cannot choose from an empty sequence");
    }
    return machine.getItem(a[0], Value(cast(long) machine.nextBelow(length)));
  });
  add("choices", (machine, a) {
    a.expect(1, 1, "k");
    auto items = machine.collect(a[0]);
    if (items.length == 0) {
      throw indexError("Cannot choose from an empty population");
    }
    Value[] result;
    foreach (_; 0 .. machine.toIndex(a.named("k", Value(1L)))) {
      machine.charge(1);
      machine.allocate(1);
      result ~= items[machine.nextBelow(items.length)];
    }
    return machine.list(result);
  });
  add("shuffle", (machine, a) {
    a.expect(1, 1);
    if (a[0].kind != ValueKind.list) {
      throw typeError("shuffle() needs a list");
    }
    machine.shuffle(a[0].as!ListObject.items);
    return Value.none;
  });
  add("sample", (machine, a) {
    a.expect(1, 2, "k");
    auto items = machine.collect(a[0]);
    const count = machine.toIndex(a.either(1, "k"));
    if (count < 0 || count > items.length) {
      throw valueError("Sample larger than population or is negative");
    }
    machine.shuffle(items);
    return machine.list(items[0 .. count]);
  });
}

private void shuffle(VirtualMachine machine, Value[] items) {
  machine.charge(items.length);
  foreach_reverse (i; 1 .. items.length) {
    const other = machine.nextBelow(i + 1);
    auto swap = items[i];
    items[i] = items[other];
    items[other] = swap;
  }
}
