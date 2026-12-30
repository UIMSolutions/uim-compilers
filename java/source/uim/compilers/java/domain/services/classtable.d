module uim.compilers.java.domain.services.classtable;

import std.algorithm : canFind;
import std.array : join;
import std.conv : to;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.lexer;
import uim.compilers.java.domain.services.dlibrary;
import uim.compilers.java.domain.services.library;
import uim.compilers.java.domain.services.parser;
import uim.compilers.java.domain.services.typesystem;
import uim.compilers.java.domain.types;

@safe:

/// Where a type name is used.
struct TypeScope {
  ClassSymbol owner;
  LocalScope locals;
  Type[string] variables; /// Type parameters of the surrounding methods
}

/// Declares classes and their members, and resolves type names.
final class ClassTable : IClassSource {
  private int[string] _localClasses; /// Number of local classes with the same name in a class
  private DiagnosticBag _diagnostics;
  private SourceTree _tree;
  private DLibrary _foreign;
  private ClassSymbol[string] _classes;        /// Top-level classes of the program
  private ClassSymbol[string] _libraryClasses;
  private bool[string] _imported;              /// Names of imported library classes
  private bool[string] _importedPackages;
  ClassSymbol[] all;                           /// Every declared class, surrounding ones first
  TypeSystem types;

  /// The D library is optional.
  this(SourceTree tree, DiagnosticBag diagnostics, DLibrary foreign = null) {
    _foreign = foreign;
    _tree = tree;
    _diagnostics = diagnostics;
    types = new TypeSystem(this);
    _importedPackages["java.lang"] = true;
  }

  private const(LibraryClass)* findEntry(string name) {
    if (_foreign !is null) {
      if (auto result = _foreign.find(name)) {
        return result;
      }
    }
    return findLibraryClass(name);
  }

  private bool isKnownPackage(string name) {
    return isLibraryPackage(name) || (_foreign !is null && _foreign.hasPackage(name));
  }

  /// Whether qualified names can start with this name.
  bool isPackageRoot(string name) {
    return name == "java" || name == "dlang" || (_foreign !is null && _foreign.hasPackageRoot(name));
  }

  /// Create the symbols of the program.
  void declareProgram() {
    foreach (node; _tree.imports) {
      addImport(node);
    }
    foreach (declaration; _tree.classes) {
      if (declaration.name in _classes) {
        _diagnostics.error(declaration.position, "The class '" ~ declaration.name ~ "' is already declared");
        continue;
      }
      _classes[declaration.name] = declare(declaration, null);
    }
  }

  private void addImport(ImportNode node) {
    if (node.isStatic) {
      _diagnostics.error(node.position, "Static imports are not supported");
      return;
    }
    if (node.isWildcard) {
      const name = node.names.join(".");
      if (!isKnownPackage(name)) {
        _diagnostics.error(node.position, "The package '" ~ name ~ "' is not supported");
      }
      _importedPackages[name] = true;
      return;
    }
    const packageName = node.names[0 .. $ - 1].join(".");
    const name = node.names[$ - 1];
    if (packageName == "java.util.Map" && name == "Entry") {
      _imported["Map.Entry"] = true;
      return;
    }
    auto known = findEntry(name);
    if (known is null || known.packageName != packageName) {
      _diagnostics.error(node.position, "The class '" ~ node.names.join(".") ~ "' is not supported");
      return;
    }
    _imported[name] = true;
  }

  // Declaration

