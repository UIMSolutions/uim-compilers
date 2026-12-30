/// Makes functions, classes and structs written in D available to Java programs.
module uim.compilers.java.domain.services.dlibrary;

import std.algorithm : canFind, sort, startsWith;
import std.array : array, join, split;
import std.conv : to;
import std.exception : enforce;
import std.meta : allSatisfy;
import std.traits;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.exceptions;
import uim.compilers.java.domain.services.dconversion;
import uim.compilers.java.domain.services.lexer;
import uim.compilers.java.domain.services.library;
import uim.compilers.java.domain.services.virtualmachine;
import uim.compilers.java.domain.types;

@safe:

/// Implementation of a method in D. The first argument is `this`, except for static methods.
alias DCall = Value delegate(VirtualMachine machine, Value[] arguments) @safe;

/**
 * Collection of Java classes that are implemented in D.
 *
 * The declarations in Java are created from the types of the D code, so the
 * compiler checks calls like those of any other class.
 *
 * D code is trusted: it runs outside of the sandbox, without a limit for its
 * time and memory. Only add code that is safe for the programs that use it.
 */
final class DLibrary {
  private alias NameOf = string delegate(TypeInfo) @safe;

  private struct Method {
    string name;            /// Empty for constructors
    bool isStatic;
    string[] delegate(NameOf) @safe parameters;
    string delegate(NameOf) @safe result;
    DCall call;
    bool isOptional;        /// Found automatically, so left out if it uses unknown types
  }

  private static final class Declaration {
    string packageName;
    string name;
    bool isType;
    Method[] methods;
    string[] signatures;
    LibraryClass compiled;
    bool isCompiled;
  }

  private Declaration[string] _classes;
  private string[TypeInfo] _types;
  private DCall[string] _calls;

  // Registration

  /**
   * Add functions as static methods of a Java class.
   *
   * Params:
   *   functions = functions with all of their overloads, or instances of templates
   *   className = name with its package, such as "tools.Geometry"
   */
  DLibrary addFunctions(functions...)(string className) {
    auto target = declaration(className, false);
    static foreach (item; functions) {
      addOverloads!item(target, __traits(identifier, item), false);
    }
    return this;
  }

  /// Add a function or template instance under another name.
  DLibrary addFunction(alias item)(string className, string name) {
    addOverloads!item(declaration(className, false), name, false);
    return this;
  }

  /// Add a delegate, which can use the state of the application.
  DLibrary addCall(F)(string className, string name, F callback) if (isSomeFunction!F) {
    static assert(isUsable!F, "The type " ~ F.stringof ~ " cannot be used by Java");
    auto target = declaration(className, false);
    addMethod(target, describe!(F, Parameters!F.length)(name, true, false, (machine, arguments) =>
        invokeTyped!(ReturnType!F, Parameters!F)(machine, arguments, 0, (ref Parameters!F values) => callback(values))));
    return this;
  }

  /// Add all public functions of a module. Those with unsupported types are left out.
  DLibrary addModule(alias item)(string className) {
    auto target = declaration(className, false);
    static foreach (name; __traits(allMembers, item)) {
      static if (isPublic!(item, name)) {
        static if (isFunction!(__traits(getMember, item, name))
            && __traits(isSame, __traits(parent, __traits(getMember, item, name)), item)) {
          addOverloads!(__traits(getMember, item, name))(target, name, true);
        }
      }
    }
    return this;
  }

  /**
   * Add a class or struct with its public constructors, methods and fields.
   *
   * Members with unsupported types are left out. A field `x` becomes the methods `x()` and `x(value)`.
   */
  DLibrary addType(T)(string className) if (isTarget!T) {
    auto target = declaration(className, true);
    enforce!ValidationException(typeid(T) !in _types, "The D type " ~ T.stringof ~ " was already added");
    _types[typeid(T)] = target.name;
    addConstructors!T(target);
    addFields!T(target);
    static foreach (name; __traits(allMembers, T)) {
      static if (!name.startsWith("__") && !name.startsWith("op") && !["toString", "toHash", "Monitor", "factory"].canFind(name)) {
        static if (isPublic!(T, name)) {
          static if (isFunction!(__traits(getMember, T, name))) {
            addMembers!(T, name)(target);
          }
        }
      }
    }
    return this;
  }

