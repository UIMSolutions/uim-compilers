module uim.compilers.java.domain.types.symbols;

import std.algorithm : map;
import std.array : join;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types.ast;
import uim.compilers.java.domain.types.constant;
import uim.compilers.java.domain.types.position;

@safe:

/// Static type of an expression or declaration. Types are never changed after their creation.
final class Type {
  /// Larger types are only the result of runaway inference.
  enum maxSize = 200;

  TypeKind kind;
  ClassSymbol symbol;    /// Of classes
  Type[] arguments;      /// Of classes, empty for raw and not generic ones
  Type element;          /// Of arrays; bound of wildcards or null
  bool isSuper;          /// The wildcard has a lower bound
  TypeVariable variable; /// Of type parameters
  uint size = 1;         /// Number of nested types

  private this(TypeKind kind) {
    this.kind = kind;
  }

  static Type of(ClassSymbol symbol, Type[] arguments = null) {
    auto result = new Type(TypeKind.class_);
    result.symbol = symbol;
    result.arguments = arguments;
    foreach (argument; arguments) {
      result.size += argument.size;
    }
    return result.size > maxSize ? anyType : result;
  }

  static Type arrayOf(Type element) {
    auto result = new Type(TypeKind.array);
    result.element = element;
    result.size += element.size;
    return result;
  }

  static Type of(TypeVariable variable) {
    auto result = new Type(TypeKind.variable);
    result.variable = variable;
    return result;
  }

  static Type wildcard(Type bound, bool isSuper) {
    auto result = new Type(TypeKind.wildcard);
    result.element = bound;
    result.isSuper = isSuper;
    result.size += bound is null ? 0 : bound.size;
    return result;
  }

  bool isError() const { return kind == TypeKind.error; }
  bool isVoid() const { return kind == TypeKind.void_; }
  bool isNull() const { return kind == TypeKind.null_; }
  bool isAny() const { return kind == TypeKind.any; }
  bool isBoolean() const { return kind == TypeKind.boolean; }
  bool isClass() const { return kind == TypeKind.class_; }
  bool isArray() const { return kind == TypeKind.array; }
  bool isVariable() const { return kind == TypeKind.variable; }
  bool isWildcard() const { return kind == TypeKind.wildcard; }
  bool isNumeric() const { return kind >= TypeKind.byte_ && kind <= TypeKind.double_; }
  bool isIntegral() const { return kind >= TypeKind.byte_ && kind <= TypeKind.long_; }
  bool isFloating() const { return kind == TypeKind.float_ || kind == TypeKind.double_; }
  bool isPrimitive() const { return kind >= TypeKind.boolean && kind <= TypeKind.double_; }
  bool isReference() const { return !isPrimitive && !isVoid; }

  bool isClassNamed(string name) const {
    return kind == TypeKind.class_ && symbol.isLibrary && symbol.name == name;
  }

  bool isString() const { return isClassNamed("String"); }
  bool isObject() const { return isClassNamed("Object"); }

  /// Source form for messages.
  override string toString() const {
    final switch (kind) with (TypeKind) {
      case error: return "<error>";
      case void_: return "void";
      case null_: return "null";
      case any: return "?";
      case boolean: return "boolean";
      case byte_: return "byte";
      case short_: return "short";
      case char_: return "char";
      case int_: return "int";
      case long_: return "long";
      case float_: return "float";
      case double_: return "double";
      case class_:
        return arguments.length ? symbol.name ~ "<" ~ arguments.map!(a => a.toString).join(", ") ~ ">" : symbol.name;
      case array: return element.toString ~ "[]";
      case variable: return this.variable.name;
      case wildcard:
        return element is null ? "?" : (isSuper ? "? super " : "? extends ") ~ element.toString;
    }
  }
}

// Every kind without further properties exists once per thread
Type errorType, voidType, nullType, anyType, booleanType, byteType, shortType, charType, intType, longType, floatType, doubleType;

static this() {
  errorType = new Type(TypeKind.error);
  voidType = new Type(TypeKind.void_);
  nullType = new Type(TypeKind.null_);
  anyType = new Type(TypeKind.any);
  booleanType = new Type(TypeKind.boolean);
  byteType = new Type(TypeKind.byte_);
  shortType = new Type(TypeKind.short_);
  charType = new Type(TypeKind.char_);
  intType = new Type(TypeKind.int_);
  longType = new Type(TypeKind.long_);
  floatType = new Type(TypeKind.float_);
  doubleType = new Type(TypeKind.double_);
}

/// The type for a primitive kind or void.
Type primitiveType(TypeKind kind) {
  switch (kind) with (TypeKind) {
    case void_: return voidType;
    case boolean: return booleanType;
    case byte_: return byteType;
    case short_: return shortType;
    case char_: return charType;
    case int_: return intType;
    case long_: return longType;
    case float_: return floatType;
    case double_: return doubleType;
    default: return errorType;
  }
}

/// Type parameter of a class or method.
final class TypeVariable {
  string name;
  Type[] bounds; /// Empty if only Object is known

  this(string name) {
    this.name = name;
  }
}

/// Something that gives code access to the surrounding objects and variables: a class or a lambda.
abstract class Holder {
  Holder outer;             /// Holder of the surrounding instance, null in static contexts
  int outerField = -1;      /// Field with that instance
  LocalSymbol[] captures;   /// Variables of the surrounding method
  int[] captureFields;
  FunctionContext origin;   /// Function that contains a lambda or local class

