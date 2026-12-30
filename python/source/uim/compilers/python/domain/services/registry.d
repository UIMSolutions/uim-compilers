module uim.compilers.python.domain.services.registry;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.types;

@safe:

/// Name and base class of every exception, base classes first
private static immutable string[2][] exceptionNames = [
  ["BaseException", "object"], ["Exception", "BaseException"], ["GeneratorExit", "BaseException"],
  ["KeyboardInterrupt", "BaseException"], ["SystemExit", "BaseException"], ["ArithmeticError", "Exception"],
  ["FloatingPointError", "ArithmeticError"], ["OverflowError", "ArithmeticError"],
  ["ZeroDivisionError", "ArithmeticError"], ["AssertionError", "Exception"], ["AttributeError", "Exception"],
  ["EOFError", "Exception"], ["ImportError", "Exception"], ["ModuleNotFoundError", "ImportError"],
  ["LookupError", "Exception"], ["IndexError", "LookupError"], ["KeyError", "LookupError"],
  ["MemoryError", "Exception"], ["NameError", "Exception"], ["UnboundLocalError", "NameError"],
  ["OSError", "Exception"], ["FileNotFoundError", "OSError"], ["PermissionError", "OSError"],
  ["TimeoutError", "OSError"], ["RuntimeError", "Exception"], ["NotImplementedError", "RuntimeError"],
  ["RecursionError", "RuntimeError"], ["StopIteration", "Exception"], ["SyntaxError", "Exception"],
  ["TypeError", "Exception"], ["ValueError", "Exception"], ["UnicodeError", "ValueError"],
  ["Warning", "Exception"], ["DeprecationWarning", "Warning"], ["UserWarning", "Warning"]
];

private static immutable string[] typeNames = [
  "NoneType", "NotImplementedType", "ellipsis", "int", "float", "str", "tuple", "list", "dict", "set", "frozenset",
  "range", "slice", "dict_keys", "dict_values", "dict_items", "iterator", "generator", "function",
  "builtin_function_or_method", "method", "type", "module", "property", "staticmethod", "classmethod", "super"
];

// Built-in classes never change, so all machines of a thread share them.
private ClassObject[string] _classes;

/// Class of a built-in type or exception. The name has to exist.
ClassObject builtinClass(string name) {
  if (_classes.length == 0) {
    createClasses();
  }
  return _classes[name];
}

/// Built-in types that programs can use by their name
ClassObject findPublicClass(string name) {
  switch (name) {
    case "object", "type", "int", "float", "bool", "str", "tuple", "list", "dict", "set", "frozenset", "range",
        "slice", "property", "staticmethod", "classmethod", "super":
      return builtinClass(name);
    default:
      foreach (entry; exceptionNames) {
        if (entry[0] == name) {
          return builtinClass(name);
        }
      }
      return null;
  }
}

/// Class of any value
ClassObject classOf(Value value) {
  final switch (value.kind) with (ValueKind) {
    case undefined, none: return builtinClass("NoneType");
    case notImplemented: return builtinClass("NotImplementedType");
    case ellipsis: return builtinClass("ellipsis");
    case boolean: return builtinClass("bool");
    case integer, bigInteger: return builtinClass("int");
    case floating: return builtinClass("float");
    case text: return builtinClass("str");
    case tuple: return builtinClass("tuple");
    case list: return builtinClass("list");
    case dictionary: return builtinClass("dict");
    case set: return builtinClass("set");
    case frozenSet: return builtinClass("frozenset");
    case range: return builtinClass("range");
    case slice: return builtinClass("slice");
    case view:
      final switch (value.as!ViewObject.mode) {
        case ViewMode.keys: return builtinClass("dict_keys");
        case ViewMode.values: return builtinClass("dict_values");
        case ViewMode.items: return builtinClass("dict_items");
      }
    case iterator: return builtinClass(value.as!IteratorObject.typeName);
    case function_: return builtinClass("function");
    case native: return builtinClass("builtin_function_or_method");
    case method: return builtinClass("method");
    case class_: return builtinClass("type");
    case instance: return value.as!InstanceObject.type;
    case module_: return builtinClass("module");
    case property: return builtinClass("property");
    case staticMethod: return builtinClass("staticmethod");
    case classMethod: return builtinClass("classmethod");
    case superProxy: return builtinClass("super");
  }
}

string typeName(Value value) {
  return classOf(value).name;
}

/// User-defined part of the special methods of an instance. Undefined for other values.
Value findSpecial(Value value, string name) {
  if (value.kind != ValueKind.instance) {
    return Value.init;
  }
  auto found = value.as!InstanceObject.type.lookup(name);
  return found.kind == ValueKind.native ? Value.init : found;
}

private void createClasses() {
  import uim.compilers.python.domain.services.builtins : constructorOf, defaultMethods;

  ClassObject create(string name, ClassObject base) {
    auto result = new ClassObject;
    result.name = name;
    result.isBuiltin = true;
    if (base !is null) {
      result.bases = [base];
      result.order = result ~ base.order;
    } else {
      result.order = [result];
    }
    _classes[name] = result;
    return result;
  }

  auto root = create("object", null);
  foreach (name; typeNames) {
    create(name, root);
  }
  create("bool", _classes["int"]);
  foreach (entry; exceptionNames) {
    create(entry[0], _classes[entry[1]]);
  }
  foreach (name, type; _classes) {
    type.constructor = constructorOf(name);
  }
  root.attributes = defaultMethods(false);
  _classes["BaseException"].attributes = defaultMethods(true);
}
