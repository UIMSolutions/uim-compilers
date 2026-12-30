module uim.compilers.java.domain.services.typesystem;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types;

@safe:

/// Provides the classes that the language itself refers to.
interface IClassSource {
  /// Class of the Java library with resolved supertypes.
  ClassSymbol library(string name);

  /// Resolve the supertypes of a class.
  void completeHeader(ClassSymbol symbol);

  /// Declare the fields and methods of a class.
  void completeMembers(ClassSymbol symbol);
}

/// Relations between static types.
final class TypeSystem {
  /// Expanding class hierarchies could lead to an endless recursion.
  private enum maxNesting = 40;

  private IClassSource _classes;
  private int _nesting;

  this(IClassSource classes) {
    _classes = classes;
  }

  Type object() {
    return Type.of(_classes.library("Object"));
  }

  Type text() {
    return Type.of(_classes.library("String"));
  }

  Type named(string libraryClass, Type[] arguments = null) {
    return Type.of(_classes.library(libraryClass), arguments);
  }

  // Boxing

  static string boxName(TypeKind kind) {
    switch (kind) with (TypeKind) {
      case boolean: return "Boolean";
      case byte_: return "Byte";
      case short_: return "Short";
      case char_: return "Character";
      case int_: return "Integer";
      case long_: return "Long";
      case float_: return "Float";
      case double_: return "Double";
      default: return null;
    }
  }

  /// Reference type for a value of any type.
  Type boxed(Type type) {
    return type.isPrimitive ? named(boxName(type.kind)) : type;
  }

  /// Primitive type of a box, or the type itself.
  Type unboxed(Type type) {
    if (type.isVariable && type.variable.bounds.length) {
      type = type.variable.bounds[0];
    }
    if (!type.isClass || !type.symbol.isLibrary) {
      return type;
    }
    switch (type.symbol.name) {
      case "Boolean": return booleanType;
      case "Byte": return byteType;
      case "Short": return shortType;
      case "Character": return charType;
      case "Integer": return intType;
      case "Long": return longType;
      case "Float": return floatType;
      case "Double": return doubleType;
      default: return type;
    }
  }

  // Substitution

  /// Replace type parameters. Without arguments the type is raw, so they become `any`.
  Type substitute(Type type, TypeVariable[] variables, Type[] arguments) {
    if (variables.length == 0 || type is null) {
      return type;
    }
    switch (type.kind) with (TypeKind) {
      case variable:
        foreach (i, candidate; variables) {
          if (candidate is type.variable) {
            return i < arguments.length && arguments[i] !is null ? arguments[i] : anyType;
          }
        }
        return type;
      case array: {
        auto element = substitute(type.element, variables, arguments);
        if (element is type.element) {
          return type;
        }
        return Type.arrayOf(upperBound(element));
      }
      case wildcard: {
        auto bound = substitute(type.element, variables, arguments);
        if (bound is type.element) {
          return type;
        }
        if (bound.isWildcard) {
          if (bound.isSuper == type.isSuper || bound.element is null) {
            return bound;
          }
          bound = bound.element;
        }
        return Type.wildcard(bound, type.isSuper);
      }
      case class_: {
        Type[] replaced;
        foreach (i, argument; type.arguments) {
          auto item = substitute(argument, variables, arguments);
          if (item !is argument && replaced is null) {
            replaced = type.arguments.dup;
          }
          if (replaced !is null) {
            replaced[i] = item;
          }
        }
        return replaced is null ? type : Type.of(type.symbol, replaced);
      }
      default: return type;
    }
  }

  /// Best known type of a value whose type is a wildcard or was not inferred.
  Type upperBound(Type type) {
    if (type.isWildcard) {
      return type.element is null || type.isSuper ? object : upperBound(type.element);
    }
    return type.isAny ? object : type;
  }

  /// Type that values passed to a parameter need. Nothing fits to `? extends T`.
  Type parameterBound(Type type) {
    if (type.isWildcard) {
      return type.isSuper ? type.element : type.element !is null && type.element.isAny ? anyType : nullType;
    }
    return type;
  }