  /// Create the symbol of a class and of its member classes.
  ClassSymbol declare(ClassDeclaration declaration, ClassSymbol enclosing, bool isLibrary = false,
    string packageName = null, bool isLocal = false) {
    if (enclosing !is null) {
      isLibrary = enclosing.isLibrary;
      packageName = enclosing.packageName;
    }
    auto symbol = new ClassSymbol;
    declaration.symbol = symbol;
    symbol.declaration = declaration;
    symbol.enclosing = enclosing;
    symbol.isLibrary = isLibrary;
    symbol.packageName = packageName;
    symbol.kind = declaration.kind;
    symbol.modifiers = declaration.modifiers;
    symbol.name = declaration.name;
    if (declaration.name.length == 0) {
      symbol.isAnonymous = true;
      symbol.modifiers |= Modifier.final_;
    }
    if (isLocal) {
      // Like javac: the first free number in front of the name, which is empty for anonymous classes
      const prefix = enclosing.qualifiedName ~ "$";
      const number = ++_localClasses.require(prefix ~ symbol.name, 0);
      symbol.qualifiedName = prefix ~ number.to!string ~ symbol.name;
    } else {
      symbol.qualifiedName = enclosing !is null ? enclosing.qualifiedName ~ "$" ~ symbol.name
        : packageName.length ? packageName ~ "." ~ symbol.name : symbol.name;
    }
    if (symbol.kind != ClassKind.class_ || (enclosing !is null && enclosing.isInterface)) {
      symbol.modifiers |= Modifier.static_;
    }
    if (symbol.kind == ClassKind.record_) {
      symbol.modifiers |= Modifier.final_;
    }
    if (symbol.kind == ClassKind.interface_) {
      symbol.modifiers |= Modifier.abstract_;
    }
    if (symbol.kind == ClassKind.enum_) {
      bool hasBodies;
      foreach (constant; declaration.enumConstants) {
        hasBodies |= (cast(NewExpression) constant.initializer).body_ !is null;
      }
      if (!hasBodies) {
        symbol.modifiers |= Modifier.final_;
      }
    }
    symbol.isStaticContext = enclosing is null || symbol.isStatic;
    symbol.outer = symbol.isStaticContext ? null : enclosing;
    all ~= symbol;

    foreach (member; declaration.members) {
      if (auto inner = cast(ClassDeclaration) member) {
        for (auto other = symbol; other !is null; other = other.enclosing) {
          if (other.name == inner.name) {
            _diagnostics.error(inner.position, "A class cannot have the same name as its surrounding class");
          }
        }
        if (inner.name in symbol.classes) {
          _diagnostics.error(inner.position, "The class '" ~ inner.name ~ "' is already declared");
        }
        symbol.classes[inner.name] = declare(inner, symbol, isLibrary, packageName);
      }
    }
    return symbol;
  }

  /// The same for a local or anonymous class.
  ClassSymbol declareLocal(ClassDeclaration declaration, ClassSymbol enclosing) {
    return declare(declaration, enclosing, false, null, true);
  }

  ClassSymbol library(string name) {
    auto result = findLibrary(name);
    assert(result !is null, name);
    completeHeader(result);
    return result;
  }

  private ClassSymbol findLibrary(string name) {
    if (auto known = name in _libraryClasses) {
      return *known;
    }
    auto entry = findEntry(name);
    if (entry is null) {
      return null;
    }
    auto diagnostics = new DiagnosticBag;
    auto tree = Parser((() @trusted => cast(Token[]) entry.tokens)(), diagnostics).parse();
    assert(!diagnostics.hasErrors, name ~ ": " ~ diagnostics.items.to!string);
    auto symbol = declare(tree.classes[0], null, true, entry.packageName);
    _libraryClasses[name] = symbol;
    return symbol;
  }

  // Names

  /// Find a class by its simple name, or return null.
  ClassSymbol find(string name, TypeScope place) {
    for (auto locals = place.locals; locals !is null; locals = locals.parent) {
      if (auto known = name in locals.classes) {
        return *known;
      }
    }
    for (auto owner = place.owner; owner !is null; owner = owner.enclosing) {
      if (owner.name == name && !owner.isAnonymous) {
        return owner;
      }
      if (auto result = findMemberClass(owner, name)) {
        return result;
      }
      for (auto locals = owner.localScope; locals !is null; locals = locals.parent) {
        if (auto known = name in locals.classes) {
          return *known;
        }
      }
    }
    const isLibrary = place.owner !is null && place.owner.isLibrary;
    if (!isLibrary) {
      if (auto known = name in _classes) {
        return *known;
      }
      if (name == "Entry" && "Map.Entry" in _imported) {
        return findMemberClass(library("Map"), name);
      }
    }
    auto entry = findEntry(name);
    if (entry is null || (!isLibrary && name !in _imported && entry.packageName !in _importedPackages)) {
      return null;
    }
    auto result = findLibrary(name);
    return isLibrary || (result.modifiers & Modifier.public_) ? result : null;
  }

  ClassSymbol findMemberClass(ClassSymbol owner, string name) {
    if (auto known = name in owner.classes) {
      return *known;
    }
    // While the header is being resolved, inherited classes are not known yet
    if (owner.headerState != 2) {
      return null;
    }
    if (owner.superclass !is null) {
      if (auto result = findMemberClass(owner.superclass.symbol, name)) {
        return result;
      }
    }
    foreach (base; owner.interfaces) {
      if (auto result = findMemberClass(base.symbol, name)) {
        return result;
      }
    }
    return null;
  }

