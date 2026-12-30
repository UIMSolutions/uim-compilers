module uim.compilers.python.domain.services.builtins;

import std.math : isNaN;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.attributes;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.formatting;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.methods;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

bool isBuiltin(string name) {
  return !findBuiltin(name).isUndefined;
}

/// Value of a built-in name, undefined if there is none
Value findBuiltin(string name) {
  switch (name) {
    case "NotImplemented": return Value.simple(ValueKind.notImplemented);
    case "Ellipsis": return Value.simple(ValueKind.ellipsis);
    case "__name__": return Value(new TextObject("__main__"));
    default:
  }
  if (auto type = findPublicClass(name)) {
    return Value(type);
  }
  auto implementation = functionOf(name);
  return implementation is null ? Value.init : Value(new NativeObject(name, implementation));
}

private NativeFunction functionOf(string name) {
  switch (name) {
    case "abs": return &absolute;
    case "all": return &quantify!false;
    case "any": return &quantify!true;
    case "ascii": return (machine, a) { a.expect(1, 1); return machine.text(escapeNonAscii(machine.represent(a[0]))); };
    case "bin": return &digits!(2, "0b");
    case "callable": return &isCallable;
    case "chr": return (machine, a) { a.expect(1, 1); return machine.text(symbolText(Value(machine.toIndex(a[0])))); };
    case "delattr": return (machine, a) {
      a.expect(2, 2);
      machine.deleteAttribute(a[0], nameOf(a[1]));
      return Value.none;
    };
    case "divmod": return (machine, a) {
      a.expect(2, 2);
      return machine.tuple([machine.applyBinary(BinaryOperator.floorDivide, a[0], a[1]),
        machine.applyBinary(BinaryOperator.modulo, a[0], a[1])]);
    };
    case "enumerate": return (machine, a) {
      a.expect(1, 2, "start");
      machine.allocate(4);
      return Value(new EnumerateIterator(machine, machine.iterate(a[0]), machine.toIndex(a.either(1, "start", Value(0L)))));
    };
    case "exit", "quit": return (machine, a) {
      a.expect(0, 1);
      throw new RaisedException(new ExceptionObject(builtinClass("SystemExit"), a.values.dup));
    };
    case "filter": return (machine, a) {
      a.expect(2, 2);
      machine.allocate(4);
      return Value(new FilterIterator(machine, machine.iterate(a[1]), a[0]));
    };
    case "format": return (machine, a) {
      a.expect(1, 2);
      return machine.text(machine.formatValue(a[0], a.count > 1 ? nameOf(a[1]) : ""));
    };
    case "getattr": return &readAttribute;
    case "hasattr": return (machine, a) {
      a.expect(2, 2);
      return Value(!machine.tryAttribute(a[0], nameOf(a[1])).isUndefined);
    };
    case "hash": return (machine, a) { a.expect(1, 1); return Value(cast(long) machine.hashOf(a[0])); };
    case "hex": return &digits!(16, "0x");
    case "id": return (machine, a) {
      a.expect(1, 1);
      return Value(a[0].object is null ? long(a[0].kind) * 8 + a[0].integer * 256 : cast(long) machine.identityOf(a[0].object));
    };
    case "input": return &input;
    case "isinstance": return (machine, a) { a.expect(2, 2); return Value(isInstance(classOf(a[0]), a[1])); };
    case "issubclass": return (machine, a) {
      a.expect(2, 2);
      if (a[0].kind != ValueKind.class_) {
        throw typeError("issubclass() arg 1 must be a class");
      }
      return Value(isInstance(a[0].as!ClassObject, a[1]));
    };
    case "iter": return (machine, a) {
      a.expect(1, 2);
      machine.allocate(4);
      return Value(a.count > 1 ? new CallIterator(machine, a[0], a[1]) : machine.iterate(a[0]));
    };
    case "len": return (machine, a) { a.expect(1, 1); return Value(machine.lengthOf(a[0])); };
    case "map": return (machine, a) {
      a.expect(2, size_t.max);
      return Value(new ParallelIterator(machine, machine.iterators(a.values[1 .. $]), a[0]));
    };
    case "max": return &extreme!(Comparison.greater);
    case "min": return &extreme!(Comparison.less);
    case "next": return &nextItem;
    case "oct": return &digits!(8, "0o");
    case "ord": return (machine, a) {
      a.expect(1, 1);
      if (!a[0].isText || a[0].as!TextObject.length != 1) {
        throw typeError("ord() expected a character");
      }
      return Value(long(a[0].as!TextObject.wide[0]));
    };
    case "pow": return (machine, a) {
      a.expect(2, 3);
      if (a.get(2).isNone) {
        return machine.applyBinary(BinaryOperator.power, a[0], a[1]);
      }
      foreach (value; a.values) {
        if (!value.isNumber || value.kind == ValueKind.floating) {
          throw typeError("pow() 3rd argument not allowed unless all arguments are integers");
        }
      }
      machine.charge(16 + bitLength(toBig(a[1])) * (1 + costOf(a[2], a[2])) / 4);
      return powerModulo(a[0], a[1], a[2]);
    };
    case "print": return &print;
    case "repr": return (machine, a) { a.expect(1, 1); return machine.text(machine.represent(a[0])); };
    case "reversed": return &reversed;
    case "round": return &round;
    case "setattr": return (machine, a) {
      a.expect(3, 3);
      machine.setAttribute(a[0], nameOf(a[1]), a[2]);
      return Value.none;
    };
    case "sorted": return (machine, a) {
      a.expect(1, 1, "key", "reverse");
      return machine.list(machine.sorted(machine.collect(a[0]), a.named("key"),
          machine.truthOf(a.named("reverse", Value(false)))));
    };
    case "sum": return &sum;
    case "vars": return (machine, a) { a.expect(1, 1); return machine.getAttributeOrFail(a[0], "__dict__"); };
    case "zip": return (machine, a) {
      a.expect(0, size_t.max, "strict");
      return Value(new ParallelIterator(machine, machine.iterators(a.positional), Value.init,
          machine.truthOf(a.named("strict", Value(false)))));
    };
    default: return null;
  }
}