  // Use by the compiler

  /// Whether a class belongs to this package.
  bool hasPackage(string name) const {
    foreach (item; _classes.byValue) {
      if (item.packageName == name) {
        return true;
      }
    }
    return false;
  }

  /// Whether the name of a package starts with this part.
  bool hasPackageRoot(string name) const {
    foreach (item; _classes.byValue) {
      if (item.packageName.split(".")[0] == name) {
        return true;
      }
    }
    return false;
  }

  /// Declaration of a class for the parser, or null.
  const(LibraryClass)* find(string name) {
    auto known = name in _classes;
    if (known is null) {
      return null;
    }
    compile(*known);
    return &(*known).compiled;
  }

  DCall findCall(string name) {
    auto result = name in _calls;
    enforce!ValidationException(result !is null, "The program was compiled with a different D library: " ~ name);
    return *result;
  }

  /// Check all declarations. Otherwise mistakes are found when a program uses the class.
  void validate() {
    foreach (item; _classes.byValue) {
      compile(item);
    }
  }

  /// Names of the classes with their packages.
  string[] classNames() const {
    string[] result;
    foreach (item; _classes.byValue) {
      result ~= item.packageName ~ "." ~ item.name;
    }
    result.sort;
    return result;
  }

  /// Public methods and constructors of a class in the syntax of Java.
  string[] signaturesOf(string className) {
    foreach (item; _classes.byValue) {
      if (className == item.name || className == item.packageName ~ "." ~ item.name) {
        compile(item);
        return item.signatures.dup;
      }
    }
    return null;
  }

  // Declarations

  private Declaration declaration(string className, bool isType) {
    const parts = className.split(".");
    enforce!ValidationException(parts.length >= 2, "The class '" ~ className ~ "' needs a package, such as 'tools." ~ className ~ "'");
    foreach (part; parts) {
      enforce!ValidationException(isJavaName(part), "'" ~ className ~ "' is not a valid name for a Java class");
    }
    const packageName = parts[0 .. $ - 1].join(".");
    const name = parts[$ - 1];
    enforce!ValidationException(parts[0] != "java", "The package '" ~ packageName ~ "' is reserved");
    enforce!ValidationException(findLibraryClass(name) is null, "The Java library already has a class '" ~ name ~ "'");
    if (auto known = name in _classes) {
      enforce!ValidationException((*known).packageName == packageName && !(*known).isType && !isType,
        "The class '" ~ name ~ "' was already added");
      (*known).isCompiled = false;
      return *known;
    }
    auto result = new Declaration;
    result.packageName = packageName;
    result.name = name;
    result.isType = isType;
    _classes[name] = result;
    return result;
  }

  private void addMethod(Declaration target, Method method) {
    if (method.name.length && !isJavaName(method.name)) {
      // Such as `native`, which is not special in D
      method.name ~= "_";
    }
    target.methods ~= method;
  }