  /// Resolve a type as written in the source. Reports unknown names.
  Type resolve(TypeNode node, TypeScope place) {
    Type result;
    if (node.kind == TypeKind.class_) {
      result = resolveClass(node, place);
    } else if (node.kind == TypeKind.wildcard) {
      return Type.wildcard(node.bound is null ? null : resolve(node.bound, place), node.isSuper);
    } else if (node.kind == TypeKind.any) {
      _diagnostics.error(node.position, "'var' is not possible here");
      return errorType;
    } else {
      result = primitiveType(node.kind);
    }
    foreach (_; 0 .. node.dimensions) {
      result = Type.arrayOf(result);
    }
    return result;
  }

  private Type resolveClass(TypeNode node, TypeScope place) {
    auto names = node.names;
    if (names.length == 1) {
      if (auto variable = names[0] in place.variables) {
        return *variable;
      }
      for (auto owner = place.owner; owner !is null; owner = owner.enclosing) {
        foreach (parameter; owner.parameters) {
          if (parameter.name == names[0]) {
            return Type.of(parameter);
          }
        }
        if (auto variable = names[0] in owner.scopeVariables) {
          return *variable;
        }
      }
    }

    // Qualified names start with a package or a class
    ClassSymbol symbol;
    foreach_reverse (length; 1 .. names.length) {
      const packageName = names[0 .. length].join(".");
      if (isKnownPackage(packageName)) {
        auto entry = findEntry(names[length]);
        if (entry !is null && entry.packageName == packageName) {
          symbol = findLibrary(names[length]);
          names = names[length .. $];
        }
        break;
      }
    }
    if (symbol is null) {
      symbol = find(names[0], place);
    }
    if (symbol is null) {
      _diagnostics.error(node.position, unknownClass(names[0], place));
      return errorType;
    }
    foreach (name; names[1 .. $]) {
      completeHeader(symbol);
      auto member = findMemberClass(symbol, name);
      if (member is null) {
        _diagnostics.error(node.position, "The class '" ~ symbol.name ~ "' has no class '" ~ name ~ "'");
        return errorType;
      }
      symbol = member;
    }
    resolveParameters(symbol);
    if (node.arguments.length == 0) {
      return Type.of(symbol);
    }
    if (node.arguments.length != symbol.parameters.length) {
      _diagnostics.error(node.position, symbol.parameters.length == 0
          ? "The class '" ~ symbol.name ~ "' has no type parameters"
          : "The class '" ~ symbol.name ~ "' needs " ~ symbol.parameters.length.to!string ~ " type argument(s)");
      return errorType;
    }
    Type[] arguments;
    foreach (argument; node.arguments) {
      auto type = resolve(argument, place);
      if (type.isPrimitive) {
        _diagnostics.error(argument.position, "Type arguments cannot be primitive, use '"
            ~ TypeSystem.boxName(type.kind) ~ "' instead of '" ~ type.toString ~ "'");
        type = errorType;
      }
      arguments ~= type;
    }
    return Type.of(symbol, arguments);
  }

  /// Explains why a class cannot be used.
  string unknownClass(string name, TypeScope place) {
    auto entry = findEntry(name);
    if (entry !is null && entry.packageName != "java.lang" && (findLibrary(name).modifiers & Modifier.public_)) {
      return "Unknown class '" ~ name ~ "', add 'import " ~ entry.packageName ~ "." ~ name ~ ";'";
    }
    return "Unknown class '" ~ name ~ "'";
  }

  // Headers

  private TypeScope scopeOf(ClassSymbol symbol) {
    return TypeScope(symbol, null, null);
  }

  private void resolveParameters(ClassSymbol symbol) {
    if (symbol.parameters.length || symbol.declaration.typeParameters.length == 0) {
      return;
    }
    symbol.parameters = declareParameters(symbol.declaration.typeParameters);
    resolveBounds(symbol.parameters, symbol.declaration.typeParameters, scopeOf(symbol));
  }

  TypeVariable[] declareParameters(TypeParameterNode[] nodes) {
    TypeVariable[] result;
    foreach (node; nodes) {
      foreach (other; result) {
        if (other.name == node.name) {
          _diagnostics.error(node.position, "The type parameter '" ~ node.name ~ "' is already declared");
        }
      }
      result ~= new TypeVariable(node.name);
    }
    return result;
  }