private string nameOf(Value value) {
  if (!value.isText) {
    throw typeError("expected a string, not '" ~ typeName(value) ~ "'");
  }
  return value.as!TextObject.text;
}

private IteratorObject[] iterators(VirtualMachine machine, Value[] sources) {
  IteratorObject[] result;
  machine.allocate(4 + sources.length);
  foreach (source; sources) {
    result ~= machine.iterate(source);
  }
  return result;
}

private Value getAttributeOrFail(VirtualMachine machine, Value object, string name) {
  auto result = machine.findAttribute(object, name);
  if (result.isUndefined) {
    throw missingAttribute(object, name);
  }
  return result;
}

/// Undefined also if the program raises an AttributeError.
private Value tryAttribute(VirtualMachine machine, Value object, string name) {
  try {
    return machine.findAttribute(object, name);
  } catch (RaisedException error) {
    if (!error.value.type.isSubclassOf(builtinClass("AttributeError"))) {
      throw error;
    }
    return Value.init;
  }
}

private Value readAttribute(VirtualMachine machine, Arguments a) {
  a.expect(2, 3);
  if (a.count < 3) {
    return machine.getAttributeOrFail(a[0], nameOf(a[1]));
  }
  auto result = machine.tryAttribute(a[0], nameOf(a[1]));
  return result.isUndefined ? a[2] : result;
}

private bool isInstance(ClassObject type, Value candidate) {
  if (candidate.kind == ValueKind.class_) {
    return type.isSubclassOf(candidate.as!ClassObject);
  }
  if (candidate.kind == ValueKind.tuple) {
    foreach (item; candidate.as!TupleObject.items) {
      if (isInstance(type, item)) {
        return true;
      }
    }
    return false;
  }
  throw typeError("isinstance() arg 2 must be a type or a tuple of types");
}

private Value isCallable(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  switch (a[0].kind) with (ValueKind) {
    case function_, native, method, class_, staticMethod: return Value(true);
    default: return Value(!findSpecial(a[0], "__call__").isUndefined);
  }
}

// Input and output

