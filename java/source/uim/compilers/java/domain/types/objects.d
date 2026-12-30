module uim.compilers.java.domain.types.objects;

import uim.compilers.java.domain.types.bytecode;

@safe:

/**
 * Number or reference.
 *
 * The compiler knows the types, so the value does not contain any. A confused
 * type could only lead to wrong results, not to invalid memory accesses.
 */
struct Value {
  union {
    long integer;
    double floating;
  }
  HeapObject object;

  static Value of(long value) {
    Value result;
    result.integer = value;
    return result;
  }

  static Value of(double value) {
    Value result;
    result.floating = value;
    return result;
  }

  static Value of(HeapObject value) {
    Value result;
    result.object = value;
    return result;
  }
}

/// Object, array or lambda. Its slots contain the fields or elements.
class HeapObject {
  RuntimeClass type;
  Value[] slots;
  uint mark;     /// Last memory measurement that has reached the object
  int identity;  /// Result of Object.hashCode(), 0 if it was not needed yet

  this(RuntimeClass type, size_t size) {
    this.type = type;
    slots = size ? new Value[size] : null;
  }

  /// Memory in units of one value.
  size_t cells() const {
    return 3 + slots.length;
  }
}

/// Instance of java.lang.String.
final class TextObject : HeapObject {
  wstring text;
  private int _hash;

  this(RuntimeClass type, wstring text) {
    super(type, 0);
    this.text = text;
  }

  override size_t cells() const {
    return 5 + text.length / 8;
  }

  int hash() {
    if (_hash == 0) {
      int result;
      foreach (unit; text) {
        result = result * 31 + unit;
      }
      _hash = result;
    }
    return _hash;
  }
}

/// Instance of Integer, Character and so on.
final class BoxObject : HeapObject {
  Value value;

  this(RuntimeClass type, Value value) {
    super(type, 0);
    this.value = value;
  }

  override size_t cells() const {
    return 4;
  }
}

/// Instance of java.lang.StringBuilder.
final class TextBuilderObject : HeapObject {
  wchar[] buffer;
  size_t length;

  this(RuntimeClass type) {
    super(type, 0);
  }

  override size_t cells() const {
    return 5 + buffer.length / 8;
  }

  const(wchar)[] text() const {
    return buffer[0 .. length];
  }
}

/// Instance of java.lang.Class.
final class ClassObject : HeapObject {
  RuntimeClass represented;

  this(RuntimeClass type, RuntimeClass represented) {
    super(type, 0);
    this.represented = represented;
  }
}