  void resolveBounds(TypeVariable[] variables, TypeParameterNode[] nodes, TypeScope place) {
    foreach (i, node; nodes) {
      Type[] bounds;
      foreach (bound; node.bounds) {
        auto type = resolve(bound, place);
        if (type.isVariable) {
          // Only earlier parameters, so that there is no cycle
          bool isEarlier = !variables.canFind!(v => v is type.variable);
          foreach (other; variables[0 .. i]) {
            isEarlier |= other is type.variable;
          }
          if (!isEarlier) {
            _diagnostics.error(bound.position, "The bound refers to a later type parameter");
            continue;
          }
        } else if (!type.isClass) {
          if (!type.isError) {
            _diagnostics.error(bound.position, "The bound has to be a class or interface");
          }
          continue;
        }
        bounds ~= type;
      }
      variables[i].bounds = bounds;
    }
  }

  void completeHeader(ClassSymbol symbol) {
    if (symbol.headerState) {
      return;
    }
    symbol.headerState = 1;
    auto declaration = symbol.declaration;
    if (symbol.enclosing !is null && symbol.enclosing.headerState == 0) {
      completeHeader(symbol.enclosing);
    }
    resolveParameters(symbol);
    const isRoot = symbol.isLibrary && symbol.name == "Object";
    if (symbol.isAnonymous) {
      // The analyzer has set the supertypes
      symbol.headerState = 2;
      if (symbol.superclass is null) {
        symbol.superclass = types.object;
      }
      return;
    }

    auto place = scopeOf(symbol);
    if (declaration.superclass !is null) {
      auto type = resolve(declaration.superclass, place);
      if (type.isClass && checkSupertype(symbol, type, declaration.superclass.position)) {
        if (type.symbol.isInterface) {
          _diagnostics.error(declaration.superclass.position, "'" ~ type.symbol.name
              ~ "' is an interface, use 'implements'");
        } else if (type.symbol.isFinal || type.symbol.kind != ClassKind.class_ || isReserved(symbol, type.symbol)) {
          _diagnostics.error(declaration.superclass.position, "The class '" ~ type.symbol.name ~ "' cannot be extended");
        } else {
          symbol.superclass = type;
        }
      }
    }
    foreach (node; declaration.interfaces) {
      auto type = resolve(node, place);
      if (type.isClass && checkSupertype(symbol, type, node.position)) {
        if (!type.symbol.isInterface) {
          _diagnostics.error(node.position, "'" ~ type.symbol.name ~ "' is not an interface");
        } else {
          symbol.interfaces ~= type;
        }
      }
    }
    // Members of the base classes are visible from now on
    symbol.headerState = 2;
    if (symbol.superclass is null && !isRoot && !symbol.isInterface) {
      switch (symbol.kind) with (ClassKind) {
        case enum_: symbol.superclass = types.named("Enum", [Type.of(symbol)]); break;
        case record_: symbol.superclass = types.named("Record"); break;
        default: symbol.superclass = types.object;
      }
    }
    foreach (node; declaration.permits) {
      auto type = resolve(node, place);
      if (type.isClass) {
        symbol.permitted ~= type.symbol;
      }
    }
  }

  private static bool isReserved(ClassSymbol symbol, ClassSymbol base) {
    return !symbol.isLibrary && base.isLibrary && (base.name == "Enum" || base.name == "Record");
  }

  private bool checkSupertype(ClassSymbol symbol, Type type, Position position) {
    auto base = type.symbol;
    completeHeader(base);
    if (base.headerState == 1 || base.isSubclassOf(symbol)) {
      // Surrounding classes are in progress as well, but only real cycles matter
      if (base.headerState != 1 || base is symbol || !isEnclosing(base, symbol)) {
        _diagnostics.error(position, "The class '" ~ symbol.name ~ "' cannot depend on itself");
        return false;
      }
    }
    if ((base.modifiers & Modifier.sealed_) && !symbol.isLibrary) {
      if (base.declaration.permits.length == 0) {
        if (!base.permitted.canFind!(c => c is symbol)) {
          base.permitted ~= symbol;
        }
      } else if (!isPermitted(base, symbol)) {
        _diagnostics.error(position, "The sealed class '" ~ base.name ~ "' does not permit '" ~ symbol.name ~ "'");
      }
      if (!symbol.isFinal && !(symbol.modifiers & (Modifier.sealed_ | Modifier.nonSealed))) {
        _diagnostics.error(symbol.declaration.position, "A subclass of a sealed class has to be final, sealed or non-sealed");
      }
    }
    return true;
  }

