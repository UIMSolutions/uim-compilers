/// Mapping between the types of D and Java.
module uim.compilers.java.domain.services.dconversion;

import std.conv : ConvException, to;
import std.meta : staticIndexOf;
import std.traits;
import uim.compilers.java.domain.exceptions;
import uim.compilers.java.domain.services.texts;
import uim.compilers.java.domain.services.virtualmachine;
import uim.compilers.java.domain.types;

@safe:

package enum isText(T) = is(T : const(char)[]) || is(T : const(wchar)[]) || is(T : const(dchar)[]);

/// Classes and structs can be used after they were added to the library.
package enum isTarget(T) = (is(T == class) || is(T == struct)) && !is(T : Throwable) && __traits(compiles, { Unqual!T x; });

package template isSupported(T) {
  static if (is(T == enum) || isText!T) {
    enum isSupported = !isStaticArray!T;
  } else static if (is(T == E[], E) || is(T == E[n], E, size_t n)) {
    enum isSupported = isSupported!E && !isTarget!E;
  } else {
    enum isSupported = isTarget!T || staticIndexOf!(Unqual!T, bool, byte, ubyte, short, ushort, int, uint, long, ulong,
      float, double, real, char, wchar, dchar) >= 0;
  }
}

/**
 * Java type for a D type. Every value of the D type fits into it.
 *
 * Params:
 *   nameOf = finds the Java class of a D class or struct
 */
package string javaType(T)(string delegate(TypeInfo) @safe nameOf) {
  alias U = Unqual!T;
  static if (is(U == enum) || isText!U) {
    return "String";
  } else static if (is(U == E[], E) || is(U == E[n], E, size_t n)) {
    // Bytes keep their bits, as usual in Java
    static if (is(Unqual!E == ubyte)) {
      return "byte[]";
    } else {
      return javaType!E(nameOf) ~ "[]";
    }
  } else static if (isTarget!U) {
    return nameOf(typeid(U));
  } else static if (is(U == bool)) {
    return "boolean";
  } else static if (is(U == byte)) {
    return "byte";
  } else static if (is(U == short)) {
    return "short";
  } else static if (is(U == ubyte) || is(U == ushort) || is(U == int) || is(U == dchar)) {
    return "int";
  } else static if (is(U == char) || is(U == wchar)) {
    return "char";
  } else static if (is(U == uint) || is(U == long) || is(U == ulong)) {
    return "long";
  } else static if (is(U == float)) {
    return "float";
  } else {
    return "double";
  }
}

/// A D object that belongs to a Java object.
package abstract class DTarget {
  string text();
  bool equals(DTarget other);
  int hash();
}

/// Classes are references, structs are stored here.
package final class DBox(T) : DTarget {
  T value;

  this(T value) @trusted {
    this.value = value;
  }

  override string text() @trusted {
    static if (is(typeof(value.toString()) : string)) {
      return value.toString();
    } else static if (is(typeof(to!string(value)) : string)) {
      return to!string(value);
    } else {
      return T.stringof;
    }
  }

  override bool equals(DTarget other) @trusted {
    auto box = cast(DBox) other;
    if (box is null) {
      return false;
    }
    static if (__traits(compiles, value == box.value ? 1 : 0)) {
      return value == box.value;
    } else {
      return box is this;
    }
  }

  override int hash() @trusted {
    static if (__traits(compiles, hashOf(value))) {
      const result = hashOf(value);
      return cast(int) (result ^ (result >>> 32));
    } else {
      return 0;
    }
  }
}

/// Instance of a Java class that stands for a D class or struct.
package final class DInstance : HeapObject {
  DTarget target;

  this(RuntimeClass type) {
    super(type, type.fieldCount);
  }
}

/// The D object of `this` or of an argument.
package DBox!T boxOf(T)(VirtualMachine machine, Value value) {
  auto instance = cast(DInstance) value.object;
  auto box = instance is null ? null : cast(DBox!T) instance.target;
  if (box is null) {
    throw machine.raised("NullPointerException", "D code needs an instance of " ~ T.stringof);
  }
  return box;
}

