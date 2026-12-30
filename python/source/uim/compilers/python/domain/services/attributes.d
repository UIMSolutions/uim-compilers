module uim.compilers.python.domain.services.attributes;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.methods;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts : setItem;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Attribute of any value, undefined if it does not exist.
Value findAttribute(VirtualMachine machine, Value object, string name) {
  Value receiver;
  auto found = machine.findMethod(object, name, receiver);
  if (found.isUndefined || receiver.isUndefined) {
    return found;
  }
  machine.allocate(4);
  return Value(new MethodObject(receiver, found));
}

/// Like findAttribute, but functions are returned together with their first argument.
Value findMethod(VirtualMachine machine, Value object, string name, out Value receiver) {
  switch (object.kind) with (ValueKind) {
    case instance:
      auto self = object.as!InstanceObject;
      auto shared_ = self.type.lookup(name);
      if (shared_.kind == ValueKind.property) {
        return machine.readProperty(shared_.as!PropertyObject, object, name);
      }
      if (auto own = name in self.attributes) {
        return *own;
      }
      if (!shared_.isUndefined) {
        return bind(shared_, object, self.type, receiver);
      }
      if (name == "__class__") {
        return Value(self.type);
      }
      if (name == "__dict__") {
        auto result = new DictionaryObject;
        machine.allocate(4);
        foreach (attribute, value; self.attributes) {
          machine.setItem(result, machine.text(attribute), value);
        }
        return Value(result);
      }
      if (auto exception = cast(ExceptionObject) self) {
        switch (name) {
          case "args": return machine.tuple(exception.arguments.dup);
          case "__cause__": return exception.cause;
          case "value": return exception.arguments.length ? exception.arguments[0] : Value.none;
          case "code": return exception.arguments.length ? exception.arguments[0] : Value.none;
          default:
        }
      }
      auto fallback = self.type.lookup("__getattr__");
      return fallback.isUndefined ? Value.init : machine.callSpecial(object, fallback, machine.text(name));
    case class_:
      auto type = object.as!ClassObject;
      auto found = type.lookup(name);
      if (!found.isUndefined) {
        if (found.kind == classMethod) {
          receiver = object;
          return found.as!WrapperObject.callee;
        }
        return found.kind == staticMethod ? found.as!WrapperObject.callee : found;
      }
      switch (name) {
        case "__name__", "__qualname__": return machine.text(type.name);
        case "__bases__":
          Value[] bases;
          foreach (base; type.bases) {
            bases ~= Value(base);
          }
          return machine.tuple(bases);
        case "__mro__":
          Value[] order;
          foreach (base; type.order) {
            order ~= Value(base);
          }
          return machine.tuple(order);
        case "__dict__": return machine.copyAttributes(type.attributes);
        case "__class__": return Value(builtinClass("type"));
        default: return type.isBuiltin ? machine.findTypeMethod(type, name) : Value.init;
      }
    case superProxy:
      auto proxy = object.as!SuperObject;
      auto type = proxy.receiver.kind == class_ ? proxy.receiver.as!ClassObject : classOf(proxy.receiver);
      bool isBehind;
      foreach (candidate; type.order) {
        if (isBehind) {
          if (auto found = name in candidate.attributes) {
            if (found.kind == ValueKind.property) {
              return machine.readProperty(found.as!PropertyObject, proxy.receiver, name);
            }
            if (proxy.receiver.kind == class_ && found.kind == function_) {
              return *found;
            }
            return bind(*found, proxy.receiver, type, receiver);
          }
        }
        isBehind = isBehind || candidate is proxy.owner;
      }
      return Value.init;
    case module_:
      if (auto found = name in object.as!ModuleObject.attributes) {
        return *found;
      }
      return name == "__name__" ? machine.text(object.as!ModuleObject.name) : Value.init;
    case function_:
      auto target = object.as!FunctionObject;
      if (auto found = name in target.attributes) {
        return *found;
      }
      return name == "__name__" || name == "__qualname__" ? machine.text(target.name) : name == "__doc__" ? Value.none : Value.init;
    case method:
      auto target = object.as!MethodObject;
      return name == "__self__" ? target.receiver : machine.findAttribute(target.callee, name);
    case native:
      return name == "__name__" ? machine.text(object.as!NativeObject.name) : Value.init;
    case slice:
      auto bounds = object.as!SliceObject;
      return name == "start" ? bounds.start : name == "stop" ? bounds.stop : name == "step" ? bounds.step : Value.init;
    case property:
      return machine.findPropertyDecorator(object, name, receiver);
    default:
      if (name == "__class__") {
        return Value(classOf(object));
      }
      auto found = machine.findNativeMethod(object.kind, classOf(object), name);
      if (!found.isUndefined) {
        receiver = object;
      }
      return found;
  }
}