  private static bool isEnclosing(ClassSymbol outer, ClassSymbol inner) {
    for (auto item = inner; item !is null; item = item.enclosing) {
      if (item is outer) {
        return true;
      }
    }
    return false;
  }

  private static bool isPermitted(ClassSymbol base, ClassSymbol symbol) {
    foreach (node; base.declaration.permits) {
      if (node.names[$ - 1] == symbol.name) {
        return true;
      }
    }
    return false;
  }

  // Members

  void completeMembers(ClassSymbol symbol) {
    if (symbol.hasMembers) {
      return;
    }
    completeHeader(symbol);
    if (symbol.hasMembers) {
      return;
    }
    symbol.hasMembers = true;
    if (symbol.superclass !is null) {
      completeMembers(symbol.superclass.symbol);
    }
    foreach (base; symbol.interfaces) {
      completeMembers(base.symbol);
    }
    auto declaration = symbol.declaration;
    if (symbol.kind == ClassKind.record_) {
      addRecordMembers(symbol);
    } else if (symbol.kind == ClassKind.enum_) {
      addEnumMembers(symbol);
    }
    foreach (member; declaration.members) {
      if (auto field = cast(FieldDeclaration) member) {
        declareField(symbol, field);
      } else if (auto method = cast(MethodDeclaration) member) {
        declareMethod(symbol, method);
      }
    }
    if (symbol.constructors.length == 0 && !symbol.isInterface && !symbol.isAnonymous) {
      auto constructor = new MethodSymbol;
      constructor.name = "<init>";
      constructor.owner = symbol;
      constructor.isConstructor = true;
      constructor.returnType = voidType;
      constructor.modifiers = symbol.kind == ClassKind.enum_ ? Modifier.private_ : Modifier.public_;
      symbol.constructors ~= constructor;
      symbol.methodList ~= constructor;
    }
  }

  private void declareField(ClassSymbol symbol, FieldDeclaration node) {
    auto field = new FieldSymbol;
    node.symbol = field;
    field.declaration = node;
    field.name = node.name;
    field.owner = symbol;
    field.modifiers = node.modifiers;
    if (symbol.isInterface) {
      field.modifiers |= Modifier.public_ | Modifier.static_ | Modifier.final_;
    }
    if (node.modifiers & (Modifier.abstract_ | Modifier.native_ | Modifier.default_)) {
      _diagnostics.error(node.position, "This modifier is not possible for fields");
    }
    field.type = resolve(node.typeNode, scopeOf(symbol));
    if (field.isStatic) {
      checkStaticType(symbol, field.type, node.position);
    }
    if (node.name in symbol.fields) {
      _diagnostics.error(node.position, "The field '" ~ node.name ~ "' is already declared");
      return;
    }
    if (symbol.kind == ClassKind.record_ && !field.isStatic && !symbol.declaration.components.canFind!(c => c.name == node.name)) {
      _diagnostics.error(node.position, "A record cannot have further instance fields");
    }
    symbol.fields[node.name] = field;
    symbol.fieldList ~= field;
  }

  private void checkStaticType(ClassSymbol symbol, Type type, Position position) {
    if (type.isVariable && symbol.parameters.canFind!(p => p is type.variable)) {
      _diagnostics.error(position, "A static member cannot use the type parameter '" ~ type.variable.name ~ "'");
    }
  }