  /**
   * Create the source text of the class.
   *
   * Every public method calls a hidden native one. It also passes an empty array or
   * object if the result needs one, because native code cannot find the class itself.
   */
  private void compile(Declaration item) {
    if (item.isCompiled) {
      return;
    }
    string nameOf(TypeInfo type) @safe {
      auto known = type in _types;
      return known is null ? null : *known;
    }

    string text = "package " ~ item.packageName ~ "; public final class " ~ item.name;
    if (item.isType) {
      text ~= " extends DObject { private " ~ item.name ~ "(DHandle none) { }";
    } else {
      text ~= " { private " ~ item.name ~ "() { }";
    }
    bool[string] known;
    item.signatures = null;
    foreach (i, method; item.methods) {
      const types = method.parameters(&nameOf);
      const result = method.result(&nameOf);
      const isComplete = result.length && !types.canFind!(type => type.length == 0 || type.startsWith("[]"))
        && !result.startsWith("[]");
      enforce!ValidationException(isComplete || method.isOptional,
        "'" ~ item.name ~ "." ~ method.name ~ "' uses a D type that was not added to the library");
      const signature = method.name ~ "(" ~ types.join(", ") ~ ")";
      // Different D types can become the same Java type
      if (!isComplete || signature in known) {
        continue;
      }
      known[signature] = true;

      const isConstructor = method.name.length == 0;
      const isObject = !isConstructor && _types.byValue.canFind(result);
      const isArray = result.canFind("[]");
      const hidden = (isConstructor ? "new" : method.name) ~ "$" ~ i.to!string;
      const modifier = method.isStatic ? "static " : "";
      string declared, passed;
      foreach (j, type; types) {
        declared ~= (j ? ", " : "") ~ type ~ " p" ~ j.to!string;
        passed ~= (j ? ", " : "") ~ "p" ~ j.to!string;
      }
      auto hiddenDeclared = declared;
      if (isObject || isArray) {
        const comma = types.length ? ", " : "";
        hiddenDeclared ~= comma ~ result ~ " none";
        passed ~= comma ~ (isObject ? "new " ~ result ~ "((DHandle) null)" : "new " ~ result.split("[]")[0] ~ "[0]"
            ~ result[result.split("[]")[0].length + 2 .. $]);
      }
      const head = isConstructor ? item.name : modifier ~ result ~ " " ~ method.name;
      item.signatures ~= head ~ "(" ~ types.join(", ") ~ ")";
      text ~= " public " ~ head ~ "(" ~ declared ~ ") { " ~ (isConstructor || result == "void" ? "" : "return ")
        ~ hidden ~ "(" ~ passed ~ "); } private " ~ modifier ~ "native " ~ (isConstructor ? "void" : result) ~ " " ~ hidden
        ~ "(" ~ hiddenDeclared ~ ");";
      _calls[item.name ~ "." ~ hidden] = method.call;
    }
    text ~= " }";
    item.compiled = splitClasses(text)[item.name];
    item.isCompiled = true;
  }

  // Binding

  private void addOverloads(alias item)(Declaration target, string name, bool isOptional) {
    static if (__traits(compiles, __traits(getOverloads, __traits(parent, item), __traits(identifier, item)))
        && __traits(getOverloads, __traits(parent, item), __traits(identifier, item)).length) {
      static foreach (overload; __traits(getOverloads, __traits(parent, item), __traits(identifier, item))) {
        addStatic!overload(target, name, isOptional);
      }
    } else {
      addStatic!item(target, name, isOptional);
    }
  }

  private void addStatic(alias item)(Declaration target, string name, bool isOptional) {
    static if (isUsable!item) {
      // Default values of D become overloads in Java
      static foreach (count; requiredCount!item .. Parameters!item.length + 1) {
        addMethod(target, describe!(item, count)(name, true, isOptional, (machine, arguments) =>
            callStatic!(item, count)(machine, arguments)));
      }
    } else {
      enforce!ValidationException(isOptional, "The D function '" ~ name ~ "' has types that Java programs cannot use");
    }
  }

  private void addMembers(T, string name)(Declaration target) {
    static foreach (index, item; __traits(getOverloads, T, name)) {
      static if (["public", "export"].canFind(__traits(getVisibility, item)) && isUsable!item) {
        static foreach (count; requiredCount!item .. Parameters!item.length + 1) {
          static if (__traits(isStaticFunction, item)) {
            addMethod(target, describe!(item, count)(name, true, true, (machine, arguments) =>
                callStatic!(item, count)(machine, arguments)));
          } else static if (__traits(compiles, (T value, Parameters!item[0 .. count] values) =>
              __traits(getMember, value, name)(values))) {
            addMethod(target, describe!(item, count)(name, false, true, (machine, arguments) =>
                callMember!(T, name, index, count)(machine, arguments)));
          }
        }
      }
    }
  }

