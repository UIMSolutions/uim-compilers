module uim.compilers.python.domain.services.conversions;

import std.array : Appender;
import std.format : format;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

bool truthOf(VirtualMachine machine, Value value) {
  switch (value.kind) with (ValueKind) {
    case none: return false;
    case boolean, integer: return value.integer != 0;
    case floating: return value.floating != 0;
    case text: return value.as!TextObject.text.length > 0;
    case list, tuple, dictionary, set, frozenSet, view, range: return machine.lengthOf(value) > 0;
    case instance:
      auto special = findSpecial(value, "__bool__");
      if (!special.isUndefined) {
        auto result = machine.callSpecial(value, special);
        if (result.kind != boolean) {
          throw typeError("__bool__ should return bool, returned " ~ typeName(result));
        }
        return result.integer != 0;
      }
      return findSpecial(value, "__len__").isUndefined || machine.lengthOf(value) > 0;
    default: return true;
  }
}

/// str(value)
string toText(VirtualMachine machine, Value value) {
  if (value.isText) {
    return value.as!TextObject.text;
  }
  if (value.kind == ValueKind.instance) {
    auto special = findSpecial(value, "__str__");
    if (!special.isUndefined) {
      return machine.expectText(machine.callSpecial(value, special), "__str__");
    }
    if (auto exception = cast(ExceptionObject) value.object) {
      return machine.exceptionText(exception);
    }
  }
  return machine.represent(value);
}

/// Message of an exception
string exceptionText(VirtualMachine machine, ExceptionObject exception) {
  if (exception.arguments.length == 0) {
    return null;
  }
  if (exception.arguments.length == 1) {
    auto argument = exception.arguments[0];
    return machine.nested(() => exception.type.isSubclassOf(builtinClass("KeyError"))
        ? machine.represent(argument) : machine.toText(argument));
  }
  return machine.represent(machine.tuple(exception.arguments));
}

private string expectText(VirtualMachine machine, Value value, string method) {
  if (!value.isText) {
    throw typeError(method ~ " returned non-string (type " ~ typeName(value) ~ ")");
  }
  return value.as!TextObject.text;
}

/// repr(value)
string represent(VirtualMachine machine, Value value) {
  // Most values are simple
  switch (value.kind) {
    case ValueKind.integer: return integerToText(value);
    case ValueKind.floating: return floatToText(value.floating);
    default:
  }
  Appender!string output;
  machine.represent(value, output);
  return output.data;
}

private void represent(VirtualMachine machine, Value value, ref Appender!string output) {
  machine.charge(1);
  switch (value.kind) with (ValueKind) {
    case undefined, none: output ~= "None"; break;
    case notImplemented: output ~= "NotImplemented"; break;
    case ellipsis: output ~= "Ellipsis"; break;
    case boolean: output ~= value.integer ? "True" : "False"; break;
    case integer: output ~= integerToText(value); break;
    case bigInteger:
      const length = value.as!BigIntegerObject.value.ulongLength;
      machine.charge(length * length / 16);
      output ~= integerToText(value);
      break;
    case floating: output ~= floatToText(value.floating); break;
    case text:
      const content = value.as!TextObject.text;
      machine.charge(content.length / 16);
      output ~= quote(content);
      break;
    case list: machine.representItems(value, "[", "]", output); break;
    case tuple:
      machine.representItems(value, "(", value.as!TupleObject.items.length == 1 ? ",)" : ")", output);
      break;
    case dictionary: machine.representTable(value, value.as!TableObject, ViewMode.items, "{", "}", output); break;
    case set:
      if (value.as!SetObject.table.count == 0) {
        output ~= "set()";
      } else {
        machine.representTable(value, value.as!TableObject, ViewMode.keys, "{", "}", output);
      }
      break;
    case frozenSet:
      if (value.as!SetObject.table.count == 0) {
        output ~= "frozenset()";
      } else {
        machine.representTable(value, value.as!TableObject, ViewMode.keys, "frozenset({", "})", output);
      }
      break;
    case view: machine.representView(value, output); break;
    case range:
      const range_ = value.as!RangeObject;
      output ~= format("range(%s, %s", range_.start, range_.stop);
      output ~= range_.step == 1 ? ")" : format(", %s)", range_.step);
      break;
    case slice:
      auto bounds = value.as!SliceObject;
      output ~= "slice";
      machine.represent(machine.tuple([bounds.start, bounds.stop, bounds.step]), output);
      break;
    case function_: output ~= format("<function %s>", value.as!FunctionObject.name); break;
    case native: output ~= format("<built-in function %s>", value.as!NativeObject.name); break;
    case method:
      output ~= "<bound method ";
      auto callee = value.as!MethodObject.callee;
      output ~= callee.kind == function_ ? callee.as!FunctionObject.name : callee.kind == native
        ? callee.as!NativeObject.name : typeName(callee);
      output ~= ">";
      break;
    case class_:
      auto type = value.as!ClassObject;
      output ~= type.isBuiltin ? format("<class '%s'>", type.name) : format("<class '__main__.%s'>", type.name);
      break;
    case module_: output ~= format("<module '%s'>", value.as!ModuleObject.name); break;
    case instance:
      auto special = findSpecial(value, "__repr__");
      if (!special.isUndefined) {
        output ~= machine.expectText(machine.callSpecial(value, special), "__repr__");
      } else {
        machine.representDefault(value, output);
      }
      break;
    default:
      output ~= format("<%s object at 0x%x>", typeName(value), machine.identityOf(value.object));
  }
  machine.checkTextSize(output.data.length);
}