  private void declareMethod(ClassSymbol symbol, MethodDeclaration node) {
    auto method = new MethodSymbol;
    method.declaration = node;
    method.name = node.isConstructor ? "<init>" : node.name;
    method.owner = symbol;
    method.modifiers = node.modifiers;
    method.isConstructor = node.isConstructor;
    method.isVariadic = node.isVariadic;
    if (symbol.isInterface) {
      if (!(node.modifiers & Modifier.private_)) {
        method.modifiers |= Modifier.public_;
      }
      if (node.body_ is null) {
        method.modifiers |= Modifier.abstract_;
      } else if (!(node.modifiers & (Modifier.default_ | Modifier.static_ | Modifier.private_))) {
        _diagnostics.error(node.position, "An interface method with a body has to be default, static or private");
      }
    } else if (!node.isConstructor) {
      checkBody(node);
    }

    auto place = scopeOf(symbol);
    method.typeParameters = declareParameters(node.typeParameters);
    foreach (variable; method.typeParameters) {
      place.variables[variable.name] = Type.of(variable);
    }
    resolveBounds(method.typeParameters, node.typeParameters, place);
    if (node.isCompact) {
      node.parameters = symbol.declaration.components;
    }
    foreach (parameter; node.parameters) {
      auto type = resolve(parameter.typeNode, place);
      if (method.isStatic) {
        checkStaticType(symbol, type, parameter.position);
      }
      method.parameterTypes ~= type;
    }
    method.returnType = node.isConstructor ? voidType : resolve(node.returnType, place);
    if (method.isStatic) {
      checkStaticType(symbol, method.returnType, node.position);
    }
    foreach (exception; node.exceptions) {
      auto type = resolve(exception, place);
      if (type.isError) {
        continue;
      }
      if (types.isSubtype(type, types.named("Throwable"))) {
        method.exceptions ~= type;
      } else {
        _diagnostics.error(exception.position, "'" ~ type.toString ~ "' is not an exception");
      }
    }

    foreach (other; node.isConstructor ? symbol.constructors : symbol.methods.get(node.name, null)) {
      if (haveSameErasure(other, method)) {
        _diagnostics.error(node.position, "The " ~ (node.isConstructor ? "constructor" : "method") ~ " '"
            ~ method.signature ~ "' is already declared");
        return;
      }
    }
    symbol.methodList ~= method;
    if (node.isConstructor) {
      symbol.constructors ~= method;
    } else {
      symbol.methods[node.name] ~= method;
    }
  }

  private void checkBody(MethodDeclaration node) {
    const isAbstract = (node.modifiers & Modifier.abstract_) != 0;
    if (node.modifiers & Modifier.default_) {
      _diagnostics.error(node.position, "Only interfaces can have default methods");
    } else if (isAbstract && node.body_ !is null) {
      _diagnostics.error(node.position, "An abstract method cannot have a body");
    } else if (isAbstract && (node.modifiers & (Modifier.static_ | Modifier.final_ | Modifier.private_))) {
      _diagnostics.error(node.position, "An abstract method cannot be static, final or private");
    } else if (!isAbstract && node.body_ is null && !(node.modifiers & Modifier.native_)) {
      _diagnostics.error(node.position, "The method '" ~ node.name ~ "' needs a body or the modifier 'abstract'");
    }
  }

  private bool haveSameErasure(MethodSymbol x, MethodSymbol y) {
    if (x.parameterTypes.length != y.parameterTypes.length) {
      return false;
    }
    foreach (i, type; x.parameterTypes) {
      if (type.isError || y.parameterTypes[i].isError
          || !types.isSame(types.erasure(type), types.erasure(y.parameterTypes[i]))) {
        return false;
      }
    }
    return true;
  }

  /// Members that the compiler writes are easier to read as source code.
  private void addGenerated(ClassSymbol symbol, string source) {
    auto diagnostics = new DiagnosticBag;
    auto tokens = Lexer(source, diagnostics).tokenize();
    foreach (ref token; tokens) {
      token.position = symbol.declaration.position;
    }
    auto count = symbol.declaration.members.length;
    Parser(tokens, diagnostics).parseMembers(symbol.declaration);
    assert(!diagnostics.hasErrors, source ~ diagnostics.items.to!string);
  }

  private void addEnumMembers(ClassSymbol symbol) {
    string names;
    foreach (constant; symbol.declaration.enumConstants) {
      names ~= constant.name ~ ",";
    }
    const name = symbol.name;
    addGenerated(symbol, "private static final " ~ name ~ "[] $VALUES = {" ~ names ~ "};"
        ~ "public static " ~ name ~ "[] values() { return $VALUES.clone(); }"
        ~ "public static " ~ name ~ " valueOf(String name) { return Enum.$find($VALUES, name, \""
        ~ symbol.qualifiedName ~ "\"); }");
    // The array has to exist before static initializers use values(), but after the constants
    const count = symbol.declaration.enumConstants.length;
    auto members = symbol.declaration.members;
    Member values;
    size_t position;
    foreach (i, member; members) {
      auto field = cast(FieldDeclaration) member;
      if (field !is null && field.name == "$VALUES") {
        values = member;
        position = i;
      }
    }
    symbol.declaration.members = members[0 .. count] ~ values ~ members[count .. position] ~ members[position + 1 .. $];
  }