  private void addConstructors(T)(Declaration target) {
    static if (!isAbstractClass!T) {
      static if (__traits(hasMember, T, "__ctor")) {
        static foreach (item; __traits(getOverloads, T, "__ctor")) {
          static if (["public", "export"].canFind(__traits(getVisibility, item)) && isUsable!(item, true)) {
            static foreach (count; requiredCount!item .. Parameters!item.length + 1) {
              addConstructor!(T, Parameters!item[0 .. count])(target);
            }
          }
        }
      } else static if (is(T == struct) && allSatisfy!(isSupported, Fields!T)) {
        static if (Fields!T.length && __traits(compiles, (Fields!T values) => T(values))) {
          addConstructor!(T, Fields!T)(target);
        }
      }
      static if (is(T == struct) ? __traits(compiles, { auto x = T(); }) : __traits(compiles, { auto x = new T; })) {
        addConstructor!T(target);
      }
    }
  }

  private void addConstructor(T, Types...)(Declaration target) {
    alias F = void function(Types);
    addMethod(target, describe!(F, Types.length)(null, false, true, (machine, arguments) {
      Types values = void;
      () @trusted {
        import core.lifetime : emplace;

        static foreach (i; 0 .. Types.length) {
          emplace(cast(Unqual!(Types[i])*) &values[i], toD!(Types[i])(machine, arguments[i + 1]));
        }
      }();
      static if (is(T == class)) {
        auto result = guarded(machine, () => new T(values));
      } else {
        auto result = guarded(machine, () => T(values));
      }
      attach(arguments[0], result);
      return Value.init;
    }));
  }

  private void addFields(T)(Declaration target) {
    static foreach (i, F; Fields!T) {{
      enum name = FieldNameTuple!T[i];
      static if (name.length && isSupported!F && !is(F == V[n], V, size_t n)) {
        static if (isPublic!(T, name)) {
          alias Getter = F function();
          addMethod(target, describe!(Getter, 0)(name, false, true, (machine, arguments) {
            auto box = boxOf!T(machine, arguments[0]);
            return toJava(machine, __traits(getMember, box.value, name), arguments[$ - 1]);
          }));
          static if (__traits(compiles, (T value, F other) { __traits(getMember, value, name) = other; })) {
            alias Setter = void function(F);
            addMethod(target, describe!(Setter, 1)(name, false, true, (machine, arguments) {
              auto box = boxOf!T(machine, arguments[0]);
              auto value = toD!F(machine, arguments[1]);
              () @trusted { __traits(getMember, box.value, name) = value; }();
              return Value.init;
            }));
          }
        }
      }
    }}
  }

  private static Method describe(alias F, size_t count)(string name, bool isStatic, bool isOptional, DCall call) {
    return makeMethod!(ReturnType!F, Parameters!F[0 .. count])(name, isStatic, isOptional, call);
  }

  private static Method describe(F, size_t count)(string name, bool isStatic, bool isOptional, DCall call) {
    return makeMethod!(ReturnType!F, Parameters!F[0 .. count])(name, isStatic, isOptional, call);
  }

  private static Method makeMethod(R, Types...)(string name, bool isStatic, bool isOptional, DCall call) {
    Method result;
    result.name = name;
    result.isStatic = isStatic;
    result.isOptional = isOptional;
    result.call = call;
    result.parameters = (nameOf) {
      string[] types;
      static foreach (T; Types) {
        types ~= javaType!T(nameOf);
      }
      return types;
    };
    static if (is(R == void)) {
      result.result = nameOf => "void";
    } else {
      result.result = nameOf => javaType!R(nameOf);
    }
    return result;
  }
}

private bool isJavaName(string name) {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(name, diagnostics).tokenize();
  return !diagnostics.hasErrors && tokens.length == 2 && tokens[0].kind == TokenKind.identifier && tokens[0].text == name;
}