/// Turn an attribute of a class into the attribute of an instance.
private Value bind(Value attribute, Value object, ClassObject type, out Value receiver) {
  switch (attribute.kind) with (ValueKind) {
    case function_:
      receiver = object;
      return attribute;
    case native:
      if (attribute.as!NativeObject.receiver !is null) {
        receiver = object;
      }
      return attribute;
    case classMethod:
      receiver = Value(type);
      return attribute.as!WrapperObject.callee;
    case staticMethod: return attribute.as!WrapperObject.callee;
    default: return attribute;
  }
}

private Value readProperty(VirtualMachine machine, PropertyObject property, Value object, string name) {
  if (property.getter.isNone) {
    throw attributeError("property '" ~ name ~ "' has no getter");
  }
  return machine.call(property.getter, [object]);
}

/// Methods of the built-in types, cached because most calls repeat
private Value findNativeMethod(VirtualMachine machine, ValueKind kind, ClassObject type, string name) {
  if (auto known = name in machine.methodCache[kind]) {
    return *known;
  }
  auto implementation = methodOf(kind, name);
  if (implementation is null) {
    return Value.init;
  }
  return machine.methodCache[kind][name] = Value(new NativeObject(name, implementation, type));
}

/// Methods used as plain functions, such as `str.upper`
private Value findTypeMethod(VirtualMachine machine, ClassObject type, string name) {
  switch (type.name) with (ValueKind) {
    case "str": return machine.findNativeMethod(text, type, name);
    case "list": return machine.findNativeMethod(list, type, name);
    case "tuple": return machine.findNativeMethod(tuple, type, name);
    case "dict":
      if (name == "fromkeys") {
        return Value(new NativeObject(name, &createFromKeys));
      }
      return machine.findNativeMethod(dictionary, type, name);
    case "set": return machine.findNativeMethod(set, type, name);
    case "frozenset": return machine.findNativeMethod(frozenSet, type, name);
    case "int": return machine.findNativeMethod(integer, type, name);
    case "float": return machine.findNativeMethod(floating, type, name);
    default: return Value.init;
  }
}

private Value findPropertyDecorator(VirtualMachine machine, Value object, string name, out Value receiver) {
  auto self = object.as!PropertyObject;
  switch (name) {
    case "fget": return self.getter;
    case "fset": return self.setter;
    case "fdel": return self.deleter;
    default:
      auto found = machine.findNativeMethod(ValueKind.property, classOf(object), name);
      if (!found.isUndefined) {
        receiver = object;
      }
      return found;
  }
}

private Value copyAttributes(VirtualMachine machine, Value[string] attributes) {
  import std.algorithm : sort;

  auto result = new DictionaryObject;
  machine.allocate(4);
  foreach (name; attributes.keys.sort) {
    machine.setItem(result, machine.text(name), attributes[name]);
  }
  return Value(result);
}

RaisedException missingAttribute(Value object, string name) {
  if (object.kind == ValueKind.class_) {
    return attributeError("type object '" ~ object.as!ClassObject.name ~ "' has no attribute '" ~ name ~ "'");
  }
  if (object.kind == ValueKind.module_) {
    return attributeError("module '" ~ object.as!ModuleObject.name ~ "' has no attribute '" ~ name ~ "'");
  }
  return attributeError("'" ~ typeName(object) ~ "' object has no attribute '" ~ name ~ "'");
}

