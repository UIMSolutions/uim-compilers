module uim.compilers.python.domain.services.operators;

import std.algorithm : cmp;
import std.array : replicate;
import std.math : isNaN;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.formatting;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.texts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

private immutable string[] methodNames = [
  "add", "sub", "mul", "truediv", "floordiv", "mod", "pow", "matmul", "lshift", "rshift", "and", "or", "xor"
];

// Arithmetic

Value applyBinary(VirtualMachine machine, BinaryOperator operator, Value left, Value right, bool inPlace = false) {
  if (left.isNumber && right.isNumber) {
    const cost = costOf(left, right);
    if (cost) {
      machine.charge(cost);
      machine.allocate(cost / 16 + 4);
    }
    return calculate(operator, left, right);
  }
  if (left.kind == ValueKind.instance || right.kind == ValueKind.instance) {
    auto result = machine.callOperator(operator, left, right, inPlace);
    if (!result.isUndefined) {
      return result;
    }
  } else {
    auto result = machine.combine(operator, left, right, inPlace);
    if (!result.isUndefined) {
      return result;
    }
  }
  throw typeError("unsupported operand type(s) for " ~ symbolOf(operator) ~ (inPlace ? "=" : "") ~ ": '" ~ typeName(left)
      ~ "' and '" ~ typeName(right) ~ "'");
}

private Value callOperator(VirtualMachine machine, BinaryOperator operator, Value left, Value right, bool inPlace) {
  const name = methodNames[operator];
  Value attempt(Value receiver, string method, Value other) {
    auto special = findSpecial(receiver, method);
    if (special.isUndefined) {
      return Value.init;
    }
    auto result = machine.callSpecial(receiver, special, other);
    return result.kind == ValueKind.notImplemented ? Value.init : result;
  }

  Value result;
  if (inPlace) {
    result = attempt(left, "__i" ~ name ~ "__", right);
  }
  // The more special type decides first
  const isDerived = left.kind == ValueKind.instance && right.kind == ValueKind.instance
    && classOf(left) !is classOf(right) && classOf(right).isSubclassOf(classOf(left));
  if (result.isUndefined && isDerived) {
    result = attempt(right, "__r" ~ name ~ "__", left);
  }
  if (result.isUndefined) {
    result = attempt(left, "__" ~ name ~ "__", right);
  }
  if (result.isUndefined && !isDerived) {
    result = attempt(right, "__r" ~ name ~ "__", left);
  }
  if (result.isUndefined && left.isText && operator == BinaryOperator.modulo) {
    return machine.text(machine.formatPercent(left.as!TextObject.text, right));
  }
  return result;
}

private Value combine(VirtualMachine machine, BinaryOperator operator, Value left, Value right, bool inPlace) {
  switch (operator) with (ValueKind) {
    case BinaryOperator.add:
      if (left.isText && right.isText) {
        const a = left.as!TextObject.text;
        const b = right.as!TextObject.text;
        machine.checkTextSize(a.length + b.length);
        machine.charge((a.length + b.length) / 64);
        return machine.text(a ~ b);
      }
      if (left.isText || right.isText) {
        if (left.isText) {
          throw typeError("can only concatenate str (not \"" ~ typeName(right) ~ "\") to str");
        }
        return Value.init;
      }
      if (left.kind == list && inPlace) {
        auto items = machine.collect(right);
        left.as!ListObject.items ~= items;
        return left;
      }
      if (left.kind == right.kind && (left.kind == list || left.kind == tuple)) {
        auto a = left.as!SequenceObject.items;
        auto b = right.as!SequenceObject.items;
        machine.charge((a.length + b.length) / 8);
        return left.kind == list ? machine.list(a ~ b) : machine.tuple(a ~ b);
      }
      return Value.init;
    case BinaryOperator.multiply:
      if (right.isInteger) {
        return machine.repeat(left, right.integer, inPlace);
      }
      return left.isInteger ? machine.repeat(right, left.integer, false) : Value.init;
    case BinaryOperator.modulo:
      return left.isText ? machine.text(machine.formatPercent(left.as!TextObject.text, right)) : Value.init;
    case BinaryOperator.bitOr:
      if (left.kind == dictionary && right.kind == dictionary) {
        auto result = inPlace ? left.as!DictionaryObject : machine.copy(left.as!DictionaryObject);
        foreach (entry; right.as!DictionaryObject.table.entries) {
          if (!entry.key.isUndefined) {
            machine.setItem(result, entry.key, entry.value);
          }
        }
        return Value(result);
      }
      return machine.combineSetValues(operator, left, right, inPlace);
    case BinaryOperator.bitAnd, BinaryOperator.bitXor, BinaryOperator.subtract:
      return machine.combineSetValues(operator, left, right, inPlace);
    default:
      return Value.init;
  }
}