private template isPublic(alias parent, string name) {
  static if (__traits(compiles, __traits(getMember, parent, name))) {
    enum isPublic = ["public", "export"].canFind(__traits(getVisibility, __traits(getMember, parent, name)));
  } else {
    enum isPublic = false;
  }
}

private template isPublic(T, string name) {
  static if (__traits(compiles, __traits(getMember, T, name))) {
    enum isPublic = ["public", "export"].canFind(__traits(getVisibility, __traits(getMember, T, name)));
  } else {
    enum isPublic = false;
  }
}

/// Whether Java can call a function. Changes of parameters passed by reference would get lost.
private template isUsable(alias item, bool isConstructor = false) {
  enum bool isUsable = {
    bool result = (isConstructor || is(ReturnType!item == void) || isSupported!(ReturnType!item))
      && [Variadic.no, Variadic.typesafe].canFind(variadicFunctionStyle!item);
    static foreach (i, T; Parameters!item) {
      result &= isSupported!T && !(ParameterStorageClassTuple!item[i] & (ParameterStorageClass.out_ | ParameterStorageClass.lazy_))
        && (!(ParameterStorageClassTuple!item[i] & ParameterStorageClass.ref_) || !isMutable!T);
    }
    return result;
  }();
}

private enum isUsable(F) = (is(ReturnType!F == void) || isSupported!(ReturnType!F)) && allSatisfy!(isSupported, Parameters!F);

/// Number of parameters without a default value.
private template requiredCount(alias item) {
  enum size_t requiredCount = {
    size_t result;
    static if (is(typeof(ParameterDefaults!item))) {
      static foreach (i, value; ParameterDefaults!item) {
        static if (is(value == void)) {
          result = i + 1;
        }
      }
    } else {
      result = Parameters!item.length;
    }
    return result;
  }();
}

private Value callStatic(alias item, size_t count)(VirtualMachine machine, Value[] arguments) {
  alias Types = Parameters!item[0 .. count];
  return invokeTyped!(ReturnType!item, Types)(machine, arguments, 0, (ref Types values) => item(values));
}

/// The overload is a number, because a method as an argument would make this a nested function of its class.
private Value callMember(T, string name, size_t index, size_t count)(VirtualMachine machine, Value[] arguments) {
  alias Types = Parameters!(__traits(getOverloads, T, name)[index])[0 .. count];
  alias Result = ReturnType!(__traits(getOverloads, T, name)[index]);
  auto box = boxOf!T(machine, arguments[0]);
  auto call(ref Types values) {
    // The trait does not find the context of variables of the surrounding function
    auto target = box;
    return __traits(getMember, target.value, name)(values);
  }
  return invokeTyped!(Result, Types)(machine, arguments, 1, &call);
}

/// Convert the arguments, call the function and convert its result.
private template invokeTyped(R, Types...) {
  Value invokeTyped(C)(VirtualMachine machine, Value[] arguments, size_t first, scope C callback) {
    Types values = void;
    static foreach (i, T; Types) {
      () @trusted {
        import core.lifetime : emplace;

        emplace(cast(Unqual!T*) &values[i], toD!T(machine, arguments[first + i]));
      }();
    }
    // D functions can change the elements of an array
    void copyBack() @safe {
      static foreach (i, T; Types) {{
        static if (is(T == E[], E) && !isText!T && isMutable!E && isScalarType!E) {
          foreach (j, value; values[i]) {
            static if (is(E == ubyte)) {
              arguments[first + i].object.slots[j] = Value.of(cast(long) cast(byte) value);
            } else {
              arguments[first + i].object.slots[j] = toJava(machine, value, Value.init);
            }
          }
        }
      }}
    }
    static if (is(R == void)) {
      guarded(machine, () => callback(values));
      copyBack();
      return Value.init;
    } else {
      auto result = guarded(machine, () => callback(values));
      copyBack();
      return toJava(machine, result, arguments[$ - 1 .. $].length ? arguments[$ - 1] : Value.init);
    }
  }
}