/// Text of an instance without __repr__
string representDefault(VirtualMachine machine, Value value) {
  Appender!string output;
  machine.representDefault(value, output);
  return output.data;
}

private void representDefault(VirtualMachine machine, Value value, ref Appender!string output) {
  if (auto exception = cast(ExceptionObject) value.object) {
    output ~= exception.type.name;
    if (exception.arguments.length == 0) {
      output ~= "()";
    } else {
      auto arguments = Value(new TupleObject(exception.arguments));
      machine.representItems(arguments, "(", ")", output);
    }
    return;
  }
  output ~= format("<__main__.%s object at 0x%x>", typeName(value), machine.identityOf(value.object));
}

/// Call the action unless the container already is being printed.
private void guardCycle(VirtualMachine machine, Value value, string placeholder, ref Appender!string output,
  scope void delegate() @safe action) {
  foreach (outer; machine.printing) {
    if (outer is value.object) {
      output ~= placeholder;
      return;
    }
  }
  machine.printing ~= value.object;
  scope (exit) machine.printing = machine.printing[0 .. $ - 1];
  machine.nested(() { action(); return true; });
}

private void representItems(VirtualMachine machine, Value value, string open, string close, ref Appender!string output) {
  machine.guardCycle(value, open ~ "..." ~ close, output, {
    auto sequence = value.as!SequenceObject;
    output ~= open;
    for (size_t i = 0; i < sequence.items.length; i++) {
      if (i > 0) {
        output ~= ", ";
      }
      machine.represent(sequence.items[i], output);
    }
    output ~= close;
  });
}

private void representTable(VirtualMachine machine, Value value, TableObject container, ViewMode mode, string open,
  string close, ref Appender!string output) {
  machine.guardCycle(value, open ~ "..." ~ close, output, {
    output ~= open;
    bool isFirst = true;
    foreach (entry; container.table.entries) {
      if (entry.key.isUndefined) {
        continue;
      }
      if (!isFirst) {
        output ~= ", ";
      }
      isFirst = false;
      machine.represent(entry.key, output);
      if (mode == ViewMode.items) {
        output ~= ": ";
        machine.represent(entry.value, output);
      }
    }
    output ~= close;
  });
}

private void representView(VirtualMachine machine, Value value, ref Appender!string output) {
  import uim.compilers.python.domain.services.iterators : collect;

  output ~= typeName(value) ~ "(";
  machine.guardCycle(value, "...", output, {
    machine.represent(machine.list(machine.collect(value)), output);
  });
  output ~= ")";
}

/// String literal that produces the given text
string quote(string content) {
  import std.string : indexOf;
  import std.uni : isGraphical;

  const mark = content.indexOf('\'') >= 0 && content.indexOf('"') < 0 ? '"' : '\'';
  Appender!string output;
  output ~= mark;
  foreach (dchar symbol; content) {
    switch (symbol) {
      case '\\': output ~= "\\\\"; break;
      case '\n': output ~= "\\n"; break;
      case '\r': output ~= "\\r"; break;
      case '\t': output ~= "\\t"; break;
      default:
        if (symbol == mark) {
          output ~= '\\';
          output ~= symbol;
        } else if (symbol < 0x20 || symbol == 0x7F) {
          output ~= format("\\x%02x", uint(symbol));
        } else if (symbol < 0x7F || (symbol.isGraphical && symbol != 0xA0 && symbol != 0x3000 && !(symbol >= 0x2000 && symbol <= 0x200A))) {
          output ~= symbol;
        } else {
          output ~= escape(symbol);
        }
    }
  }
  output ~= mark;
  return output.data;
}

private string escape(dchar symbol) {
  return symbol < 0x100 ? format("\\x%02x", uint(symbol)) : symbol < 0x10000 ? format("\\u%04x", uint(symbol))
    : format("\\U%08x", uint(symbol));
}

/// ascii(value) works on the result of repr()
string escapeNonAscii(string content) {
  Appender!string output;
  foreach (dchar symbol; content) {
    if (symbol < 0x80) {
      output ~= symbol;
    } else {
      output ~= escape(symbol);
    }
  }
  return output.data;
}

unittest {
  assert(quote("it's") == `"it's"` && quote(`'"`) == `'\'"'` && quote("a\n\x01ä") == `'a\n\x01ä'`);
}
