module uim.compilers.python.domain.services.subscripts;

import std.algorithm : max, min;
import std.conv : to;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Integer argument that has to fit into 64 bit
long toIndex(VirtualMachine machine, Value value) {
  if (value.isInteger) {
    return value.integer;
  }
  if (value.kind == ValueKind.bigInteger) {
    throw overflowError("Python int too large to convert to an index");
  }
  auto special = findSpecial(value, "__index__");
  if (!special.isUndefined) {
    auto result = machine.callSpecial(value, special);
    if (result.isInteger) {
      return result.integer;
    }
  }
  throw typeError("'" ~ typeName(value) ~ "' object cannot be interpreted as an integer");
}

/// Number of items. Throws: TypeError if the value has no length
long lengthOf(VirtualMachine machine, Value value) {
  switch (value.kind) with (ValueKind) {
    case text: return value.as!TextObject.length;
    case list, tuple: return value.as!SequenceObject.items.length;
    case dictionary, set, frozenSet: return value.as!TableObject.table.count;
    case view: return value.as!ViewObject.dictionary.table.count;
    case range: return value.as!RangeObject.length;
    default:
      auto special = findSpecial(value, "__len__");
      if (special.isUndefined) {
        throw typeError("object of type '" ~ typeName(value) ~ "' has no len()");
      }
      const result = machine.toIndex(machine.callSpecial(value, special));
      if (result < 0) {
        throw valueError("__len__() should return >= 0");
      }
      return result;
  }
}

// Hash tables

ulong hashOf(VirtualMachine machine, Value value) {
  machine.charge(1);
  switch (value.kind) with (ValueKind) {
    case boolean, integer, floating, bigInteger: return hashNumber(value);
    case text: return .object.hashOf(value.as!TextObject.text);
    case tuple:
      ulong result = 0x345678;
      foreach (item; value.as!TupleObject.items) {
        result = (result ^ machine.nested(() => machine.hashOf(item))) * 0x9E3779B97F4A7C15 + 1;
      }
      return result;
    case frozenSet:
      ulong sum;
      foreach (entry; value.as!SetObject.table.entries) {
        if (!entry.key.isUndefined) {
          sum += (entry.hash ^ 0x55555555) * 0x9E3779B97F4A7C15;
        }
      }
      machine.charge(value.as!SetObject.table.entries.length / 8);
      return sum;
    case list, dictionary, set, slice:
      throw typeError("unhashable type: '" ~ typeName(value) ~ "'");
    case range:
      const range_ = value.as!RangeObject;
      return range_.length == 0 ? 0 : (range_.start * 31 + range_.length) * 31 + (range_.length > 1 ? range_.step : 0);
    case method:
      auto method_ = value.as!MethodObject;
      return machine.identityOf(method_.callee.object) * 31 + (method_.receiver.object is null ? 0
        : machine.identityOf(method_.receiver.object));
    case instance:
      auto special = findSpecial(value, "__hash__");
      if (special.isNone || (special.isUndefined && !findSpecial(value, "__eq__").isUndefined)) {
        throw typeError("unhashable type: '" ~ typeName(value) ~ "'");
      }
      if (!special.isUndefined) {
        auto result = machine.callSpecial(value, special);
        if (!result.isInteger && result.kind != bigInteger) {
          throw typeError("__hash__ method should return an integer");
        }
        return hashNumber(result);
      }
      return machine.identityOf(value.object);
    default:
      return value.object is null ? value.kind : machine.identityOf(value.object);
  }
}

private ptrdiff_t find(VirtualMachine machine, TableObject container, Value key, ulong hash) {
  ulong cost;
  bool isChanged;
  const position = container.table.find(key, hash, (Value a, Value b) => machine.equals(a, b), cost, isChanged);
  if (cost) {
    machine.charge(cost);
  }
  if (isChanged) {
    throw runtimeError("the container was changed while its keys were compared");
  }
  return position;
}

bool contains(VirtualMachine machine, TableObject container, Value key) {
  return machine.find(container, key, machine.hashOf(key)) >= 0;
}

/// Value of a key, undefined if it does not exist
Value lookup(VirtualMachine machine, DictionaryObject dictionary, Value key) {
  const position = machine.find(dictionary, key, machine.hashOf(key));
  return position < 0 ? Value.init : dictionary.table.entries[position].value;
}