  /// Type of a member of `owner` when it is accessed through `site`.
  Type memberType(Type type, Type site, ClassSymbol owner) {
    if (type is null || owner.parameters.length == 0) {
      return type;
    }
    auto base = asSuper(site, owner);
    return substitute(type, owner.parameters, base is null ? null : base.arguments);
  }

  // Hierarchy

  Type superclassOf(Type type) {
    _classes.completeHeader(type.symbol);
    return substitute(type.symbol.superclass, type.symbol.parameters, type.arguments);
  }

  Type[] interfacesOf(Type type) {
    _classes.completeHeader(type.symbol);
    Type[] result;
    foreach (item; type.symbol.interfaces) {
      result ~= substitute(item, type.symbol.parameters, type.arguments);
    }
    return result;
  }

  /// The supertype of `type` that is an instantiation of `target`, or null.
  Type asSuper(Type type, ClassSymbol target) {
    if (_nesting > maxNesting) {
      return null;
    }
    _nesting++;
    scope (exit) _nesting--;
    switch (type.kind) with (TypeKind) {
      case class_: {
        if (type.symbol is target) {
          return type;
        }
        _classes.completeHeader(type.symbol);
        if (!type.symbol.isSubclassOf(target)) {
          return target.isLibrary && target.name == "Object" ? object : null;
        }
        if (auto base = superclassOf(type)) {
          if (auto result = asSuper(base, target)) {
            return result;
          }
        }
        foreach (base; interfacesOf(type)) {
          if (auto result = asSuper(base, target)) {
            return result;
          }
        }
        return null;
      }
      case variable:
        foreach (bound; type.variable.bounds) {
          if (auto result = asSuper(bound, target)) {
            return result;
          }
        }
        goto case any;
      case wildcard:
        return asSuper(upperBound(type), target);
      case array, any:
        return target.isLibrary && target.name == "Object" ? object : null;
      default: return null;
    }
  }

  bool isSame(Type x, Type y) {
    if (x is y || x.isAny || y.isAny || x.isError || y.isError) {
      return true;
    }
    if (x.kind != y.kind) {
      return false;
    }
    switch (x.kind) with (TypeKind) {
      case class_:
        if (x.symbol !is y.symbol) {
          return false;
        }
        if (x.arguments.length != y.arguments.length) {
          return true; // One of them is raw
        }
        foreach (i, argument; x.arguments) {
          if (!isSame(argument, y.arguments[i])) {
            return false;
          }
        }
        return true;
      case array: return isSame(x.element, y.element);
      case variable: return x.variable is y.variable;
      case wildcard:
        if (x.element is null || y.element is null) {
          return x.element is y.element;
        }
        return x.isSuper == y.isSuper && isSame(x.element, y.element);
      default: return true;
    }
  }

  bool isSubtype(Type type, Type target) {
    if (type is target || type.isError || target.isError) {
      return true;
    }
    if (type.isVoid || target.isVoid || type.isPrimitive || target.isPrimitive) {
      return type.kind == target.kind;
    }
    if (type.isAny || target.isAny || type.isNull) {
      return true;
    }
    if (_nesting > maxNesting) {
      return false;
    }
    _nesting++;
    scope (exit) _nesting--;
    if (target.isWildcard) {
      return target.isSuper && isSubtype(type, target.element);
    }
    if (target.isNull) {
      return false;
    }
    if (target.isVariable) {
      if (type.isVariable) {
        if (type.variable is target.variable) {
          return true;
        }
        foreach (bound; type.variable.bounds) {
          if (bound.isVariable && isSubtype(bound, target)) {
            return true;
          }
        }
      }
      return false;
    }
    if (target.isArray) {
      if (type.isVariable && type.variable.bounds.length) {
        type = type.variable.bounds[0];
      }
      if (!type.isArray) {
        return false;
      }
      return type.element.isPrimitive || target.element.isPrimitive
        ? type.element.kind == target.element.kind : isSubtype(type.element, target.element);
    }
    auto base = asSuper(type, target.symbol);
    if (base is null) {
      return false;
    }
    if (base.arguments.length != target.arguments.length) {
      return true; // Raw types are accepted
    }
    foreach (i, argument; base.arguments) {
      if (!contains(target.arguments[i], argument)) {
        return false;
      }
    }
    return true;
  }