  /// Remember that a variable is needed. The number of captures of real programs is small.
  void capture(LocalSymbol variable) {
    foreach (known; captures) {
      if (known is variable) {
        return;
      }
    }
    captures ~= variable;
  }
}

/// Class, interface, enum or record.
final class ClassSymbol : Holder {
  string name;            /// Without the surrounding class
  string qualifiedName;   /// Result of Class.getName()
  string packageName;     /// Of library classes
  ClassKind kind;
  uint modifiers;
  bool isLibrary;
  bool isAnonymous;
  bool isStaticContext;   /// Has no surrounding instance
  ClassSymbol enclosing;
  ClassDeclaration declaration;
  TypeVariable[] parameters;
  Type superclass;        /// Null for Object and interfaces
  Type[] interfaces;
  FieldSymbol[string] fields;
  FieldSymbol[] fieldList;
  MethodSymbol[][string] methods;
  MethodSymbol[] methodList;
  MethodSymbol[] constructors;
  ClassSymbol[string] classes;
  ClassSymbol[] permitted; /// Direct subclasses of sealed classes
  FieldSymbol[] components; /// Of records
  int fieldCount = -1;    /// Including inherited fields, -1 before the layout
  int index = -1;         /// Number of the runtime class
  bool isUsed;            /// Code depends on its initialization
  ubyte headerState;      /// 0 = not resolved, 1 = in progress, 2 = done
  bool hasMembers;
  Type[string] scopeVariables; /// Type variables of the surrounding method
  LocalScope localScope;  /// Surrounding local classes

  bool isInterface() const { return kind == ClassKind.interface_; }
  bool isStatic() const { return (modifiers & Modifier.static_) != 0; }
  bool isAbstract() const { return (modifiers & Modifier.abstract_) != 0 || isInterface; }
  bool isFinal() const { return (modifiers & Modifier.final_) != 0; }

  /// The type inside of the declaration: with its own parameters as arguments
  Type thisType() {
    Type[] arguments;
    foreach (parameter; parameters) {
      arguments ~= Type.of(parameter);
    }
    return Type.of(this, arguments);
  }

  bool isSubclassOf(const ClassSymbol other) const {
    if (this is other) {
      return true;
    }
    foreach (type; interfaces) {
      if (type.symbol.isSubclassOf(other)) {
        return true;
      }
    }
    return superclass !is null && superclass.symbol.isSubclassOf(other);
  }
}

final class FieldSymbol {
  string name;
  ClassSymbol owner;
  uint modifiers;
  Type type;
  FieldDeclaration declaration;
  Constant constant;
  ubyte constantState; /// 0 = not evaluated, 1 = in progress, 2 = done
  int slot = -1;       /// Field number or global static number

  bool isStatic() const { return (modifiers & Modifier.static_) != 0; }
  bool isFinal() const { return (modifiers & Modifier.final_) != 0; }
}

final class MethodSymbol {
  string name;
  ClassSymbol owner;
  uint modifiers;
  TypeVariable[] typeParameters;
  Type[] parameterTypes;
  bool isVariadic;
  Type returnType;
  Type[] exceptions;
  MethodDeclaration declaration; /// Null for generated constructors
  bool isConstructor;
  bool isCalled;                 /// Some reachable code calls it
  bool isQueued;                 /// Its body is or will be analyzed
  int codeIndex = -1;
  int selector = -1;             /// Number for virtual calls

  bool isStatic() const { return (modifiers & Modifier.static_) != 0; }
  bool isAbstract() const { return (modifiers & Modifier.abstract_) != 0; }
  bool isPrivate() const { return (modifiers & Modifier.private_) != 0; }

  /// Calls do not depend on the class of the receiver
  bool isDirect() const { return isStatic || isPrivate || isConstructor; }

  /// Source form for messages
  string signature() const {
    return (isConstructor ? owner.name : name) ~ "(" ~ parameterTypes.map!(t => t.toString).join(", ") ~ ")";
  }
}

/// Local variable or parameter.
final class LocalSymbol {
  string name;
  Type type;
  Position position;
  FunctionContext owner;
  bool isFinal;
  bool isReassigned;     /// Not effectively final
  bool hasInitializer;   /// Always has a value: parameters and variables with initializer
  bool isPatternVariable;
  Constant constant;
  int slot = -1;
  int number;            /// For the flow analysis
}

/// Method, initializer or lambda whose body is being analyzed.
final class FunctionContext {
  FunctionContext parent;
  Holder holder;        /// Of slot 0, null in static methods
  ClassSymbol owner;    /// Class that contains the code
  MethodSymbol method;  /// Null for lambdas and initializers
  Type returnType;      /// Null while the type of a lambda is inferred
  Type[] returned;      /// Types of the inferred return values
  bool isLambda;
  bool isStatic;        /// `this` is not available
  bool isConstructorCall; /// Arguments of this(...) or super(...)
}

/// Names that are visible in a block.
final class LocalScope {
  LocalScope parent;
  ClassSymbol boundary; /// Class whose fields are visible at this point
  LocalSymbol[string] variables;
  ClassSymbol[string] classes;

  this(LocalScope parent, ClassSymbol boundary = null) {
    this.parent = parent;
    this.boundary = boundary;
  }
}