private Value print(VirtualMachine machine, Arguments a) {
  a.expect(0, size_t.max, "sep", "end", "flush");
  string option(string name, string fallback) {
    auto value = a.named(name);
    if (value.isNone) {
      return fallback;
    }
    if (!value.isText) {
      throw typeError(name ~ " must be None or a string, not " ~ typeName(value));
    }
    return value.as!TextObject.text;
  }

  const separator = option("sep", " ");
  const end = option("end", "\n");
  foreach (i, value; a.positional) {
    if (i > 0) {
      machine.print(separator);
    }
    machine.print(machine.toText(value));
  }
  machine.print(end);
  return Value.none;
}

private Value input(VirtualMachine machine, Arguments a) {
  a.expect(0, 1);
  if (a.count) {
    machine.print(machine.toText(a[0]));
  }
  string line;
  if (!machine.readLine(line)) {
    throw raised("EOFError", "EOF when reading a line");
  }
  return machine.text(line);
}

// Numbers

private Value absolute(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  auto value = a[0];
  if (value.isNumber) {
    import std.math : fabs;

    if (value.kind == ValueKind.floating) {
      return Value(fabs(value.floating));
    }
    return compareNumbers(value, Value(0L)) < 0 ? negate(value) : value.kind == ValueKind.boolean ? Value(value.integer) : value;
  }
  auto special = findSpecial(value, "__abs__");
  if (special.isUndefined) {
    throw typeError("bad operand type for abs(): '" ~ typeName(value) ~ "'");
  }
  return machine.callSpecial(value, special);
}

private Value digits(int base, string prefix)(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  auto value = a[0].kind == ValueKind.bigInteger ? a[0] : Value(machine.toIndex(a[0]));
  machine.charge(costOf(value, value));
  const text = integerToText(value, base);
  return machine.text(text[0] == '-' ? "-" ~ prefix ~ text[1 .. $] : prefix ~ text);
}

private Value round(VirtualMachine machine, Arguments a) {
  a.expect(1, 2, "ndigits");
  auto value = a[0];
  auto precision = a.either(1, "ndigits");
  if (value.kind == ValueKind.instance) {
    auto special = findSpecial(value, "__round__");
    if (!special.isUndefined) {
      return precision.isNone ? machine.callSpecial(value, special) : machine.callSpecial(value, special, precision);
    }
  }
  if (!value.isNumber) {
    throw typeError("type " ~ typeName(value) ~ " doesn't define __round__ method");
  }
  if (value.kind == ValueKind.floating) {
    import std.math : rint;

    return precision.isNone ? truncate(rint(value.floating)) : Value(roundTo(value.floating, machine.toIndex(precision)));
  }
  const digits = precision.isNone ? 0 : machine.toIndex(precision);
  if (digits >= 0) {
    return value.kind == ValueKind.boolean ? Value(value.integer) : value;
  }
  if (digits < -20_000) {
    return Value(0L);
  }
  // Round half to even in steps of a power of ten
  auto scale = calculate(BinaryOperator.power, Value(10L), Value(-digits));
  machine.charge(costOf(value, scale));
  auto remainder = calculate(BinaryOperator.modulo, value, scale);
  auto lower = calculate(BinaryOperator.subtract, value, remainder);
  const order = compareNumbers(calculate(BinaryOperator.multiply, remainder, Value(2L)), scale);
  const isOdd = calculate(BinaryOperator.modulo, calculate(BinaryOperator.floorDivide, lower, scale), Value(2L)).integer != 0;
  return order > 0 || (order == 0 && isOdd) ? calculate(BinaryOperator.add, lower, scale) : lower;
}

// Iterables

private Value quantify(bool searched)(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  bool result = !searched;
  machine.each(a[0], (Value item) {
    if (machine.truthOf(item) == searched) {
      result = searched;
      return false;
    }
    return true;
  });
  return Value(result);
}