  /// Whether a type argument fits to a possibly less specific one.
  private bool contains(Type target, Type argument) {
    if (!target.isWildcard) {
      return isSame(target, argument);
    }
    if (target.element is null || argument.isAny) {
      return true;
    }
    if (target.isSuper) {
      if (argument.isWildcard) {
        return argument.isSuper && isSubtype(target.element, argument.element);
      }
      return isSubtype(target.element, argument);
    }
    return isSubtype(upperBound(argument), target.element);
  }

  /// Widening of primitive types.
  static bool isWidening(TypeKind from, TypeKind to) {
    if (from == to) {
      return true;
    }
    with (TypeKind) {
      if (from < byte_ || from > double_ || to < byte_ || to > double_ || to == char_) {
        return false;
      }
      return from == char_ ? to >= int_ : from < to;
    }
  }

  /// Whether a value can be passed or assigned. Constants are handled by the analyzer.
  bool isAssignable(Type type, Type target, bool withBoxing = true) {
    if (type.isError || target.isError) {
      return true;
    }
    if (type.isVoid || target.isVoid) {
      return false;
    }
    if (target.isPrimitive) {
      if (type.isPrimitive) {
        return isWidening(type.kind, target.kind);
      }
      if (type.isAny) {
        return withBoxing;
      }
      auto value = unboxed(type);
      return withBoxing && value.isPrimitive && isWidening(value.kind, target.kind);
    }
    if (type.isPrimitive) {
      return withBoxing && (target.isAny || isSubtype(boxed(type), target));
    }
    return isSubtype(type, target);
  }

  /// Whether a cast can succeed at runtime.
  bool isCastable(Type type, Type target) {
    if (type.isError || target.isError) {
      return true;
    }
    if (type.isVoid || target.isVoid) {
      return false;
    }
    if (type.isPrimitive && target.isPrimitive) {
      return type.kind == target.kind || (type.isNumeric && target.isNumeric);
    }
    if (type.isPrimitive) {
      return isSubtype(boxed(type), target);
    }
    if (target.isPrimitive) {
      auto value = unboxed(type);
      return value.isPrimitive ? isWidening(value.kind, target.kind) : isSubtype(boxed(target), type);
    }
    auto from = erasure(type);
    auto to = erasure(target);
    if (isSubtype(from, to) || isSubtype(to, from)) {
      return true;
    }
    if (from.isArray && to.isArray) {
      return !from.element.isPrimitive && !to.element.isPrimitive && isCastable(from.element, to.element);
    }
    if (!from.isClass || !to.isClass) {
      return false;
    }
    // Unrelated classes, but a subclass could implement the interface
    return (from.symbol.isInterface && !to.symbol.isFinal) || (to.symbol.isInterface && !from.symbol.isFinal);
  }

  /// Type without its arguments, as it exists at runtime.
  Type erasure(Type type) {
    switch (type.kind) with (TypeKind) {
      case class_: return type.arguments.length ? Type.of(type.symbol) : type;
      case variable: return type.variable.bounds.length ? erasure(type.variable.bounds[0]) : object;
      case array: {
        auto element = erasure(type.element);
        return element is type.element ? type : Type.arrayOf(element);
      }
      case wildcard, any, null_, error: return type.isWildcard ? erasure(upperBound(type)) : object;
      default: return type;
    }
  }

  // Numbers

  /// Type of a unary operation: at least int.
  static Type promoted(Type type) {
    return type.isNumeric && type.kind < TypeKind.int_ ? intType : type;
  }

