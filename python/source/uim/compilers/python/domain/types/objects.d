module uim.compilers.python.domain.types.objects;

import std.bigint : BigInt;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.types.attributetable;
import uim.compilers.python.domain.types.bytecode;
import uim.compilers.python.domain.types.hashtable;
import uim.compilers.python.domain.types.value;

@safe:

/// Immutable Unicode string. Offsets of programs count code points.
final class TextObject : HeapObject {
  string text;
  private ptrdiff_t _length = -1;
  private dstring _wide;

  this(string text) {
    this.text = text;
  }

  override ValueKind kind() const { return ValueKind.text; }
  override size_t cells() const { return 3 + (text.length + _wide.length * 4) / Value.sizeof; }

  size_t length() {
    if (_length < 0) {
      _length = 0;
      foreach (unit; text) {
        _length += (unit & 0xC0) != 0x80;
      }
    }
    return _length;
  }

  bool isAscii() {
    return length == text.length;
  }

  string slice(size_t start, size_t end) {
    import std.conv : to;

    return isAscii ? text[start .. end] : wide[start .. end].to!string;
  }

  dstring wide() {
    import std.conv : to;

    if (_wide is null) {
      _wide = text.to!dstring;
    }
    return _wide;
  }
}

/// Integer outside of the 64 bit range.
final class BigIntegerObject : HeapObject {
  BigInt value;

  this(BigInt value) {
    this.value = value;
  }

  override ValueKind kind() const { return ValueKind.bigInteger; }
  override size_t cells() const { return 4 + value.ulongLength / 3; }
}

/// Common base of lists and tuples.
abstract class SequenceObject : HeapObject {
  Value[] items;

  override void visit(scope Visitor visitor) {
    foreach (item; items) {
      visitor(item);
    }
  }

  override size_t cells() const { return 2 + items.length; }
}

final class ListObject : SequenceObject {
  this(Value[] items) {
    this.items = items;
  }

  override ValueKind kind() const { return ValueKind.list; }
}

final class TupleObject : SequenceObject {
  this(Value[] items) {
    this.items = items;
  }

  override ValueKind kind() const { return ValueKind.tuple; }
}

/// Common base of dictionaries and sets.
abstract class TableObject : HeapObject {
  HashTable table;

  override void visit(scope Visitor visitor) {
    foreach (entry; table.entries) {
      visitor(entry.key);
      visitor(entry.value);
    }
  }

  override size_t cells() const { return 4 + table.entries.length * 3; }
}

final class DictionaryObject : TableObject {
  override ValueKind kind() const { return ValueKind.dictionary; }
}

final class SetObject : TableObject {
  private bool _isFrozen;

  this(bool isFrozen = false) {
    _isFrozen = isFrozen;
  }

  override ValueKind kind() const { return _isFrozen ? ValueKind.frozenSet : ValueKind.set; }
}

/// Which part of a dictionary a view shows.
enum ViewMode {
  keys,
  values,
  items
}

final class ViewObject : HeapObject {
  DictionaryObject dictionary;
  ViewMode mode;

  this(DictionaryObject dictionary, ViewMode mode) {
    this.dictionary = dictionary;
    this.mode = mode;
  }

  override ValueKind kind() const { return ValueKind.view; }
  override void visit(scope Visitor visitor) { visitor(Value(dictionary)); }
}

final class RangeObject : HeapObject {
  long start;
  long stop; /// Only for display, the length decides
  long step;
  long length;

  this(long start, long stop, long step, long length) {
    this.start = start;
    this.stop = stop;
    this.step = step;
    this.length = length;
  }

  override ValueKind kind() const { return ValueKind.range; }

  long at(long index) const {
    return start + index * step;
  }
}

final class SliceObject : HeapObject {
  Value start;
  Value stop;
  Value step;

  this(Value start, Value stop, Value step) {
    this.start = start;
    this.stop = stop;
    this.step = step;
  }

  override ValueKind kind() const { return ValueKind.slice; }

  override void visit(scope Visitor visitor) {
    visitor(start);
    visitor(stop);
    visitor(step);
  }
}

/// Produces a sequence of values.
abstract class IteratorObject : HeapObject {
  Value result = Value.simple(ValueKind.none); /// Return value of a generator

  override ValueKind kind() const { return ValueKind.iterator; }

  /// Returns false at the end.
  abstract bool next(out Value value);

