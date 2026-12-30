module uim.compilers.python.domain.types.value;

import uim.compilers.python.domain.enumerations;

@safe:

/// Visits the values an object refers to.
alias Visitor = void delegate(Value value) @safe;

/// Base of everything that does not fit into a Value itself.
abstract class HeapObject {
  uint mark; /// Last memory check that has reached the object

  abstract ValueKind kind() const pure nothrow @nogc;

  /// Report all referenced values.
  void visit(scope Visitor visitor) {
  }

  /// Approximate size in units of one Value.
  size_t cells() const {
    return 4;
  }
}

/// Dynamically typed runtime value.
struct Value {
  ValueKind kind;
  private union {
    long _integer;
    double _floating;
  }
  private HeapObject _object;

  this(long value) pure nothrow @nogc {
    kind = ValueKind.integer;
    _integer = value;
  }

  this(bool value) pure nothrow @nogc {
    kind = ValueKind.boolean;
    _integer = value;
  }

  this(double value) pure nothrow @nogc {
    kind = ValueKind.floating;
    _floating = value;
  }

  this(HeapObject value) pure nothrow @nogc {
    kind = value.kind;
    _object = value;
  }

  static Value none() pure nothrow @nogc {
    return simple(ValueKind.none);
  }

  /// A value without content, such as None
  static Value simple(ValueKind kind) pure nothrow @nogc {
    Value result;
    result.kind = kind;
    return result;
  }

  /// Content of an integer or boolean
  long integer() const pure nothrow @nogc {
    return _integer;
  }

  double floating() const pure nothrow @nogc {
    return _floating;
  }

  HeapObject object() pure nothrow @nogc {
    return _object;
  }

  /// Content of a known class. The kind has to be checked before.
  T as(T : HeapObject)() @trusted {
    debug assert(cast(T) _object !is null);
    return cast(T) cast(void*) _object;
  }

  bool isUndefined() const pure nothrow @nogc { return kind == ValueKind.undefined; }
  bool isNone() const pure nothrow @nogc { return kind == ValueKind.none; }
  bool isText() const pure nothrow @nogc { return kind == ValueKind.text; }

  /// Integers that fit into 64 bit, including booleans
  bool isInteger() const pure nothrow @nogc {
    return kind == ValueKind.integer || kind == ValueKind.boolean;
  }

  bool isNumber() const pure nothrow @nogc {
    return kind >= ValueKind.boolean && kind <= ValueKind.bigInteger;
  }

  /// Same object? Numbers are compared by value.
  bool isSame(Value other) pure nothrow @nogc {
    if (kind != other.kind) {
      return false;
    }
    return _object !is null || other._object !is null ? _object is other._object : _integer == other._integer;
  }
}