  /// Common type of two numeric operands.
  static Type promoted(Type x, Type y) {
    const kind = x.kind > y.kind ? x.kind : y.kind;
    return kind < TypeKind.int_ ? intType : primitiveType(kind);
  }

  // Inference

  /// Most specific common supertype, as far as it is a single class or interface.
  Type commonType(Type x, Type y) {
    if (x.isAny || x.isNull) {
      return boxed(y);
    }
    if (y.isAny || y.isNull) {
      return boxed(x);
    }
    x = boxed(x);
    y = boxed(y);
    if (isSubtype(x, y)) {
      return y;
    }
    if (isSubtype(y, x)) {
      return x;
    }
    if (!x.isClass) {
      return object;
    }
    Type found;
    Type inherited;
    for (auto base = x.symbol.isInterface ? null : superclassOf(x); base !is null; base = superclassOf(base)) {
      if (!base.isObject && isSubtype(y, base)) {
        inherited = base;
        break;
      }
    }
    // Every record and enum has the same base, so their own interface says more about them
    if (inherited !is null && inherited.symbol !is named("Record").symbol && inherited.symbol !is named("Enum").symbol) {
      return inherited;
    }
    void search(Type type) {
      foreach (candidate; interfacesOf(type)) {
        if (found is null) {
          if (isSubtype(y, erasure(candidate))) {
            if (inherited !is null && isSubtype(inherited, erasure(candidate))) {
              continue;
            }
            // Different arguments, as in Comparable<Integer> and Comparable<Double>
            found = isSubtype(y, candidate) ? candidate : wildcards(candidate);
          } else {
            search(candidate);
          }
        }
      }
      if (found is null && !type.symbol.isInterface) {
        if (auto base = superclassOf(type)) {
          search(base);
        }
      }
    }
    search(x);
    return found !is null ? found : inherited !is null ? inherited : object;
  }

  private Type wildcards(Type type) {
    Type[] arguments;
    foreach (_; type.arguments) {
      arguments ~= Type.wildcard(null, false);
    }
    return Type.of(type.symbol, arguments);
  }

  /// Member of a functional interface that a lambda implements, or null.
  MethodSymbol functionOf(Type type) {
    if (!type.isClass || !type.symbol.isInterface) {
      return null;
    }
    MethodSymbol result;
    bool isUnique = true;
    void search(ClassSymbol symbol) {
      _classes.completeMembers(symbol);
      foreach (method; symbol.methodList) {
        if (!method.isAbstract || isObjectMethod(method)) {
          continue;
        }
        if (result is null) {
          result = method;
        } else if (result !is method && (result.name != method.name
            || result.parameterTypes.length != method.parameterTypes.length)) {
          isUnique = false;
        }
      }
      foreach (base; symbol.interfaces) {
        search(base.symbol);
      }
    }
    search(type.symbol);
    return isUnique ? result : null;
  }

  /// Every object has these methods, so an interface that repeats them does not require anything.
  static bool isObjectMethod(MethodSymbol method) {
    switch (method.name) {
      case "equals": return method.parameterTypes.length == 1 && method.parameterTypes[0].isObject;
      case "hashCode", "toString": return method.parameterTypes.length == 0;
      default: return false;
    }
  }
}

/// Finds the type arguments of one generic call.
struct Inference {
  private TypeSystem _types;
  TypeVariable[] variables;
  Type[] exact;  /// Known from type arguments
  Type[] lower;  /// Common supertype of the passed values
  Type[] hints;  /// From the expected result

  this(TypeSystem types, TypeVariable[] variables) {
    _types = types;
    this.variables = variables;
    exact.length = lower.length = hints.length = variables.length;
  }

  private ptrdiff_t find(Type type) {
    if (type.isVariable) {
      foreach (i, variable; variables) {
        if (variable is type.variable) {
          return i;
        }
      }
    }
    return -1;
  }