void setItem(VirtualMachine machine, DictionaryObject dictionary, Value key, Value value) {
  const hash = machine.hashOf(key);
  const position = machine.find(dictionary, key, hash);
  if (position >= 0) {
    dictionary.table.entries[position].value = value;
  } else {
    machine.allocate(3);
    dictionary.table.add(key, value, hash);
  }
}

void addItem(VirtualMachine machine, SetObject set, Value item) {
  const hash = machine.hashOf(item);
  if (machine.find(set, item, hash) < 0) {
    machine.allocate(3);
    set.table.add(item, Value.none, hash);
  }
}

/// Returns the removed value, or undefined if the key does not exist.
Value removeKey(VirtualMachine machine, TableObject container, Value key) {
  const position = machine.find(container, key, machine.hashOf(key));
  if (position < 0) {
    return Value.init;
  }
  auto value = container.table.entries[position].value;
  container.table.removeAt(position);
  return value;
}

// Index operator

Value getItem(VirtualMachine machine, Value object, Value index) {
  switch (object.kind) with (ValueKind) {
    case list, tuple:
      auto sequence = object.as!SequenceObject;
      if (index.kind == slice) {
        auto items = machine.takeSlice(sequence.items, index.as!SliceObject);
        return object.kind == list ? machine.list(items) : machine.tuple(items);
      }
      return sequence.items[machine.position(index, sequence.items.length, object)];
    case text:
      auto content = object.as!TextObject;
      if (index.kind == slice) {
        return machine.sliceText(content, index.as!SliceObject);
      }
      const at = machine.position(index, content.length, object);
      if (!content.isAscii) {
        machine.charge(1);
      }
      return machine.text(content.slice(at, at + 1));
    case dictionary:
      auto value = machine.lookup(object.as!DictionaryObject, index);
      if (value.isUndefined) {
        throw keyError(index);
      }
      return value;
    case range:
      auto numbers = object.as!RangeObject;
      if (index.kind == slice) {
        const bounds = machine.resolve(index.as!SliceObject, numbers.length);
        machine.allocate(4);
        return Value(new RangeObject(numbers.at(bounds.start), numbers.at(bounds.stop), numbers.step * bounds.step, bounds.count));
      }
      return Value(numbers.at(machine.position(index, numbers.length, object)));
    case class_:
      // Generic types such as list[int] only appear in annotations
      if (object.as!ClassObject.isBuiltin) {
        return object;
      }
      goto default;
    default:
      auto special = findSpecial(object, "__getitem__");
      if (special.isUndefined) {
        throw typeError("'" ~ typeName(object) ~ "' object is not subscriptable");
      }
      return machine.callSpecial(object, special, index);
  }
}

void setItem(VirtualMachine machine, Value object, Value index, Value value) {
  switch (object.kind) with (ValueKind) {
    case list:
      auto target = object.as!ListObject;
      if (index.kind == slice) {
        machine.assignSlice(target, index.as!SliceObject, value);
      } else {
        target.items[machine.position(index, target.items.length, object, "assignment ")] = value;
      }
      return;
    case dictionary:
      machine.setItem(object.as!DictionaryObject, index, value);
      return;
    default:
      auto special = findSpecial(object, "__setitem__");
      if (special.isUndefined) {
        throw typeError("'" ~ typeName(object) ~ "' object does not support item assignment");
      }
      machine.callSpecial(object, special, index, value);
  }
}

void deleteItem(VirtualMachine machine, Value object, Value index) {
  switch (object.kind) with (ValueKind) {
    case list:
      auto target = object.as!ListObject;
      if (index.kind == slice) {
        const bounds = machine.resolve(index.as!SliceObject, target.items.length);
        if (bounds.step == 1) {
          target.items = target.items[0 .. bounds.start] ~ target.items[bounds.start + bounds.count .. $];
        } else {
          auto isRemoved = new bool[target.items.length];
          foreach (i; 0 .. bounds.count) {
            isRemoved[bounds.start + i * bounds.step] = true;
          }
          Value[] kept;
          foreach (i, item; target.items) {
            if (!isRemoved[i]) {
              kept ~= item;
            }
          }
          target.items = kept;
        }
        machine.charge(target.items.length / 8);
      } else {
        machine.removeAt(target, machine.position(index, target.items.length, object, "assignment "));
      }
      return;
    case dictionary:
      if (machine.removeKey(object.as!DictionaryObject, index).isUndefined) {
        throw keyError(index);
      }
      return;
    default:
      auto special = findSpecial(object, "__delitem__");
      if (special.isUndefined) {
        throw typeError("'" ~ typeName(object) ~ "' object doesn't support item deletion");
      }
      machine.callSpecial(object, special, index);
  }
}