private Value extreme(Comparison operator)(VirtualMachine machine, Arguments a) {
  a.expect(1, size_t.max, "key", "default");
  auto key = a.named("key");
  Value best;
  Value bestKey;
  machine.each(a.count == 1 ? a[0] : Value(new TupleObject(a.positional)), (Value item) {
    auto itemKey = key.isNone ? item : machine.call(key, [item]);
    if (best.isUndefined || machine.truthOf(machine.applyComparison(operator, itemKey, bestKey))) {
      best = item;
      bestKey = itemKey;
    }
    return true;
  });
  if (best.isUndefined) {
    best = a.named("default", Value.init);
    if (best.isUndefined) {
      throw valueError(a.name ~ "() iterable argument is empty");
    }
  }
  return best;
}

private Value sum(VirtualMachine machine, Arguments a) {
  a.expect(1, 2, "start");
  auto total = a.either(1, "start", Value(0L));
  if (total.isText) {
    throw typeError("sum() can't sum strings [use ''.join(seq) instead]");
  }
  // Compensate the rounding errors like CPython 3.12
  double correction = 0;
  machine.each(a[0], (Value item) {
    if (total.kind == ValueKind.floating && item.isNumber) {
      import std.math : fabs, isFinite;

      const value = toFloat(item);
      const next = total.floating + value;
      if (isFinite(next) && item.kind == ValueKind.floating) {
        correction += fabs(total.floating) >= fabs(value) ? (total.floating - next) + value : (value - next) + total.floating;
      }
      total = Value(next);
    } else {
      total = machine.applyBinary(BinaryOperator.add, total, item);
    }
    return true;
  });
  return total.kind == ValueKind.floating && correction != 0 ? Value(total.floating + correction) : total;
}

private Value nextItem(VirtualMachine machine, Arguments a) {
  a.expect(1, 2);
  if (a[0].kind == ValueKind.instance) {
    auto special = findSpecial(a[0], "__next__");
    if (!special.isUndefined) {
      if (a.count == 1) {
        return machine.callSpecial(a[0], special);
      }
      try {
        return machine.callSpecial(a[0], special);
      } catch (RaisedException error) {
        if (error.value.type.name != "StopIteration") {
          throw error;
        }
        return a[1];
      }
    }
  }
  if (a[0].kind != ValueKind.iterator) {
    throw typeError("'" ~ typeName(a[0]) ~ "' object is not an iterator");
  }
  auto iterator = a[0].as!IteratorObject;
  Value value;
  if (iterator.next(value)) {
    return value;
  }
  if (a.count > 1) {
    return a[1];
  }
  throw stopIteration(iterator);
}

private Value reversed(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  auto source = a[0];
  switch (source.kind) with (ValueKind) {
    case list, tuple, text, range: break;
    case dictionary, view: source = machine.list(machine.collect(source)); break;
    default:
      auto special = findSpecial(source, "__reversed__");
      if (!special.isUndefined) {
        return machine.callSpecial(source, special);
      }
      if (findSpecial(source, "__getitem__").isUndefined || findSpecial(source, "__len__").isUndefined) {
        throw typeError("'" ~ typeName(source) ~ "' object is not reversible");
      }
  }
  machine.allocate(4);
  return Value(new ReverseIterator(machine, source, machine.lengthOf(source)));
}

// Types