  private void addRecordMembers(ClassSymbol symbol) {
    auto declaration = symbol.declaration;
    bool[string] methods;
    MethodDeclaration compact;
    bool hasCanonical;
    foreach (member; declaration.members) {
      if (auto method = cast(MethodDeclaration) member) {
        if (!method.isConstructor) {
          methods[method.name ~ "/" ~ method.parameters.length.to!string] = true;
        } else if (method.isCompact) {
          compact = method;
        } else if (method.parameters.length == declaration.components.length) {
          bool isCanonical = true;
          foreach (i, parameter; method.parameters) {
            isCanonical &= parameter.typeNode.names == declaration.components[i].typeNode.names
              && parameter.typeNode.kind == declaration.components[i].typeNode.kind
              && parameter.typeNode.dimensions == declaration.components[i].typeNode.dimensions;
          }
          hasCanonical |= isCanonical;
        }
      }
    }

    FieldDeclaration[] fields;
    string assignments, texts, comparisons, hashes;
    foreach (i, component; declaration.components) {
      auto field = new FieldDeclaration;
      field.position = component.position;
      field.modifiers = Modifier.private_ | Modifier.final_;
      field.typeNode = component.typeNode;
      field.name = component.name;
      fields ~= field;
      const name = component.name;
      assignments ~= "this." ~ name ~ " = " ~ name ~ ";";
      texts ~= ` + "` ~ (i ? ", " : "") ~ name ~ `=" + this.` ~ name;
      comparisons ~= " && java.util.Objects.equals(this." ~ name ~ ", $other." ~ name ~ ")";
      hashes ~= "$result = $result * 31 + java.util.Objects.hashCode(this." ~ name ~ ");";
      if (name ~ "/0" !in methods) {
        auto accessor = new MethodDeclaration;
        accessor.position = component.position;
        accessor.modifiers = Modifier.public_;
        accessor.name = name;
        accessor.returnType = component.typeNode;
        auto self = new ThisExpression;
        self.position = component.position;
        auto access = new FieldExpression;
        access.position = component.position;
        access.target = self;
        access.name = name;
        auto result = new ReturnStatement;
        result.position = component.position;
        result.value = access;
        accessor.body_ = new BlockStatement;
        accessor.body_.position = accessor.body_.end = component.position;
        accessor.body_.statements = [result];
        declaration.members ~= accessor;
      }
    }

    string source;
    if ("toString/0" !in methods) {
      source ~= `public String toString() { return "` ~ symbol.name ~ `["` ~ texts ~ ` + "]"; }`;
    }
    if ("equals/1" !in methods) {
      source ~= "public boolean equals(Object $object) { return $object instanceof " ~ symbol.name ~ " $other"
        ~ comparisons ~ "; }";
    }
    if ("hashCode/0" !in methods) {
      source ~= "public int hashCode() { int $result = 0; " ~ hashes ~ " return $result; }";
    }
    addGenerated(symbol, source);
    if (compact is null && !hasCanonical) {
      compact = new MethodDeclaration;
      compact.position = declaration.position;
      compact.modifiers = Modifier.public_;
      compact.isConstructor = true;
      compact.isCompact = true;
      compact.name = declaration.name;
      compact.body_ = new BlockStatement;
      compact.body_.position = compact.body_.end = declaration.position;
      declaration.members ~= compact;
    }
    if (compact !is null) {
      // The fields are assigned at the end, from the possibly changed parameters
      auto temporary = new ClassDeclaration;
      temporary.name = "$";
      auto diagnostics = new DiagnosticBag;
      auto tokens = Lexer("$() {" ~ assignments ~ "}", diagnostics).tokenize();
      foreach (ref token; tokens) {
        token.position = compact.body_.end;
      }
      auto members = Parser(tokens, diagnostics).parseMembers(temporary);
      compact.body_.statements ~= (cast(MethodDeclaration) members[0]).body_.statements;
    }
    declaration.members = (() @trusted => cast(Member[]) fields)() ~ declaration.members;
  }

  // Lookup

  FieldSymbol findField(ClassSymbol symbol, string name) {
    completeMembers(symbol);
    if (auto known = name in symbol.fields) {
      return *known;
    }
    foreach (base; symbol.interfaces) {
      if (auto result = findField(base.symbol, name)) {
        return result;
      }
    }
    return symbol.superclass is null ? null : findField(symbol.superclass.symbol, name);
  }