/// Convert an argument. Reports values that do not fit as exceptions of the program.
package Unqual!T toD(T)(VirtualMachine machine, Value value) {
  alias U = Unqual!T;
  static if (is(U == enum)) {
    const name = textOf(machine, value).toUtf8;
    foreach (i, member; EnumMembers!U) {
      if (name == __traits(identifier, EnumMembers!U[i])) {
        return member;
      }
    }
    throw machine.raised("IllegalArgumentException", "'" ~ name ~ "' is not a member of " ~ U.stringof);
  } else static if (isText!U) {
    auto text = textOf(machine, value);
    machine.charge(text.length / 4);
    static if (is(Unqual!(typeof(U.init[0])) == wchar)) {
      return text.to!U;
    } else {
      return text.toUtf8.to!U;
    }
  } else static if (is(U == E[], E) || is(U == E[n], E, size_t n)) {
    if (value.object is null) {
      throw machine.raised("NullPointerException", "D code needs an array");
    }
    auto slots = value.object.slots;
    static if (isStaticArray!U) {
      if (slots.length != U.length) {
        throw machine.raised("IllegalArgumentException", "D code needs an array of " ~ U.length.to!string ~ " elements");
      }
    }
    machine.charge(slots.length);
    auto result = new Unqual!E[slots.length];
    foreach (i, slot; slots) {
      static if (is(Unqual!E == ubyte)) {
        result[i] = cast(ubyte) slot.integer;
      } else {
        result[i] = toD!E(machine, slot);
      }
    }
    static if (isStaticArray!U) {
      U copy = result[0 .. U.length];
      return copy;
    } else {
      return (() @trusted => cast(U) result)();
    }
  } else static if (is(U == class)) {
    // D code seldom expects null, and using it would end the whole process
    return boxOf!U(machine, value).value;
  } else static if (is(U == struct)) {
    return (() @trusted => boxOf!U(machine, value).value)();
  } else static if (isFloatingPoint!U) {
    return cast(U) value.floating;
  } else static if (is(U == bool)) {
    return value.integer != 0;
  } else {
    // Only unsigned numbers and characters can have a smaller range than their Java type
    enum maximum = is(U == ulong) ? long.max : is(U == char) ? 0x7f : cast(long) U.max;
    if (value.integer < cast(long) U.min && !is(U == ulong) || is(U == ulong) && value.integer < 0 || value.integer > maximum) {
      throw machine.raised("IllegalArgumentException", value.integer.to!string ~ " does not fit to the D type " ~ U.stringof);
    }
    return cast(U) value.integer;
  }
}

/**
 * Convert a result.
 *
 * Params:
 *   prototype = object of the same Java type, which the generated code passes for arrays and D objects
 */
package Value toJava(T)(VirtualMachine machine, auto ref T value, Value prototype) {
  alias U = Unqual!T;
  static if (is(U == enum)) {
    foreach (i, member; EnumMembers!U) {
      if (value == member) {
        return machine.text(__traits(identifier, EnumMembers!U[i]).to!wstring);
      }
    }
    // Combinations of flags have no name
    return machine.text(toText(machine, value));
  } else static if (isText!U) {
    machine.checkTextLength(value.length / 4);
    machine.charge(value.length / 4);
    return machine.text(toText(machine, value));
  } else static if (is(U == E[], E) || is(U == E[n], E, size_t n)) {
    machine.charge(value.length);
    auto type = prototype.object.type;
    auto result = machine.newArray(type, value.length);
    Value inner;
    if (type.element >= 0 && machine.classNumber(type.element).isArray) {
      inner = Value.of(new HeapObject(machine.classNumber(type.element), 0));
    }
    foreach (i, ref item; value) {
      static if (is(Unqual!E == ubyte)) {
        result.object.slots[i] = Value.of(cast(long) cast(byte) item);
      } else {
        result.object.slots[i] = toJava(machine, item, inner);
      }
    }
    return result;
  } else static if (isTarget!U) {
    static if (is(U == class)) {
      if (value is null) {
        return Value.init;
      }
    }
    attach(prototype, (() @trusted => cast(U) value)());
    return prototype;
  } else static if (isFloatingPoint!U) {
    return Value.of(cast(double) value);
  } else {
    static if (is(U == ulong)) {
      if (value > long.max) {
        throw machine.raised("ArithmeticException", "The result " ~ value.to!string ~ " of D code does not fit to long");
      }
    }
    return Value.of(cast(long) value);
  }
}

package void attach(T)(Value object, T value) {
  auto instance = cast(DInstance) object.object;
  assert(instance !is null);
  instance.target = new DBox!T(value);
}

/// D code can return text that is not valid.
private wstring toText(T)(VirtualMachine machine, T value) {
  import std.utf : UTFException;

  try {
    return value.to!wstring;
  } catch (UTFException error) {
    throw machine.raised("DException", "D code returned invalid text: " ~ error.msg);
  }
}

private wstring textOf(VirtualMachine machine, Value value) {
  auto text = cast(TextObject) value.object;
  if (text is null) {
    throw machine.raised("NullPointerException", "D code needs a String");
  }
  return text.text;
}

/// Execute code outside of the control of the virtual machine.
package auto guarded(F)(VirtualMachine machine, scope F action) @trusted {
  machine.charge(20);
  try {
    return action();
  } catch (JavaRuntimeException error) {
    throw error;
  } catch (Exception error) {
    throw machine.raised("DException", error.msg);
  } catch (Error error) {
    // The state of the D code is unknown, so the program must not continue
    throw new JavaRuntimeException("D code failed: " ~ error.msg);
  }
}