void setAttribute(VirtualMachine machine, Value object, string name, Value value) {
  machine.allocate(4);
  switch (object.kind) with (ValueKind) {
    case instance:
      auto self = object.as!InstanceObject;
      auto shared_ = self.type.lookup(name);
      if (shared_.kind == ValueKind.property) {
        auto setter = shared_.as!PropertyObject.setter;
        if (setter.isNone) {
          throw attributeError("property '" ~ name ~ "' of '" ~ self.type.name ~ "' object has no setter");
        }
        machine.call(setter, [object, value]);
        return;
      }
      auto hook = self.type.lookup("__setattr__");
      if (hook.kind == function_ && !machine.isInside(hook, object)) {
        machine.callSpecial(object, hook, machine.text(name), value);
        return;
      }
      if (name == "__class__" || name == "__dict__") {
        throw attributeError("'" ~ name ~ "' cannot be changed");
      }
      self.attributes[name] = value;
      return;
    case class_:
      auto type = object.as!ClassObject;
      if (type.isBuiltin) {
        throw typeError("cannot set '" ~ name ~ "' attribute of immutable type '" ~ type.name ~ "'");
      }
      type.attributes[name] = value;
      return;
    case function_:
      if (name == "__name__" && value.isText) {
        object.as!FunctionObject.name = value.as!TextObject.text;
      } else {
        object.as!FunctionObject.attributes[name] = value;
      }
      return;
    default:
      throw attributeError("'" ~ typeName(object) ~ "' object has no attribute '" ~ name ~ "'");
  }
}

/// Assignments inside of __setattr__ go directly to the object.
private bool isInside(VirtualMachine machine, Value hook, Value object) {
  auto frame = machine.callerFrame;
  return frame !is null && frame.callee is hook.as!FunctionObject;
}

void deleteAttribute(VirtualMachine machine, Value object, string name) {
  if (object.kind == ValueKind.instance) {
    auto self = object.as!InstanceObject;
    auto shared_ = self.type.lookup(name);
    if (shared_.kind == ValueKind.property && !shared_.as!PropertyObject.deleter.isNone) {
      machine.call(shared_.as!PropertyObject.deleter, [object]);
      return;
    }
    if (self.attributes.remove(name)) {
      return;
    }
  } else if (object.kind == ValueKind.class_ && !object.as!ClassObject.isBuiltin) {
    if (object.as!ClassObject.attributes.remove(name)) {
      return;
    }
  } else if (object.kind == ValueKind.function_ && object.as!FunctionObject.attributes.remove(name)) {
    return;
  }
  throw missingAttribute(object, name);
}

/// Create an empty class with its method resolution order.
ClassObject createClass(VirtualMachine machine, string name, Value[] bases) {
  auto result = new ClassObject;
  result.name = name;
  auto exception = builtinClass("BaseException");
  foreach (base; bases) {
    if (base.kind != ValueKind.class_) {
      throw typeError("bases must be types, not '" ~ typeName(base) ~ "'");
    }
    auto type = base.as!ClassObject;
    if (type.isBuiltin && type.name != "object" && !type.isSubclassOf(exception)) {
      throw typeError("classes cannot be derived from the built-in type '" ~ type.name ~ "'");
    }
    result.bases ~= type;
  }
  if (result.bases.length == 0) {
    result.bases = [builtinClass("object")];
  }

  if (result.bases.length == 1) {
    result.order = result ~ result.bases[0].order;
    return result;
  }

  // C3 linearization: merge the orders of the bases without changing any of them
  ClassObject[][] remaining;
  size_t total;
  foreach (base; result.bases) {
    remaining ~= base.order;
    total += base.order.length;
  }
  remaining ~= result.bases;
  machine.charge(total * result.bases.length);
  result.order = [result];
  while (true) {
    bool isDone = true;
    ClassObject next;
    foreach (candidates; remaining) {
      if (candidates.length == 0) {
        continue;
      }
      isDone = false;
      bool isBlocked;
      foreach (others; remaining) {
        foreach (i, other; others) {
          isBlocked = isBlocked || (i > 0 && other is candidates[0]);
        }
      }
      if (!isBlocked) {
        next = candidates[0];
        break;
      }
    }
    if (isDone) {
      return result;
    }
    if (next is null) {
      throw typeError("Cannot create a consistent method resolution order (MRO) for the bases of '" ~ name ~ "'");
    }
    result.order ~= next;
    machine.charge(remaining.length);
    foreach (ref candidates; remaining) {
      if (candidates.length && candidates[0] is next) {
        candidates = candidates[1 .. $];
      }
    }
  }
}
