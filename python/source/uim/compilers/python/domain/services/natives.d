module uim.compilers.python.domain.services.natives;

import std.conv : to;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Arguments of a call to a native function. Functions must copy `values` to keep them.
struct Arguments {
  string name;     /// Function name for messages
  Value self;      /// Receiver of a method
  Value[] values;  /// Positional arguments, followed by the named ones
  string[] names;  /// Names of the last arguments

  size_t count() const {
    return values.length - names.length;
  }

  /// Positional argument, or a default value if there are fewer
  Value get(size_t index, Value fallback = Value.none) {
    return index < count ? values[index] : fallback;
  }

  Value opIndex(size_t index) {
    return values[index];
  }

  Value[] positional() {
    return values[0 .. count];
  }

  /// Check the number of positional arguments and the names of the others.
  void expect(size_t minimum, size_t maximum, scope const string[] allowed...) {
    if (count < minimum || count > maximum) {
      const expected = minimum == maximum ? minimum.to!string
        : count < minimum ? "at least " ~ minimum.to!string : "at most " ~ maximum.to!string;
      throw typeError(name ~ "() takes " ~ expected ~ " argument(s) (" ~ count.to!string ~ " given)");
    }
    foreach (given; names) {
      bool isKnown;
      foreach (known; allowed) {
        isKnown = isKnown || given == known;
      }
      if (!isKnown) {
        throw typeError(name ~ "() got an unexpected keyword argument '" ~ given ~ "'");
      }
    }
  }

  /// Named argument, or a default value
  Value named(string name, Value fallback = Value.none) {
    foreach (i, given; names) {
      if (given == name) {
        return values[count + i];
      }
    }
    return fallback;
  }

  /// Argument that can be given by position or by name
  Value either(size_t index, string name, Value fallback = Value.none) {
    return index < count ? values[index] : named(name, fallback);
  }
}

alias NativeFunction = Value function(VirtualMachine machine, Arguments arguments) @safe;

/// Function or method written in D.
final class NativeObject : HeapObject {
  string name;
  NativeFunction implementation;
  ClassObject receiver; /// Type of the first argument of a method, null for functions

  this(string name, NativeFunction implementation, ClassObject receiver = null) {
    this.name = name;
    this.implementation = implementation;
    this.receiver = receiver;
  }

  override ValueKind kind() const { return ValueKind.native; }
}