  /// Learn from a value that is passed to a parameter.
  void fromArgument(Type parameter, Type argument) {
    if (argument.isError || argument.isVoid || argument.isNull || argument.isAny) {
      return;
    }
    const index = find(parameter);
    if (index >= 0) {
      argument = _types.boxed(argument);
      if (lower[index] is null) {
        lower[index] = argument;
      } else {
        // The values can have several common supertypes, so prefer the expected one
        const fits = hints[index] !is null && _types.isSubtype(lower[index], hints[index])
          && _types.isSubtype(argument, hints[index]);
        lower[index] = fits ? hints[index] : _types.commonType(lower[index], argument);
      }
      return;
    }
    if (parameter.isArray && argument.isArray) {
      if (!argument.element.isPrimitive) {
        fromArgument(parameter.element, argument.element);
      }
      return;
    }
    if (!parameter.isClass || parameter.arguments.length == 0) {
      return;
    }
    auto base = _types.asSuper(_types.boxed(argument), parameter.symbol);
    if (base is null || base.arguments.length != parameter.arguments.length) {
      return;
    }
    foreach (i, formal; parameter.arguments) {
      fromTypeArgument(formal, base.arguments[i], exact);
    }
  }

  private void fromTypeArgument(Type formal, Type actual, ref Type[] target) {
    if (actual.isAny) {
      return;
    }
    if (formal.isWildcard) {
      if (formal.element is null) {
        return;
      }
      if (actual.isWildcard) {
        if (actual.element is null) {
          return;
        }
        actual = actual.element;
      }
      const index = find(formal.element);
      if (index >= 0) {
        if (!formal.isSuper && lower[index] is null) {
          lower[index] = actual;
        } else if (formal.isSuper && hints[index] is null) {
          hints[index] = actual;
        }
        return;
      }
      formal = formal.element;
      if (formal.isClass) {
        fromArgument(formal, actual);
        return;
      }
    }
    const index = find(formal);
    if (index >= 0) {
      if (target[index] is null) {
        // A captured wildcard only is compatible with itself, which `any` replaces
        target[index] = actual.isWildcard ? anyType : actual;
      }
      return;
    }
    if (formal.isArray && actual.isArray) {
      fromTypeArgument(formal.element, actual.element, target);
    } else if (formal.isClass && actual.isClass && formal.symbol is actual.symbol
        && formal.arguments.length == actual.arguments.length) {
      foreach (i, argument; formal.arguments) {
        fromTypeArgument(argument, actual.arguments[i], target);
      }
    }
  }

  /// Learn from the type that the context expects.
  void fromResult(Type result, Type expected) {
    if (expected is null || result is null || !expected.isReference) {
      return;
    }
    const index = find(result);
    if (index >= 0) {
      if (!expected.isAny && !expected.isError && hints[index] is null) {
        hints[index] = _types.boxed(expected);
      }
      return;
    }
    if (result.isArray && expected.isArray) {
      fromResult(result.element, expected.element);
      return;
    }
    if (!result.isClass || !expected.isClass) {
      return;
    }
    auto base = _types.asSuper(result, expected.symbol);
    if (base is null || base.arguments.length != expected.arguments.length) {
      return;
    }
    foreach (i, argument; base.arguments) {
      auto actual = expected.arguments[i];
      if (actual.isWildcard) {
        actual = actual.element is null ? anyType : actual.element;
      }
      fromTypeArgument(argument, actual, hints);
    }
  }

  /// Current type arguments. Unknown ones are `any`, or null if `partial` is set.
  Type[] solution(bool partial = false) {
    auto result = new Type[variables.length];
    foreach (i, ref type; result) {
      if (exact[i] !is null) {
        type = exact[i];
      } else if (hints[i] !is null && (lower[i] is null || _types.isSubtype(lower[i], hints[i]))) {
        type = hints[i];
      } else if (lower[i] !is null) {
        type = lower[i];
      } else if (!partial) {
        type = anyType;
      }
    }
    return result;
  }

  Type apply(Type type) {
    return _types.substitute(type, variables, solution);
  }
}
