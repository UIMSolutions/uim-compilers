module uim.compilers.fortran.domain.types.value;

@safe:

/// Runtime value. The compiler knows the type statically, so no tag is stored.
struct Value {
  union {
    long integer = 0; /// Also LOGICAL: 0 or 1
    double real_;
  }
  string text;

  static Value of(long value) pure nothrow @nogc {
    Value result;
    result.integer = value;
    return result;
  }

  static Value of(double value) pure nothrow @nogc {
    Value result;
    result.real_ = value;
    return result;
  }

  static Value of(bool value) pure nothrow @nogc {
    return of(value ? 1L : 0L);
  }

  static Value of(string value) pure nothrow @nogc {
    Value result;
    result.text = value;
    return result;
  }
}

/// Array with its bounds. Views of dummy arguments share the cells of the actual array.
final class ArrayValue {
  long[] lower;
  long[] extent;
  Value[] cells;       /// The first dimension varies fastest
  bool isAllocated;
  bool isOwner;        /// The cells count as memory of this array
  int textLength = -1; /// Characters of every element, -1 if not CHARACTER

  bool hasShapeOf(const ArrayValue other) const pure nothrow @nogc {
    return extent == other.extent;
  }
}
