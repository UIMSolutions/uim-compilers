module uim.compilers.basic.domain.types.value;

@safe:

/// Runtime value. The compiler knows the type statically, so no tag is stored.
struct Value {
  double number = 0;
  string text;

  this(double number) pure nothrow @nogc {
    this.number = number;
  }

  this(string text) pure nothrow @nogc {
    this.text = text;
  }
}

/// Array storage, shared by reference between procedures.
final class ArrayValue {
  int[] lower;
  int[] extent;
  Value[] cells;

  bool isAllocated() const pure nothrow @nogc {
    return extent.length > 0;
  }
}