private Value repeat(VirtualMachine machine, Value value, long count, bool inPlace) {
  if (count < 0) {
    count = 0;
  }
  void check(size_t length, size_t limit) {
    if (length && count > limit / length) {
      throw new LimitExceededException("The program uses too much memory");
    }
  }

  switch (value.kind) with (ValueKind) {
    case text:
      const content = value.as!TextObject.text;
      check(content.length, int.max);
      machine.checkTextSize(content.length * count);
      machine.charge(content.length * count / 64);
      return machine.text(content.replicate(content.length ? count : 0));
    case list, tuple:
      auto items = value.as!SequenceObject.items;
      check(items.length, int.max);
      machine.allocate(items.length * count);
      machine.charge(items.length * count / 8);
      auto repeated = items.replicate(items.length ? count : 0);
      if (value.kind == list && inPlace) {
        value.as!ListObject.items = repeated;
        return value;
      }
      return value.kind == list ? Value(new ListObject(repeated)) : Value(new TupleObject(repeated));
    default:
      return Value.init;
  }
}

DictionaryObject copy(VirtualMachine machine, DictionaryObject source) {
  auto result = new DictionaryObject;
  machine.allocate(4 + source.table.entries.length * 3);
  machine.charge(source.table.entries.length / 8);
  result.table = source.table.copy;
  return result;
}

SetObject copy(VirtualMachine machine, SetObject source, bool isFrozen) {
  auto result = new SetObject(isFrozen);
  machine.allocate(4 + source.table.entries.length * 3);
  machine.charge(source.table.entries.length / 8);
  result.table = source.table.copy;
  return result;
}

/// Set with the items of any iterable
SetObject toSet(VirtualMachine machine, Value source, bool isFrozen = false) {
  if (source.kind == ValueKind.set || source.kind == ValueKind.frozenSet) {
    return machine.copy(source.as!SetObject, isFrozen);
  }
  auto result = new SetObject(isFrozen);
  machine.allocate(4);
  machine.each(source, (Value item) { machine.addItem(result, item); return true; });
  return result;
}

private bool isSetLike(Value value) {
  return value.kind == ValueKind.set || value.kind == ValueKind.frozenSet
    || (value.kind == ValueKind.view && value.as!ViewObject.mode != ViewMode.values);
}

private Value combineSetValues(VirtualMachine machine, BinaryOperator operator, Value left, Value right, bool inPlace) {
  if (!isSetLike(left) || !isSetLike(right)) {
    return Value.init;
  }
  auto result = machine.combineSets(operator, left, right, left.kind == ValueKind.frozenSet);
  if (inPlace && left.kind == ValueKind.set) {
    auto target = left.as!SetObject;
    const revision = target.table.revision;
    target.table = result.table;
    target.table.revision = revision + 1;
    return left;
  }
  return Value(result);
}

/// Union, intersection, difference or symmetric difference with any iterable
SetObject combineSets(VirtualMachine machine, BinaryOperator operator, Value left, Value right, bool isFrozen) {
  auto source = machine.toSet(left, isFrozen);
  if (operator == BinaryOperator.bitOr) {
    machine.each(right, (Value item) { machine.addItem(source, item); return true; });
    return source;
  }
  auto other = right.kind == ValueKind.set || right.kind == ValueKind.frozenSet ? right.as!SetObject : machine.toSet(right);
  auto result = new SetObject(isFrozen);
  machine.allocate(4);
  foreach (entry; source.table.entries) {
    if (!entry.key.isUndefined && machine.contains(other, entry.key) == (operator == BinaryOperator.bitAnd)) {
      machine.addItem(result, entry.key);
    }
  }
  if (operator == BinaryOperator.bitXor) {
    foreach (entry; other.table.entries) {
      if (!entry.key.isUndefined && !machine.contains(source, entry.key)) {
        machine.addItem(result, entry.key);
      }
    }
  }
  return result;
}

Value applyUnary(VirtualMachine machine, UnaryOperator operator, Value value) {
  if (operator == UnaryOperator.not) {
    return Value(!machine.truthOf(value));
  }
  if (value.isNumber) {
    final switch (operator) {
      case UnaryOperator.negate: return negate(value);
      case UnaryOperator.plus: return value.kind == ValueKind.boolean ? Value(value.integer) : value;
      case UnaryOperator.invert:
        if (value.kind != ValueKind.floating) {
          return calculate(BinaryOperator.subtract, negate(value), Value(1L));
        }
        break;
      case UnaryOperator.not: assert(false);
    }
  }
  static immutable names = ["__neg__", "__pos__", "__invert__"];
  auto special = findSpecial(value, names[operator]);
  if (special.isUndefined) {
    static immutable unarySymbols = ["-", "+", "~"];
    throw typeError("bad operand type for unary " ~ unarySymbols[operator] ~ ": '" ~ typeName(value) ~ "'");
  }
  return machine.callSpecial(value, special);
}