/// Function that creates values of a built-in type, undefined if there is none
Value constructorOf(string name) {
  static NativeFunction find(string name) {
    switch (name) {
      case "bool": return (machine, a) { a.expect(0, 1); return Value(a.count && machine.truthOf(a[0])); };
      case "int": return &createInteger;
      case "float": return &createFloat;
      case "str": return (machine, a) {
        a.expect(0, 1);
        return a.count == 0 ? machine.text("") : a[0].isText ? a[0] : machine.text(machine.toText(a[0]));
      };
      case "list": return (machine, a) { a.expect(0, 1); return machine.list(a.count ? machine.collect(a[0]) : null); };
      case "tuple": return (machine, a) {
        a.expect(0, 1);
        return a.count && a[0].kind == ValueKind.tuple ? a[0] : machine.tuple(a.count ? machine.collect(a[0]) : null);
      };
      case "dict": return (machine, a) {
        a.expect(0, 1, a.names);
        auto result = new DictionaryObject;
        machine.allocate(4);
        if (a.count) {
          machine.fill(result, a[0]);
        }
        foreach (i, given; a.names) {
          machine.setItem(result, machine.text(given), a.values[a.count + i]);
        }
        return Value(result);
      };
      case "set": return (machine, a) {
        a.expect(0, 1);
        return Value(a.count ? machine.toSet(a[0]) : new SetObject);
      };
      case "frozenset": return (machine, a) {
        a.expect(0, 1);
        return Value(a.count ? machine.toSet(a[0], true) : new SetObject(true));
      };
      case "range": return &createRange;
      case "slice": return (machine, a) {
        a.expect(1, 3);
        machine.allocate(4);
        return Value(a.count == 1 ? new SliceObject(Value.none, a[0], Value.none) : new SliceObject(a[0], a[1], a.get(2)));
      };
      case "object": return (machine, a) {
        a.expect(0, 0);
        machine.allocate(4);
        return Value(new InstanceObject(builtinClass("object")));
      };
      case "type": return (machine, a) {
        a.expect(1, 1);
        return Value(classOf(a[0]));
      };
      case "property": return (machine, a) {
        a.expect(0, 3);
        machine.allocate(4);
        return Value(new PropertyObject(a.get(0), a.get(1), a.get(2)));
      };
      case "staticmethod": return (machine, a) {
        a.expect(1, 1);
        machine.allocate(4);
        return Value(new WrapperObject(ValueKind.staticMethod, a[0]));
      };
      case "classmethod": return (machine, a) {
        a.expect(1, 1);
        machine.allocate(4);
        return Value(new WrapperObject(ValueKind.classMethod, a[0]));
      };
      case "super": return &createSuper;
      default: return null;
    }
  }

  auto implementation = find(name);
  return implementation is null ? Value.init : Value(new NativeObject(name, implementation));
}

/// Methods of `object` and of `BaseException`, which programs call through super()
Value[string] defaultMethods(bool isException) {
  Value[string] result;
  void add(string name, NativeFunction implementation) {
    result[name] = Value(new NativeObject(name, implementation, builtinClass(isException ? "BaseException" : "object")));
  }

  if (isException) {
    add("__init__", (machine, a) {
      a.expect(0, size_t.max);
      a.self.as!InstanceObject.asException.arguments = a.values.dup;
      return Value.none;
    });
    add("__str__", (machine, a) => machine.text(machine.exceptionText(a.self.as!InstanceObject.asException)));
    return result;
  }
  add("__init__", (machine, a) { a.expect(0, 0); return Value.none; });
  add("__repr__", (machine, a) => machine.text(a.self.kind == ValueKind.instance ? machine.representDefault(a.self)
      : machine.represent(a.self)));
  add("__str__", (machine, a) => machine.text(machine.represent(a.self)));
  add("__eq__", (machine, a) {
    a.expect(1, 1);
    return a.self.isSame(a[0]) ? Value(true) : Value.simple(ValueKind.notImplemented);
  });
  add("__hash__", (machine, a) => Value(cast(long)(a.self.object is null ? machine.hashOf(a.self)
      : machine.identityOf(a.self.object))));
  add("__setattr__", (machine, a) {
    a.expect(2, 2);
    if (a.self.kind != ValueKind.instance) {
      throw typeError("can't apply this __setattr__ to '" ~ typeName(a.self) ~ "' object");
    }
    machine.allocate(4);
    a.self.as!InstanceObject.attributes[nameOf(a[0])] = a[1];
    return Value.none;
  });
  return result;
}

private ExceptionObject asException(InstanceObject instance) {
  return cast(ExceptionObject) instance;
}