  /// All methods with this name, without the overridden ones.
  MethodSymbol[] findMethods(Type type, string name) {
    MethodSymbol[] result;
    ClassSymbol[] visited;
    void search(ClassSymbol symbol) {
      foreach (known; visited) {
        if (known is symbol) {
          return;
        }
      }
      visited ~= symbol;
      completeMembers(symbol);
      foreach (method; symbol.methods.get(name, null)) {
        bool isHidden;
        foreach (known; result) {
          isHidden |= overrides(known, method);
        }
        if (!isHidden) {
          result ~= method;
        }
      }
      if (symbol.superclass !is null) {
        search(symbol.superclass.symbol);
      }
      foreach (base; symbol.interfaces) {
        search(base.symbol);
      }
    }

    switch (type.kind) with (TypeKind) {
      case class_:
        search(type.symbol);
        break;
      case variable:
        foreach (bound; type.variable.bounds) {
          foreach (method; findMethods(bound, name)) {
            if (!result.canFind!(m => m is method)) {
              result ~= method;
            }
          }
        }
        break;
      default:
    }
    // Interfaces and arrays have the methods of Object as well
    search(library("Object"));
    return result;
  }

  /// Whether `method` has the signature of `base`, which is declared in a supertype.
  bool overrides(MethodSymbol method, MethodSymbol base) {
    if (method is base) {
      return true;
    }
    if (method.name != base.name || method.parameterTypes.length != base.parameterTypes.length || base.isPrivate
        || method.isConstructor) {
      return false;
    }
    auto site = types.asSuper(method.owner.thisType, base.owner);
    if (site is null) {
      // Both are inherited from unrelated interfaces
      return haveSameErasure(method, base);
    }
    return overridesIn(method, base, site);
  }

  private bool overridesIn(MethodSymbol method, MethodSymbol base, Type site) {
    Type[] own;
    foreach (parameter; method.typeParameters) {
      own ~= Type.of(parameter);
    }
    foreach (i, type; base.parameterTypes) {
      auto expected = types.substitute(type, base.owner.parameters, site.arguments);
      if (base.typeParameters.length == method.typeParameters.length) {
        expected = types.substitute(expected, base.typeParameters, own);
      }
      auto actual = method.parameterTypes[i];
      if (actual.isPrimitive != expected.isPrimitive) {
        return false;
      }
      if (!types.isSame(actual, expected) && !types.isSame(actual, types.erasure(type))) {
        return false;
      }
    }
    return true;
  }

  /// The method that runs when `method` is called on an instance of `symbol`, or null.
  MethodSymbol implementationOf(ClassSymbol symbol, MethodSymbol method) {
    for (auto item = symbol; item !is null; item = item.superclass is null ? null : item.superclass.symbol) {
      completeMembers(item);
      foreach (candidate; item.methods.get(method.name, null)) {
        if (!candidate.isAbstract && !candidate.isStatic && matches(symbol, candidate, method)) {
          return candidate;
        }
      }
    }
    MethodSymbol result;
    void search(ClassSymbol item) {
      foreach (base; item.interfaces) {
        foreach (candidate; base.symbol.methods.get(method.name, null)) {
          if (!candidate.isAbstract && !candidate.isStatic && matches(symbol, candidate, method)
              && (result is null || candidate.owner.isSubclassOf(result.owner))) {
            result = candidate;
          }
        }
        search(base.symbol);
      }
      if (item.superclass !is null) {
        search(item.superclass.symbol);
      }
    }
    search(symbol);
    return result;
  }

  /// A method may implement one from an unrelated interface, seen from a common subclass.
  private bool matches(ClassSymbol symbol, MethodSymbol candidate, MethodSymbol method) {
    if (candidate is method) {
      return true;
    }
    if (candidate.parameterTypes.length != method.parameterTypes.length) {
      return false;
    }
    if (candidate.owner.isSubclassOf(method.owner)) {
      return overrides(candidate, method);
    }
    auto self = symbol.thisType;
    auto site = types.asSuper(self, method.owner);
    auto own = types.asSuper(self, candidate.owner);
    if (site is null || own is null) {
      return false;
    }
    foreach (i, type; candidate.parameterTypes) {
      auto actual = types.substitute(type, candidate.owner.parameters, own.arguments);
      auto expected = types.substitute(method.parameterTypes[i], method.owner.parameters, site.arguments);
      if (actual.isPrimitive != expected.isPrimitive || !types.isSame(types.erasure(actual), types.erasure(expected))) {
        return false;
      }
    }
    return true;
  }
}