// Comparison

Value applyComparison(VirtualMachine machine, Comparison operator, Value left, Value right) {
  final switch (operator) {
    case Comparison.identical: return Value(left.isSame(right));
    case Comparison.notIdentical: return Value(!left.isSame(right));
    case Comparison.contained: return Value(machine.isContained(left, right));
    case Comparison.notContained: return Value(!machine.isContained(left, right));
    case Comparison.equal, Comparison.notEqual, Comparison.less, Comparison.lessEqual, Comparison.greater,
        Comparison.greaterEqual:
      if (left.kind == ValueKind.instance || right.kind == ValueKind.instance) {
        return machine.compareInstances(operator, left, right);
      }
  }
  if (operator == Comparison.equal) {
    return Value(machine.equals(left, right));
  }
  if (operator == Comparison.notEqual) {
    return Value(!machine.equals(left, right));
  }
  return Value(machine.isOrdered(operator, left, right));
}

private Value compareInstances(VirtualMachine machine, Comparison operator, Value left, Value right) {
  static immutable names = ["__eq__", "__ne__", "__lt__", "__le__", "__gt__", "__ge__"];
  static immutable mirrored = ["__eq__", "__ne__", "__gt__", "__ge__", "__lt__", "__le__"];
  static immutable operators = ["==", "!=", "<", "<=", ">", ">="];
  foreach (attempt; 0 .. 2) {
    auto receiver = attempt == 0 ? left : right;
    auto special = findSpecial(receiver, attempt == 0 ? names[operator] : mirrored[operator]);
    if (!special.isUndefined && !special.isNone) {
      auto result = machine.callSpecial(receiver, special, attempt == 0 ? right : left);
      if (result.kind != ValueKind.notImplemented) {
        return result;
      }
    }
  }
  if (operator == Comparison.equal) {
    return Value(left.isSame(right));
  }
  if (operator == Comparison.notEqual) {
    return Value(!machine.truthOf(machine.compareInstances(Comparison.equal, left, right)));
  }
  throw typeError("'" ~ operators[operator] ~ "' not supported between instances of '" ~ typeName(left) ~ "' and '"
      ~ typeName(right) ~ "'");
}

bool equals(VirtualMachine machine, Value left, Value right) {
  machine.charge(1);
  if (left.isNumber && right.isNumber) {
    return compareNumbers(left, right) == 0;
  }
  if (left.kind == ValueKind.instance || right.kind == ValueKind.instance) {
    return left.isSame(right) || machine.truthOf(machine.compareInstances(Comparison.equal, left, right));
  }
  if (left.kind != right.kind) {
    if (isSetLike(left) && isSetLike(right)) {
      return machine.isSubset(left, right) && machine.lengthOf(left) == machine.lengthOf(right);
    }
    return false;
  }
  if (left.isSame(right)) {
    return true;
  }
  switch (left.kind) with (ValueKind) {
    case text: {
      const a = left.as!TextObject.text;
      const b = right.as!TextObject.text;
      if (a.length != b.length) {
        return false;
      }
      machine.charge(a.length / 64);
      return a == b;
    }
    case list, tuple:
      auto a = left.as!SequenceObject;
      auto b = right.as!SequenceObject;
      if (a.items.length != b.items.length) {
        return false;
      }
      return machine.nested(() {
        for (size_t i = 0; i < a.items.length && i < b.items.length; i++) {
          if (!machine.equals(a.items[i], b.items[i])) {
            return false;
          }
        }
        return a.items.length == b.items.length;
      });
    case dictionary:
      auto a = left.as!DictionaryObject;
      auto b = right.as!DictionaryObject;
      if (a.table.count != b.table.count) {
        return false;
      }
      return machine.nested(() {
        foreach (entry; a.table.entries) {
          if (entry.key.isUndefined) {
            continue;
          }
          auto other = machine.lookup(b, entry.key);
          if (other.isUndefined || !machine.equals(entry.value, other)) {
            return false;
          }
        }
        return true;
      });
    case set, frozenSet, view:
      return isSetLike(left) && isSetLike(right) && machine.lengthOf(left) == machine.lengthOf(right)
        && machine.isSubset(left, right);
    case range:
      const a = left.as!RangeObject;
      const b = right.as!RangeObject;
      return a.length == b.length && (a.length == 0 || (a.start == b.start && (a.length == 1 || a.step == b.step)));
    case method:
      auto a = left.as!MethodObject;
      auto b = right.as!MethodObject;
      return a.callee.isSame(b.callee) && a.receiver.isSame(b.receiver);
    case slice:
      auto a = left.as!SliceObject;
      auto b = right.as!SliceObject;
      return machine.nested(() => machine.equals(a.start, b.start) && machine.equals(a.stop, b.stop)
          && machine.equals(a.step, b.step));
    default:
      return false;
  }
}