Value removeAt(VirtualMachine machine, ListObject list, size_t position) {
  auto removed = list.items[position];
  machine.charge((list.items.length - position) / 8);
  foreach (i; position .. list.items.length - 1) {
    list.items[i] = list.items[i + 1];
  }
  list.items[$ - 1] = Value.init;
  list.items = list.items[0 .. $ - 1];
  (() @trusted => list.items.assumeSafeAppend())();
  return removed;
}

private size_t position(VirtualMachine machine, Value index, long length, Value object, string purpose = null) {
  long value;
  if (index.isInteger) {
    value = index.integer;
  } else if (index.kind != ValueKind.bigInteger && findSpecial(index, "__index__").isUndefined) {
    throw typeError(typeName(object) ~ " indices must be integers or slices, not " ~ typeName(index));
  } else {
    value = machine.toIndex(index);
  }
  if (value < 0) {
    value += length;
  }
  if (value < 0 || value >= length) {
    throw indexError(object.isText ? "string index out of range" : typeName(object) ~ (object.kind == ValueKind.range
        ? " object index out of range" : " " ~ purpose ~ "index out of range"));
  }
  return cast(size_t) value;
}

// Slices

struct SliceBounds {
  long start;
  long stop;
  long step;
  long count;
}

/// Apply a slice to a sequence of the given length.
SliceBounds resolve(VirtualMachine machine, SliceObject slice, long length) {
  long bound(Value value, long fallback, long lowest, long highest) {
    if (value.isNone) {
      return fallback;
    }
    long result;
    if (value.kind == ValueKind.bigInteger) {
      return value.as!BigIntegerObject.value < 0 ? lowest : highest;
    }
    result = machine.toIndex(value);
    if (result < 0) {
      result += length;
    }
    return max(lowest, min(highest, result));
  }

  SliceBounds result;
  result.step = slice.step.isNone ? 1 : machine.toIndex(slice.step);
  if (result.step == 0) {
    throw valueError("slice step cannot be zero");
  }
  result.step = max(-long.max, result.step);
  if (result.step > 0) {
    result.start = bound(slice.start, 0, 0, length);
    result.stop = bound(slice.stop, length, 0, length);
    result.count = result.stop > result.start ? (result.stop - result.start - 1) / result.step + 1 : 0;
  } else {
    result.start = bound(slice.start, length - 1, -1, length - 1);
    result.stop = bound(slice.stop, -1, -1, length - 1);
    result.count = result.stop < result.start ? (result.start - result.stop - 1) / -result.step + 1 : 0;
  }
  return result;
}

private Value[] takeSlice(VirtualMachine machine, Value[] items, SliceObject slice) {
  const bounds = machine.resolve(slice, items.length);
  machine.charge(bounds.count / 8);
  if (bounds.step == 1) {
    return items[bounds.start .. bounds.start + bounds.count].dup;
  }
  auto result = new Value[bounds.count];
  foreach (i, ref item; result) {
    item = items[bounds.start + i * bounds.step];
  }
  return result;
}

private Value sliceText(VirtualMachine machine, TextObject content, SliceObject slice) {
  import std.array : appender;

  const bounds = machine.resolve(slice, content.length);
  machine.charge(bounds.count / 16);
  if (bounds.step == 1) {
    return machine.text(content.slice(bounds.start, bounds.start + bounds.count));
  }
  auto result = appender!string;
  if (content.isAscii) {
    foreach (i; 0 .. bounds.count) {
      result ~= content.text[bounds.start + i * bounds.step];
    }
  } else {
    auto wide = content.wide;
    foreach (i; 0 .. bounds.count) {
      result ~= wide[bounds.start + i * bounds.step];
    }
  }
  return machine.text(result.data);
}

private void assignSlice(VirtualMachine machine, ListObject target, SliceObject slice, Value value) {
  auto items = machine.collect(value);
  const bounds = machine.resolve(slice, target.items.length);
  machine.charge((target.items.length + items.length) / 8);
  if (bounds.step == 1) {
    machine.allocate(items.length);
    target.items = target.items[0 .. bounds.start] ~ items ~ target.items[bounds.start + bounds.count .. $];
    return;
  }
  if (items.length != bounds.count) {
    throw valueError("attempt to assign sequence of size " ~ items.length.to!string ~ " to extended slice of size "
        ~ bounds.count.to!string);
  }
  foreach (i, item; items) {
    target.items[bounds.start + i * bounds.step] = item;
  }
}