  string typeName() const { return "iterator"; }
}

/// Variable shared between functions.
final class CellObject {
  Value value;
  uint mark;
}

final class FunctionObject : HeapObject {
  Code code;
  string name;
  Value[] defaults; /// One per parameter, undefined if it is required
  CellObject[] closure;
  ClassObject owner; /// Class whose body defined the function
  Value[string] attributes;

  override ValueKind kind() const { return ValueKind.function_; }
  override size_t cells() const { return 8 + defaults.length + closure.length; }

  override void visit(scope Visitor visitor) {
    foreach (value; defaults) {
      visitor(value);
    }
    foreach (value; attributes) {
      visitor(value);
    }
    foreach (cell; closure) {
      visitor(cell.value);
    }
  }
}

/// Function together with its first argument.
final class MethodObject : HeapObject {
  Value receiver;
  Value callee;

  this(Value receiver, Value callee) {
    this.receiver = receiver;
    this.callee = callee;
  }

  override ValueKind kind() const { return ValueKind.method; }

  override void visit(scope Visitor visitor) {
    visitor(receiver);
    visitor(callee);
  }
}

final class ClassObject : HeapObject {
  string name;
  ClassObject[] bases;
  ClassObject[] order; /// Method resolution order, starts with the class itself
  Value[string] attributes;
  bool isBuiltin;
  Value constructor;   /// Native function that creates values of a built-in type

  override ValueKind kind() const { return ValueKind.class_; }
  override size_t cells() const { return 12 + order.length + attributes.length * 4; }

  override void visit(scope Visitor visitor) {
    foreach (value; attributes) {
      visitor(value);
    }
    foreach (base; bases) {
      visitor(Value(base));
    }
  }

  bool isSubclassOf(const ClassObject other) const {
    foreach (candidate; order) {
      if (candidate is other) {
        return true;
      }
    }
    return false;
  }

  /// Attribute of this class or its bases, undefined if there is none.
  Value lookup(string attribute) {
    foreach (candidate; order) {
      if (auto value = attribute in candidate.attributes) {
        return *value;
      }
    }
    return Value.init;
  }
}

class InstanceObject : HeapObject {
  ClassObject type;
  AttributeTable attributes;

  this(ClassObject type) {
    this.type = type;
  }

  override ValueKind kind() const { return ValueKind.instance; }
  override size_t cells() const { return 4 + attributes.length * 4; }

  override void visit(scope Visitor visitor) {
    visitor(Value(type));
    foreach (name, value; attributes) {
      visitor(value);
    }
  }
}

final class ExceptionObject : InstanceObject {
  Value[] arguments;
  Value cause = Value.simple(ValueKind.none);
  uint line; /// Where it was raised first

  this(ClassObject type, Value[] arguments) {
    super(type);
    this.arguments = arguments;
  }

  override void visit(scope Visitor visitor) {
    super.visit(visitor);
    visitor(cause);
    foreach (value; arguments) {
      visitor(value);
    }
  }
}

final class ModuleObject : HeapObject {
  string name;
  Value[string] attributes;

  this(string name) {
    this.name = name;
  }

  override ValueKind kind() const { return ValueKind.module_; }
}

final class PropertyObject : HeapObject {
  Value getter;
  Value setter;
  Value deleter;

  this(Value getter, Value setter, Value deleter) {
    this.getter = getter;
    this.setter = setter;
    this.deleter = deleter;
  }

  override ValueKind kind() const { return ValueKind.property; }

  override void visit(scope Visitor visitor) {
    visitor(getter);
    visitor(setter);
    visitor(deleter);
  }
}

/// Result of staticmethod() or classmethod().
final class WrapperObject : HeapObject {
  private ValueKind _kind;
  Value callee;

  this(ValueKind kind, Value callee) {
    _kind = kind;
    this.callee = callee;
  }

  override ValueKind kind() const { return _kind; }
  override void visit(scope Visitor visitor) { visitor(callee); }
}

/// Result of super(): finds attributes behind `owner`.
final class SuperObject : HeapObject {
  ClassObject owner;
  Value receiver;

  this(ClassObject owner, Value receiver) {
    this.owner = owner;
    this.receiver = receiver;
  }

  override ValueKind kind() const { return ValueKind.superProxy; }
  override void visit(scope Visitor visitor) { visitor(receiver); }
}