private bool isOrdered(VirtualMachine machine, Comparison operator, Value left, Value right) {
  static bool decide(Comparison operator, double order) {
    switch (operator) {
      case Comparison.less: return order < 0;
      case Comparison.lessEqual: return order <= 0;
      case Comparison.greater: return order > 0;
      default: return order >= 0;
    }
  }

  machine.charge(1);
  if (left.isNumber && right.isNumber) {
    return decide(operator, compareNumbers(left, right));
  }
  if (left.isText && right.isText) {
    const a = left.as!TextObject.text;
    const b = right.as!TextObject.text;
    machine.charge((a.length < b.length ? a.length : b.length) / 64);
    // UTF-8 preserves the order of the code points
    return decide(operator, (() @trusted => cmp(cast(immutable(ubyte)[]) a, cast(immutable(ubyte)[]) b))());
  }
  if (left.kind == right.kind && (left.kind == ValueKind.list || left.kind == ValueKind.tuple)) {
    auto a = left.as!SequenceObject;
    auto b = right.as!SequenceObject;
    return machine.nested(() {
      for (size_t i = 0; i < a.items.length && i < b.items.length; i++) {
        if (!machine.equals(a.items[i], b.items[i])) {
          return machine.truthOf(machine.applyComparison(operator, a.items[i], b.items[i]));
        }
      }
      return decide(operator, cast(double) a.items.length - cast(double) b.items.length);
    });
  }
  if (isSetLike(left) && isSetLike(right)) {
    const a = machine.lengthOf(left);
    const b = machine.lengthOf(right);
    switch (operator) {
      case Comparison.less: return a < b && machine.isSubset(left, right);
      case Comparison.lessEqual: return machine.isSubset(left, right);
      case Comparison.greater: return a > b && machine.isSubset(right, left);
      default: return machine.isSubset(right, left);
    }
  }
  return machine.truthOf(machine.compareInstances(operator, left, right));
}

/// Order for sorting, only needs `<`
bool isLess(VirtualMachine machine, Value left, Value right) {
  return machine.truthOf(machine.applyComparison(Comparison.less, left, right));
}

/// Are all items of the first iterable part of the second one?
bool isSubset(VirtualMachine machine, Value left, Value right) {
  bool result = true;
  machine.each(left, (Value item) {
    result = machine.isContained(item, right);
    return result;
  });
  return result;
}

/// item in container
bool isContained(VirtualMachine machine, Value item, Value container) {
  switch (container.kind) with (ValueKind) {
    case text:
      if (!item.isText) {
        throw typeError("'in <string>' requires string as left operand, not " ~ typeName(item));
      }
      const content = container.as!TextObject.text;
      machine.charge(content.length / 32);
      return findText(content, item.as!TextObject.text) >= 0;
    case dictionary, set, frozenSet:
      return machine.contains(container.as!TableObject, item);
    case view:
      auto view_ = container.as!ViewObject;
      if (view_.mode == ViewMode.keys) {
        return machine.contains(view_.dictionary, item);
      }
      if (view_.mode == ViewMode.items) {
        if (item.kind != tuple || item.as!TupleObject.items.length != 2) {
          return false;
        }
        auto value = machine.lookup(view_.dictionary, item.as!TupleObject.items[0]);
        return !value.isUndefined && machine.equals(value, item.as!TupleObject.items[1]);
      }
      break;
    case range:
      if (item.isInteger) {
        const range_ = container.as!RangeObject;
        if (range_.length == 0) {
          return false;
        }
        const last = range_.at(range_.length - 1);
        const isInside = range_.step > 0 ? item.integer >= range_.start && item.integer <= last
          : item.integer <= range_.start && item.integer >= last;
        return isInside && (cast(ulong) item.integer - cast(ulong) range_.start) % cast(ulong)(range_.step > 0
            ? range_.step : 1) == 0 && (range_.step > 0 || (cast(ulong) range_.start - cast(ulong) item.integer)
            % (0 - cast(ulong) range_.step) == 0);
      }
      break;
    case instance:
      auto special = findSpecial(container, "__contains__");
      if (!special.isUndefined) {
        return machine.truthOf(machine.callSpecial(container, special, item));
      }
      break;
    default:
  }
  bool result;
  machine.each(container, (Value candidate) {
    result = candidate.isSame(item) || machine.equals(candidate, item);
    return !result;
  });
  return result;
}