private Value createInteger(VirtualMachine machine, Arguments a) {
  a.expect(0, 2, "base");
  if (a.count == 0) {
    return Value(0L);
  }
  auto value = a[0];
  auto base = a.either(1, "base");
  if (value.isText) {
    const text = value.as!TextObject.text;
    const radix = base.isNone ? 10 : machine.toIndex(base);
    if (radix != 0 && (radix < 2 || radix > 36)) {
      throw valueError("int() base must be >= 2 and <= 36, or 0");
    }
    machine.charge(text.length + text.length * text.length / 4096);
    bool isValid;
    auto result = parseInteger(text, cast(int) radix, isValid);
    if (!isValid) {
      throw valueError("invalid literal for int() with base " ~ integerToText(Value(radix)) ~ ": " ~ quote(text));
    }
    return result;
  }
  if (!base.isNone) {
    throw typeError("int() can't convert non-string with explicit base");
  }
  switch (value.kind) with (ValueKind) {
    case boolean: return Value(value.integer);
    case integer, bigInteger: return value;
    case floating: return truncate(value.floating);
    default:
      foreach (name; ["__int__", "__index__", "__trunc__"]) {
        auto special = findSpecial(value, name);
        if (!special.isUndefined) {
          auto result = machine.callSpecial(value, special);
          if (result.isInteger || result.kind == bigInteger) {
            return result;
          }
          throw typeError(name ~ " returned non-int (type " ~ typeName(result) ~ ")");
        }
      }
      throw typeError("int() argument must be a string, a bytes-like object or a real number, not '" ~ typeName(value) ~ "'");
  }
}

private Value createFloat(VirtualMachine machine, Arguments a) {
  a.expect(0, 1);
  if (a.count == 0) {
    return Value(0.0);
  }
  auto value = a[0];
  if (value.isNumber) {
    return Value(toFloat(value));
  }
  if (value.isText) {
    const text = value.as!TextObject.text;
    machine.charge(text.length / 4);
    bool isValid;
    const result = parseFloat(text, isValid);
    if (!isValid) {
      throw valueError("could not convert string to float: " ~ quote(text));
    }
    return Value(result);
  }
  auto special = findSpecial(value, "__float__");
  if (!special.isUndefined) {
    auto result = machine.callSpecial(value, special);
    if (result.kind == ValueKind.floating) {
      return result;
    }
    throw typeError("__float__ returned non-float (type " ~ typeName(result) ~ ")");
  }
  throw typeError("float() argument must be a string or a real number, not '" ~ typeName(value) ~ "'");
}

/// Range with at most 2^63 - 1 items
RangeObject toRange(VirtualMachine machine, Arguments a) {
  a.expect(1, 3);
  const start = a.count > 1 ? machine.toIndex(a[0]) : 0;
  const stop = machine.toIndex(a[a.count > 1 ? 1 : 0]);
  const step = a.count > 2 ? machine.toIndex(a[2]) : 1;
  if (step == 0) {
    throw valueError(a.name ~ "() arg 3 must not be zero");
  }
  ulong length;
  if (step > 0 ? stop > start : stop < start) {
    const distance = step > 0 ? cast(ulong) stop - cast(ulong) start : cast(ulong) start - cast(ulong) stop;
    length = (distance - 1) / (step > 0 ? cast(ulong) step : 0 - cast(ulong) step) + 1;
  }
  if (length > long.max) {
    throw overflowError("The range has too many items");
  }
  machine.allocate(4);
  return new RangeObject(start, stop, step, length);
}

private Value createRange(VirtualMachine machine, Arguments a) {
  return Value(machine.toRange(a));
}

private Value createSuper(VirtualMachine machine, Arguments a) {
  a.expect(0, 2);
  machine.allocate(4);
  if (a.count == 2) {
    if (a[0].kind != ValueKind.class_) {
      throw typeError("super() argument 1 must be a type, not " ~ typeName(a[0]));
    }
    return Value(new SuperObject(a[0].as!ClassObject, a[1]));
  }
  auto frame = machine.callerFrame;
  if (a.count == 1 || frame.callee is null || frame.callee.owner is null || frame.code.positionalCount == 0) {
    throw runtimeError("super(): no arguments");
  }
  // The receiver stays in its local, even if nested functions share it
  auto receiver = frame.slots[0];
  auto type = receiver.kind == ValueKind.class_ ? receiver.as!ClassObject : classOf(receiver);
  if (!type.isSubclassOf(frame.callee.owner)) {
    throw typeError("super(): the first argument is not an instance of the class");
  }
  return Value(new SuperObject(frame.callee.owner, receiver));
}
