module uim.compilers.java.domain.services.analyzer;

import std.algorithm : canFind, startsWith;
import std.conv : to;
import uim.compilers.java.domain.enumerations;
import arithmetic = uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.classtable;
import uim.compilers.java.domain.services.flowanalyzer;
import uim.compilers.java.domain.services.typesystem;
import uim.compilers.java.domain.types;

@safe:

/// Classes and methods that the program needs, input of the code generator.
struct AnalyzedProgram {
  ClassSymbol[] classes;       /// Used classes, base classes first
  MethodSymbol[] methods;      /// Methods with a body or native implementation
  MethodSymbol[] virtualCalls; /// Methods that are called on instances of possibly different classes
  LambdaExpression[] lambdas;
  MethodSymbol main;
  MethodSymbol describe;       /// Throwable.toString(), for uncaught exceptions
}

/// Classes that the virtual machine creates itself
immutable string[] machineClasses = [
  "Object", "String", "Boolean", "Byte", "Short", "Character", "Integer", "Long", "Float", "Double", "Class",
  "ArithmeticException", "ArrayIndexOutOfBoundsException", "ArrayStoreException", "ClassCastException",
  "IllegalArgumentException", "IndexOutOfBoundsException", "NegativeArraySizeException", "NullPointerException", "NumberFormatException",
  "StringIndexOutOfBoundsException", "StackOverflowError", "IllegalFormatException"
];

/**
 * Checks names and types, and annotates the syntax tree for the code generator.
 *
 * All classes of the program are analyzed. Methods of the library only are when
 * the program can reach them, which keeps the compilation of small programs fast.
 */
final class Analyzer {
  private enum maxClasses = 1000;

  private SourceTree _tree;
  private ClassTable _table;
  private TypeSystem _types;
  private DiagnosticBag _diagnostics;
  private AnalyzedProgram _program;

  // Work that is found during the analysis
  private MethodSymbol[] _queuedMethods;
  private ClassSymbol[] _queuedClasses;
  private ClassSymbol[] _instantiated; /// Used classes and interfaces of lambdas
  private bool[ClassSymbol] _lambdaInterfaces;

  // Position in the program
  private ClassSymbol _class;
  private FunctionContext _function;
  private LocalScope _scope;
  private Type[string] _variables;
  private JumpTarget[] _targets;

  private struct JumpTarget {
    Statement statement;
    string label;
    SwitchBody body_;
    bool isLoop;
  }

  private struct CapturedUse {
    Position position;
    LocalSymbol variable;
  }

  private CapturedUse[] _capturedUses;

  this(SourceTree tree, ClassTable table, DiagnosticBag diagnostics) {
    _tree = tree;
    _table = table;
    _types = table.types;
    _diagnostics = diagnostics;
  }

  /// Analyze the whole program. The result is only valid without errors.
  AnalyzedProgram analyze() {
    _table.declareProgram();
    foreach (name; machineClasses) {
      use(_table.library(name));
    }
    _program.describe = method("Throwable", "toString");
    auto classes = _table.all.dup;
    ClassSymbol[] own;
    foreach (symbol; classes) {
      if (!symbol.isLibrary) {
        own ~= symbol;
      }
    }
    if (own.length > maxClasses) {
      _diagnostics.error(own[maxClasses].declaration.position, "The program has too many classes");
      return _program;
    }
    foreach (symbol; own) {
      _table.completeHeader(symbol);
    }
    foreach (symbol; own) {
      _table.completeMembers(symbol);
    }
    foreach (symbol; own) {
      analyzeClass(symbol);
    }
    findMain(own);
    analyzeQueue();
    foreach (item; _capturedUses) {
      if (item.variable.isReassigned) {
        _diagnostics.error(item.position, "The variable '" ~ item.variable.name
            ~ "' is used in a lambda or inner class, so it must not be changed after its first assignment");
      }
    }
    return _program;
  }

  /// The analysis of a method can find further ones.
  private void analyzeQueue() {
    while (_queuedClasses.length || _queuedMethods.length) {
      if (_queuedClasses.length) {
        auto symbol = _queuedClasses[$ - 1];
        _queuedClasses.length--;
        analyzeInitializers(symbol);
      } else {
        auto method = _queuedMethods[$ - 1];
        _queuedMethods.length--;
        analyzeMethod(method);
      }
    }
  }

  /// Analyze every library class completely, to find mistakes in the library.
  version (unittest) void analyzeLibrary(string[] names) {
    void require(ClassSymbol symbol) @safe {
      use(symbol);
      _table.completeMembers(symbol);
      checkMembers(symbol);
      foreach (method; symbol.methodList) {
        call(method);
      }
      foreach (inner; symbol.classes) {
        require(inner);
      }
    }
    foreach (name; names) {
      require(_table.library(name));
    }
    analyzeQueue();
  }

  private void findMain(ClassSymbol[] classes) {
    foreach (symbol; classes) {
      foreach (method; symbol.methods.get("main", null)) {
        if (method.isStatic && method.returnType.isVoid && method.parameterTypes.length == 1
            && method.parameterTypes[0].isArray && method.parameterTypes[0].element.isString) {
          _program.main = method;
          return;
        }
      }
    }
    _diagnostics.error(Position(1, 1), "The program needs a method 'public static void main(String[] args)'");
  }

  // Reachability

  private void use(ClassSymbol symbol) {
    if (symbol.isUsed) {
      return;
    }
    symbol.isUsed = true;
    if (symbol.isLibrary && symbol.packageName != "dlang" && !symbol.packageName.startsWith("java.") || symbol.name == "DObject") {
      // D code can throw it
      use(_table.library("DException"));
    }
    _table.completeMembers(symbol);
    if (symbol.superclass !is null) {
      use(symbol.superclass.symbol);
    }
    foreach (base; symbol.interfaces) {
      use(base.symbol);
    }
    _program.classes ~= symbol;
    if (symbol.isLibrary) {
      _queuedClasses ~= symbol;
    }
    if (!symbol.isInterface) {
      instantiate(symbol);
    }
  }

  private void instantiate(ClassSymbol symbol) {
    _instantiated ~= symbol;
    foreach (method; _program.virtualCalls) {
      requireImplementation(symbol, method);
    }
  }

  /// Method that runs for an instance of a class, or for a lambda of an interface.
  static MethodSymbol implementation(ClassTable table, ClassSymbol symbol, MethodSymbol method) {
    if (!symbol.isSubclassOf(method.owner)) {
      return symbol.isInterface && method.owner.name == "Object" && method.owner.isLibrary ? method : null;
    }
    auto result = table.implementationOf(symbol, method);
    if (result is null && TypeSystem.isObjectMethod(method)) {
      foreach (candidate; table.library("Object").methods[method.name]) {
        return candidate;
      }
    }
    return result;
  }

  private void requireImplementation(ClassSymbol symbol, MethodSymbol method) {
    if (auto found = implementation(_table, symbol, method)) {
      queue(found);
    }
  }

  private void queue(MethodSymbol method) {
    if (method.isQueued || method.isAbstract) {
      return;
    }
    method.isQueued = true;
    if (method.owner.isLibrary) {
      _program.methods ~= method;
      if (method.declaration !is null) {
        _queuedMethods ~= method;
      } else {
        checkImplicitConstructor(method.owner, Position.init);
      }
    }
  }

  private void call(MethodSymbol method, bool isDirect = false) {
    queue(method);
    if (method.isStatic || method.isConstructor) {
      use(method.owner);
    }
    if (method.isDirect || isDirect || method.isCalled) {
      return;
    }
    method.isCalled = true;
    method.selector = cast(int) _program.virtualCalls.length;
    _program.virtualCalls ~= method;
    foreach (symbol; _instantiated) {
      requireImplementation(symbol, method);
    }
  }

  // Classes

  private TypeScope place() {
    return TypeScope(_class, _scope, _variables);
  }

  private Type resolve(TypeNode node) {
    return _table.resolve(node, place);
  }

  private void error(Position position, string message) {
    _diagnostics.error(position, message);
  }

  /// Scope with the fields of a class and everything around it.
  private static LocalScope classScope(ClassSymbol symbol) {
    return new LocalScope(symbol.localScope !is null ? symbol.localScope
        : symbol.enclosing !is null ? classScope(symbol.enclosing) : null, symbol);
  }

  /// Run an action in the context of another class or function.
  private void within(ClassSymbol symbol, FunctionContext context, scope void delegate() @safe action) {
    auto savedClass = _class;
    auto savedFunction = _function;
    auto savedScope = _scope;
    auto savedVariables = _variables;
    auto savedTargets = _targets;
    scope (exit) {
      _class = savedClass;
      _function = savedFunction;
      _scope = savedScope;
      _variables = savedVariables;
      _targets = savedTargets;
    }
    _class = symbol;
    _function = context;
    _scope = classScope(symbol);
    _variables = symbol.scopeVariables;
    _targets = null;
    action();
  }

  private void analyzeClass(ClassSymbol symbol) {
    use(symbol);
    checkMembers(symbol);
    analyzeInitializers(symbol);
    foreach (method; symbol.methodList) {
      if (!method.isAbstract) {
        method.isQueued = true;
        _program.methods ~= method;
        if (method.declaration !is null) {
          analyzeMethod(method);
        } else {
          checkImplicitConstructor(symbol, symbol.declaration.position);
        }
      }
    }
    checkConstructorCalls(symbol);
    if (!_diagnostics.hasErrors) {
      FlowAnalyzer(_types, new DiagnosticBag).checkFinalFields(symbol, _diagnostics);
    }
  }

  /// Constructors must not call each other in a circle.
  private void checkConstructorCalls(ClassSymbol symbol) {
    foreach (constructor; symbol.constructors) {
      auto item = constructor;
      foreach (_; 0 .. symbol.constructors.length + 1) {
        item = calledConstructor(item);
        if (item is null) {
          break;
        }
        if (item is constructor) {
          error(constructor.declaration.position, "The constructor calls itself again and again");
          return;
        }
      }
    }
  }

  /// Constructor of the same class that is called with `this(...)`, or null.
  static MethodSymbol calledConstructor(MethodSymbol constructor) {
    if (constructor.declaration is null || !startsWithConstructorCall(constructor.declaration.body_)) {
      return null;
    }
    auto call = cast(CallExpression) (cast(ExpressionStatement) constructor.declaration.body_.statements[0]).expression;
    return call.name == "this" ? call.method : null;
  }

  private void checkImplicitConstructor(ClassSymbol symbol, Position position) {
    if (symbol.superclass is null) {
      return;
    }
    auto base = symbol.superclass.symbol;
    foreach (constructor; base.constructors) {
      if (constructor.parameterTypes.length == 0 || (constructor.isVariadic && constructor.parameterTypes.length == 1)) {
        call(constructor);
        if (constructor.parameterTypes.length) {
          error(position, "Call the constructor of '" ~ base.name ~ "' explicitly");
        }
        return;
      }
    }
    error(position, "The class '" ~ base.name ~ "' has no constructor without parameters, call another one with 'super(...)'");
  }

  /// Check modifiers and overridden methods.
  private void checkMembers(ClassSymbol symbol) {
    auto position = symbol.declaration.position;
    if (symbol.isAbstract && symbol.isFinal && symbol.kind == ClassKind.class_) {
      error(position, "A class cannot be abstract and final");
    }
    foreach (method; symbol.methodList) {
      if (method.isConstructor || method.declaration is null) {
        continue;
      }
      if (method.isAbstract && !symbol.isAbstract && symbol.kind != ClassKind.enum_) {
        error(method.declaration.position, "The class '" ~ symbol.name ~ "' has an abstract method, so it has to be abstract too");
      }
      if ((method.modifiers & Modifier.native_) && !symbol.isLibrary) {
        error(method.declaration.position, "Native methods are not supported");
      }
      bool isOverride;
      void visit(ClassSymbol base) {
        foreach (other; base.methods.get(method.name, null)) {
          if (_table.overrides(method, other)) {
            isOverride = true;
            checkOverride(method, other);
          }
        }
        if (base.superclass !is null) {
          visit(base.superclass.symbol);
        }
        foreach (item; base.interfaces) {
          visit(item.symbol);
        }
      }
      if (symbol.superclass !is null) {
        visit(symbol.superclass.symbol);
      }
      foreach (item; symbol.interfaces) {
        visit(item.symbol);
      }
      if (symbol.isInterface && TypeSystem.isObjectMethod(method)) {
        isOverride = true;
      }
      if (symbol.kind == ClassKind.record_ && method.parameterTypes.length == 0 && method.name in symbol.fields) {
        isOverride = true;
      }
      if ((method.modifiers & Modifier.override_) && (!isOverride || method.isStatic)) {
        error(method.declaration.position, "The method '" ~ method.signature
            ~ "' has the annotation @Override, but does not override anything");
      }
    }
    if ((symbol.modifiers & Modifier.functional) && _types.functionOf(symbol.thisType) is null) {
      error(position, "'" ~ symbol.name ~ "' needs exactly one abstract method to be a functional interface");
    }
    if (!symbol.isAbstract) {
      checkImplementations(symbol);
    }
  }

  private void checkOverride(MethodSymbol method, MethodSymbol base) {
    const position = method.declaration.position;
    if (base.isStatic != method.isStatic) {
      error(position, "The method '" ~ method.signature ~ "' " ~ (base.isStatic ? "hides a static" : "cannot hide an instance")
          ~ " method of '" ~ base.owner.name ~ "'");
      return;
    }
    if (base.isStatic) {
      return;
    }
    if (base.modifiers & Modifier.final_) {
      error(position, "The method '" ~ base.signature ~ "' of '" ~ base.owner.name ~ "' is final and cannot be overridden");
    }
    static int visibility(uint modifiers) {
      return modifiers & Modifier.public_ ? 3 : modifiers & Modifier.protected_ ? 2 : modifiers & Modifier.private_ ? 0 : 1;
    }

    if (visibility(method.modifiers) < visibility(base.modifiers)) {
      error(position, "The method '" ~ method.signature ~ "' has to be "
          ~ (base.modifiers & Modifier.public_ ? "public" : "at least as visible") ~ " like the one in '" ~ base.owner.name ~ "'");
    }
    auto expected = _types.memberType(base.returnType, method.owner.thisType, base.owner);
    Type[] own;
    foreach (parameter; method.typeParameters) {
      own ~= Type.of(parameter);
    }
    if (base.typeParameters.length == own.length) {
      expected = _types.substitute(expected, base.typeParameters, own);
    }
    const fits = expected.isPrimitive || expected.isVoid ? method.returnType.kind == expected.kind || method.returnType.isError
      : method.returnType.isReference && _types.isSubtype(method.returnType, expected);
    if (!fits) {
      error(position, "The return type of '" ~ method.signature ~ "' has to be '" ~ expected.toString ~ "' like in '"
          ~ base.owner.name ~ "'");
    }
    foreach (exception; method.exceptions) {
      if (isChecked(exception) && !base.exceptions.canFind!(e => _types.isSubtype(exception, e))) {
        error(position, "The method '" ~ method.signature ~ "' cannot throw '" ~ exception.toString ~ "', because the one in '"
            ~ base.owner.name ~ "' does not");
      }
    }
  }

  private void checkImplementations(ClassSymbol symbol) {
    ClassSymbol[] visited;
    void visit(ClassSymbol base) {
      if (visited.canFind!(v => v is base)) {
        return;
      }
      visited ~= base;
      foreach (method; base.methodList) {
        if (!method.isAbstract || implementation(_table, symbol, method) !is null) {
          continue;
        }
        if (symbol.kind == ClassKind.enum_ && !symbol.isFinal) {
          continue; // The constants have to implement it
        }
        error(symbol.declaration.position, (symbol.isAnonymous ? "The anonymous class" : "The class '" ~ symbol.name ~ "'")
            ~ " has to implement '" ~ method.signature ~ "' of '" ~ base.name ~ "'");
      }
      if (base.superclass !is null) {
        visit(base.superclass.symbol);
      }
      foreach (item; base.interfaces) {
        visit(item.symbol);
      }
    }
    visit(symbol);
  }

  private bool isChecked(Type type) {
    return !type.isError && !_types.isSubtype(type, _types.named("RuntimeException"))
      && !_types.isSubtype(type, _types.named("Error"));
  }

  private FunctionContext contextFor(ClassSymbol symbol, MethodSymbol method, bool isStatic) {
    auto context = new FunctionContext;
    context.owner = symbol;
    context.method = method;
    context.isStatic = isStatic;
    context.holder = isStatic ? null : symbol;
    context.returnType = method is null ? voidType : method.returnType;
    return context;
  }

  private void analyzeInitializers(ClassSymbol symbol) {
    auto statics = contextFor(symbol, null, true);
    auto instances = contextFor(symbol, null, false);
    foreach (member; symbol.declaration.members) {
      const isStatic = (member.modifiers & Modifier.static_) != 0 || symbol.isInterface;
      auto context = isStatic ? statics : instances;
      if (auto field = cast(FieldDeclaration) member) {
        if (field.initializer !is null && field.symbol !is null) {
          within(symbol, context, () {
            checkInitializer(field.initializer, field.symbol.type);
          });
          FlowAnalyzer(_types, _diagnostics).checkExpression(field.initializer);
        }
      } else if (auto initializer = cast(InitializerDeclaration) member) {
        within(symbol, context, () {
          analyzeBlock(initializer.body_);
        });
        FlowAnalyzer(_types, _diagnostics).checkInitializer(initializer.body_);
      }
    }
  }

  private void analyzeMethod(MethodSymbol method) {
    auto declaration = method.declaration;
    if (declaration.body_ is null) {
      return;
    }
    auto context = contextFor(method.owner, method, method.isStatic);
    declaration.context = context;
    within(method.owner, context, () {
      _variables = _variables.dup;
      foreach (variable; method.typeParameters) {
        _variables[variable.name] = Type.of(variable);
      }
      _scope = new LocalScope(_scope);
      foreach (i, parameter; declaration.parameters) {
        auto local = declareLocal(parameter.name, method.parameterTypes[i], parameter.position, parameter.isFinal);
        local.hasInitializer = true;
        declaration.locals ~= local;
      }
      if (method.isConstructor && !startsWithConstructorCall(declaration.body_)
          && !(method.owner.superclass.symbol.isLibrary && method.owner.superclass.symbol.name == "Enum")) {
        checkImplicitConstructor(method.owner, declaration.position);
      }
      foreach (statement; declaration.body_.statements) {
        analyzeStatement(statement);
      }
    });
    FlowAnalyzer(_types, _diagnostics).checkMethod(method);
  }

  static bool startsWithConstructorCall(BlockStatement body_) {
    if (body_.statements.length == 0) {
      return false;
    }
    auto statement = cast(ExpressionStatement) body_.statements[0];
    auto first = statement is null ? null : cast(CallExpression) statement.expression;
    return first !is null && (first.name == "this" || first.name == "super");
  }

  // Variables

  private LocalSymbol declareLocal(string name, Type type, Position position, bool isFinal) {
    // Local variables cannot hide others of the same method, also not in lambdas
    for (auto item = _scope; item !is null && item.boundary is null; item = item.parent) {
      if (name in item.variables) {
        error(position, "The variable '" ~ name ~ "' is already declared");
        break;
      }
    }
    if (type.isVoid) {
      error(position, "A variable cannot have the type 'void'");
      type = errorType;
    }
    auto local = new LocalSymbol;
    local.name = name;
    local.type = type;
    local.position = position;
    local.owner = _function;
    local.isFinal = isFinal;
    _scope.variables[name] = local;
    return local;
  }

  /// Run an action with an own scope that contains some pattern variables.
  private void inScope(LocalSymbol[] bindings, scope void delegate() @safe action) {
    _scope = new LocalScope(_scope);
    auto saved = _scope;
    introduce(bindings);
    action();
    _scope = saved.parent;
  }

  private void introduce(LocalSymbol[] bindings) {
    foreach (local; bindings) {
      _scope.variables[local.name] = local;
    }
  }

  /// Pattern variables that have a value if the condition has the given result.
  private static LocalSymbol[] bindings(Expression condition, bool result) {
    if (auto test = cast(InstanceOfExpression) condition) {
      return result && test.local !is null ? [test.local] : null;
    }
    if (auto unary = cast(UnaryExpression) condition) {
      return unary.operator == UnaryOperator.not ? bindings(unary.operand, !result) : null;
    }
    if (auto binary = cast(BinaryExpression) condition) {
      if ((binary.operator == BinaryOperator.conditionalAnd && result)
          || (binary.operator == BinaryOperator.conditionalOr && !result)) {
        return bindings(binary.left, result) ~ bindings(binary.right, result);
      }
    }
    return null;
  }

  /// Make sure that code can reach the instance of a surrounding class.
  private bool canReach(ClassSymbol site) {
    for (Holder holder = _function.holder; holder !is null; holder = holder.outer) {
      if (holder is site) {
        return !(_function.isConstructorCall && holder is _function.holder);
      }
    }
    return false;
  }

  /// Use a variable of a surrounding function. Reports variables that are out of reach.
  private void captureVariable(LocalSymbol local, Position position) {
    if (local.owner is _function) {
      return;
    }
    for (Holder holder = _function.holder; holder !is null; holder = holder.outer) {
      if (holder.origin is local.owner) {
        holder.capture(local);
        _capturedUses ~= CapturedUse(position, local);
        return;
      }
    }
    error(position, "The variable '" ~ local.name ~ "' cannot be used in a static context");
  }

  // Statements

  private void analyzeBlock(BlockStatement block) {
    inScope(null, {
      foreach (statement; block.statements) {
        analyzeStatement(statement);
      }
    });
  }

  private void analyzeStatement(Statement statement) {
    if (auto expression = cast(ExpressionStatement) statement) {
      check(expression.expression);
    } else if (auto block = cast(BlockStatement) statement) {
      analyzeBlock(block);
    } else if (auto variable = cast(VariableStatement) statement) {
      analyzeVariable(variable);
    } else if (auto conditional = cast(IfStatement) statement) {
      checkCondition(conditional.condition);
      inScope(bindings(conditional.condition, true), { analyzeStatement(conditional.whenTrue); });
      if (conditional.whenFalse !is null) {
        inScope(bindings(conditional.condition, false), { analyzeStatement(conditional.whenFalse); });
      }
      // `if (!(x instanceof T t)) return;` introduces t for the rest of the block
      if (endsAbruptly(conditional.whenTrue)) {
        introduce(bindings(conditional.condition, false));
      } else if (conditional.whenFalse !is null && endsAbruptly(conditional.whenFalse)) {
        introduce(bindings(conditional.condition, true));
      }
    } else if (auto loop = cast(WhileStatement) statement) {
      if (loop.isDoWhile) {
        inLoop(loop, loop.body_, null);
        checkCondition(loop.condition);
      } else {
        checkCondition(loop.condition);
        inLoop(loop, loop.body_, bindings(loop.condition, true));
      }
      introduce(bindings(loop.condition, false));
    } else if (auto loop = cast(ForStatement) statement) {
      inScope(null, {
        foreach (item; loop.initializers) {
          analyzeStatement(item);
        }
        LocalSymbol[] variables;
        if (loop.condition !is null) {
          checkCondition(loop.condition);
          variables = bindings(loop.condition, true);
        }
        inScope(variables, {
          foreach (ref item; loop.updates) {
            check(item);
          }
        });
        inLoop(loop, loop.body_, variables);
      });
    } else if (auto loop = cast(ForEachStatement) statement) {
      analyzeForEach(loop);
    } else if (auto result = cast(ReturnStatement) statement) {
      analyzeReturn(result);
    } else if (auto jump = cast(JumpStatement) statement) {
      analyzeJump(jump);
    } else if (auto result = cast(YieldStatement) statement) {
      analyzeYield(result);
    } else if (auto labeled = cast(LabeledStatement) statement) {
      foreach (target; _targets) {
        if (target.label == labeled.label) {
          error(labeled.position, "The label '" ~ labeled.label ~ "' is already in use");
        }
      }
      _targets ~= JumpTarget(labeled, labeled.label);
      analyzeStatement(labeled.body_);
      _targets.length--;
    } else if (auto raise = cast(ThrowStatement) statement) {
      auto type = check(raise.value);
      if (!_types.isSubtype(type, _types.named("Throwable")) || type.isPrimitive) {
        error(raise.position, "Only exceptions can be thrown, not '" ~ type.toString ~ "'");
      }
    } else if (auto protected_ = cast(TryStatement) statement) {
      analyzeTry(protected_);
    } else if (auto choice = cast(SwitchStatement) statement) {
      _targets ~= JumpTarget(choice, null, choice.body_);
      analyzeSwitch(choice.body_, null);
      _targets.length--;
    } else if (auto local = cast(ClassStatement) statement) {
      declareLocalClass(local.declaration);
    } else if (auto assertion = cast(AssertStatement) statement) {
      checkCondition(assertion.condition);
      if (assertion.message !is null && check(assertion.message).isVoid) {
        error(assertion.message.position, "The message has no value");
      }
    } else if (auto guarded = cast(SynchronizedStatement) statement) {
      if (!check(guarded.lock).isReference) {
        error(guarded.lock.position, "The lock has to be an object");
      }
      analyzeBlock(guarded.body_);
    } else {
      assert(false, "Unknown statement");
    }
  }

  private void inLoop(Statement loop, Statement body_, LocalSymbol[] variables) {
    _targets ~= JumpTarget(loop, null, null, true);
    inScope(variables, { analyzeStatement(body_); });
    _targets.length--;
  }

  /// Whether a statement obviously never reaches its end. Only used for pattern variables.
  private static bool endsAbruptly(Statement statement) {
    if (auto block = cast(BlockStatement) statement) {
      return block.statements.length > 0 && endsAbruptly(block.statements[$ - 1]);
    }
    if (auto conditional = cast(IfStatement) statement) {
      return conditional.whenFalse !is null && endsAbruptly(conditional.whenTrue) && endsAbruptly(conditional.whenFalse);
    }
    return cast(ReturnStatement) statement || cast(ThrowStatement) statement || cast(JumpStatement) statement
      || cast(YieldStatement) statement;
  }

  private void analyzeVariable(VariableStatement variable) {
    Type type;
    if (variable.typeNode.kind == TypeKind.any) {
      if (variable.initializer is null || cast(ArrayExpression) variable.initializer
          || cast(LambdaExpression) variable.initializer || cast(ReferenceExpression) variable.initializer) {
        error(variable.position, "'var' needs an initial value with a type of its own");
        type = errorType;
      } else {
        type = _types.upperBound(check(variable.initializer));
        if (type.isNull) {
          error(variable.position, "'var' needs an initial value with a type of its own");
          type = errorType;
        }
      }
      variable.local = declareLocal(variable.name, type, variable.position, variable.isFinal);
    } else {
      type = resolve(variable.typeNode);
      // The variable is visible in its own initializer, the flow analysis reports the wrong uses
      variable.local = declareLocal(variable.name, type, variable.position, variable.isFinal);
      if (variable.initializer !is null) {
        checkInitializer(variable.initializer, type);
      }
    }
    variable.local.hasInitializer = variable.initializer !is null;
    if (variable.isFinal && variable.initializer !is null && (type.isPrimitive || type.isString)) {
      variable.local.constant = arithmetic.convert(variable.initializer.constant, type);
    }
  }

  private void analyzeForEach(ForEachStatement loop) {
    auto type = check(loop.iterable);
    Type element = errorType;
    if (type.isArray) {
      element = type.element;
    } else if (!type.isError) {
      auto iterable = type.isPrimitive || type.isVoid || type.isNull ? null
        : _types.asSuper(type, _table.library("Iterable"));
      if (iterable is null) {
        error(loop.iterable.position, "'for' needs an array or an Iterable, not '" ~ type.toString ~ "'");
      } else {
        element = iterable.arguments.length ? _types.upperBound(iterable.arguments[0]) : _types.object;
        loop.iterator = method("Iterable", "iterator");
        loop.hasNext = method("Iterator", "hasNext");
        loop.next = method("Iterator", "next");
      }
    }
    loop.elementType = element;
    inScope(null, {
      Type variableType = element;
      if (loop.typeNode.kind != TypeKind.any) {
        variableType = resolve(loop.typeNode);
        if (!_types.isAssignable(element, variableType)) {
          error(loop.typeNode.position, mismatch(element, variableType));
        }
      }
      loop.local = declareLocal(loop.name, variableType, loop.position, loop.isFinal);
      loop.local.hasInitializer = true;
      inLoop(loop, loop.body_, null);
    });
  }

  /// Method of the library that the compiler calls itself.
  private MethodSymbol method(string className, string name) {
    auto symbol = _table.library(className);
    _table.completeMembers(symbol);
    auto result = symbol.methods[name][0];
    call(result);
    return result;
  }

  private void analyzeReturn(ReturnStatement statement) {
    if (_targets.canFind!(t => t.body_ !is null && t.body_.isExpression)) {
      error(statement.position, "'return' cannot leave a switch expression");
      return;
    }
    if (_function.returnType is null) {
      // The result of the lambda is still being inferred
      _function.returned ~= statement.value is null ? voidType : check(statement.value);
      return;
    }
    const isInitializer = _function.method is null && !_function.isLambda;
    if (isInitializer) {
      error(statement.position, "'return' is not possible in an initializer");
    } else if (_function.returnType.isVoid) {
      if (statement.value !is null) {
        error(statement.position, "This method has no result, so it cannot return a value");
      }
    } else if (statement.value is null) {
      error(statement.position, "'return' needs a value of the type '" ~ _function.returnType.toString ~ "'");
    } else {
      checkAssignable(statement.value, _function.returnType);
    }
  }

  private void analyzeJump(JumpStatement jump) {
    foreach_reverse (target; _targets) {
      if (target.body_ !is null && target.body_.isExpression) {
        error(jump.position, "'" ~ (jump.isContinue ? "continue" : "break") ~ "' cannot leave a switch expression");
        return;
      }
      if (jump.label.length) {
        if (target.label != jump.label) {
          continue;
        }
        auto labeled = cast(LabeledStatement) target.statement;
        if (!jump.isContinue) {
          jump.target = labeled;
          return;
        }
        auto inner = labeled.body_;
        while (auto next = cast(LabeledStatement) inner) {
          inner = next.body_;
        }
        if (cast(WhileStatement) inner || cast(ForStatement) inner || cast(ForEachStatement) inner) {
          jump.target = inner;
        } else {
          error(jump.position, "'continue' needs the label of a loop");
        }
        return;
      }
      if (target.isLoop || (!jump.isContinue && target.body_ !is null)) {
        jump.target = target.statement;
        return;
      }
    }
    error(jump.position, jump.label.length ? "Unknown label '" ~ jump.label ~ "'"
        : jump.isContinue ? "'continue' outside of a loop" : "'break' outside of a loop or switch");
  }

  private void analyzeYield(YieldStatement statement) {
    foreach_reverse (target; _targets) {
      if (target.body_ !is null && target.body_.isExpression) {
        statement.target = target.body_;
        check(statement.value, _expectedResults[$ - 1]);
        _results[$ - 1] ~= &statement.value;
        return;
      }
    }
    error(statement.position, "'yield' outside of a switch expression");
    check(statement.value);
  }

  private void analyzeTry(TryStatement statement) {
    inScope(null, {
      foreach (resource; statement.resources) {
        analyzeStatement(resource);
        auto variable = cast(VariableStatement) resource;
        auto type = variable !is null ? variable.local.type : (cast(ExpressionStatement) resource).expression.type;
        if (type.isPrimitive || !_types.isSubtype(type, _types.named("AutoCloseable"))) {
          error(resource.position, "A resource has to be AutoCloseable, which '" ~ type.toString ~ "' is not");
        } else if (!type.isError) {
          foreach (candidate; _table.findMethods(type, "close")) {
            if (candidate.parameterTypes.length == 0) {
              statement.closeExceptions ~= candidate.exceptions;
              break;
            }
          }
        }
      }
      if (statement.resources.length) {
        statement.close = method("AutoCloseable", "close");
      }
      analyzeBlock(statement.body_);
    });
    Type[] earlier;
    foreach (clause; statement.catches) {
      foreach (node; clause.typeNode ~ clause.typeNode.others) {
        auto type = resolve(node);
        if (type.isPrimitive || !_types.isSubtype(type, _types.named("Throwable"))) {
          error(node.position, "'" ~ type.toString ~ "' is not an exception");
          type = errorType;
        } else if (!type.isError && earlier.canFind!(e => !e.isError && _types.isSubtype(type, e))) {
          error(node.position, "The exception '" ~ type.toString ~ "' is already caught before");
        } else if (!type.isError && clause.types.canFind!(e => !e.isError
            && (_types.isSubtype(type, e) || _types.isSubtype(e, type)))) {
          error(node.position, "The alternatives of a catch clause must not be subclasses of each other");
        }
        clause.types ~= type;
      }
      earlier ~= clause.types;
      inScope(null, {
        auto common = clause.types[0];
        foreach (type; clause.types[1 .. $]) {
          common = common.isError || type.isError ? errorType : _types.commonType(common, type);
        }
        clause.local = declareLocal(clause.name, common, clause.position, clause.types.length > 1);
        clause.local.hasInitializer = true;
        analyzeBlock(clause.body_);
      });
    }
    if (statement.finally_ !is null) {
      analyzeBlock(statement.finally_);
    }
  }

  private void declareLocalClass(ClassDeclaration declaration) {
    for (auto item = _scope; item !is null && item.boundary is null; item = item.parent) {
      if (declaration.name in item.classes) {
        error(declaration.position, "The class '" ~ declaration.name ~ "' is already declared");
      }
    }
    if (declaration.modifiers & (Modifier.public_ | Modifier.private_ | Modifier.protected_ | Modifier.static_)) {
      error(declaration.position, "This modifier is not possible for local classes");
    }
    const count = _table.all.length;
    auto symbol = _table.declareLocal(declaration, _class);
    prepareLocalClass(symbol);
    _scope.classes[declaration.name] = symbol;
    analyzeNested(count);
  }

  /// Connect a local or anonymous class with the variables around it.
  private void prepareLocalClass(ClassSymbol symbol) {
    symbol.localScope = _scope;
    symbol.scopeVariables = _variables;
    symbol.origin = _function;
    if (symbol.isStatic) {
      symbol.outer = null;
    } else {
      // Inside of a lambda or method, the current object gives access to everything around it
      symbol.outer = _function.holder;
      symbol.isStaticContext = _function.holder is null;
    }
  }

  /// Analyze the classes that were declared after the first `count` ones.
  private void analyzeNested(size_t count) {
    if (_table.all.length > maxClasses * 2) {
      error(_table.all[$ - 1].declaration.position, "The program has too many classes");
      return;
    }
    ClassSymbol[] added;
    foreach (symbol; _table.all[count .. $]) {
      if (symbol.isLibrary == _class.isLibrary && isInside(symbol, _table.all[count])) {
        added ~= symbol;
      }
    }
    foreach (symbol; added) {
      _table.completeHeader(symbol);
    }
    foreach (symbol; added) {
      _table.completeMembers(symbol);
    }
    foreach (symbol; added) {
      if (symbol.isLibrary) {
        use(symbol);
      } else {
        analyzeClass(symbol);
      }
    }
  }

  private static bool isInside(ClassSymbol symbol, ClassSymbol outer) {
    for (auto item = symbol; item !is null; item = item.enclosing) {
      if (item is outer) {
        return true;
      }
    }
    return false;
  }

  // Switch

  private Type[] _expectedResults;          /// Of the surrounding switch expressions
  private Expression*[][] _results;         /// Values that they can have

  private Type analyzeSwitch(SwitchBody body_, Type expected) {
    auto type = check(body_.subject);
    auto value = _types.unboxed(type);
    const isEnum = type.isClass && type.symbol.kind == ClassKind.enum_;
    const isInteger = value.isIntegral && value.kind != TypeKind.long_;
    if (!isEnum && !isInteger && !type.isString && (type.isPrimitive || type.isVoid)) {
      error(body_.subject.position, "A switch is not possible for the type '" ~ type.toString ~ "'");
    }
    if (body_.isExpression) {
      _expectedResults ~= expected;
      _results ~= null;
    }

    bool hasDefault;
    bool[wstring] texts;
    bool[long] numbers;
    bool[string] constants;
    Type[] covered;
    _scope = new LocalScope(_scope);
    foreach (item; body_.cases) {
      if (item.hasDefault) {
        if (hasDefault) {
          error(item.position, "The switch already has a default");
        }
        hasDefault = true;
      }
      body_.hasPatterns |= item.hasNull;
      foreach (ref label; item.labels) {
        if (isEnum) {
          auto name = cast(NameExpression) label;
          auto field = name is null ? null : name.name in type.symbol.fields;
          if (field is null || !(field.modifiers & Modifier.static_) || cast(NewExpression) field.declaration.initializer is null
              || (cast(NewExpression) field.declaration.initializer).enumName is null) {
            error(label.position, "The label has to be a constant of '" ~ type.toString ~ "'");
          } else if (name.name in constants) {
            error(label.position, "The label '" ~ name.name ~ "' is repeated");
          } else {
            constants[name.name] = true;
            item.constants ~= *field;
            use(type.symbol);
          }
          continue;
        }
        check(label);
        if (label.type.isError || type.isError) {
          continue;
        }
        if (!label.constant.isDefined || (!isInteger && !type.isString)) {
          error(label.position, "The label has to be a constant");
        } else if (!isConvertible(label, isInteger ? value : type)) {
          error(label.position, mismatch(label.type, type));
        } else {
          const isRepeated = label.constant.isText ? (label.constant.text in texts) !is null
            : (label.constant.integer in numbers) !is null;
          if (isRepeated) {
            error(label.position, "The label is repeated");
          }
          if (label.constant.isText) {
            texts[label.constant.text] = true;
          } else {
            numbers[label.constant.integer] = true;
          }
        }
      }
      LocalSymbol[] variables;
      if (item.patternNode !is null) {
        body_.hasPatterns = true;
        item.patternType = resolve(item.patternNode);
        if (type.isPrimitive || item.patternType.isPrimitive || !_types.isCastable(type, item.patternType)) {
          error(item.patternNode.position, mismatch(type, item.patternType));
        }
        if (hasDefault && !item.hasDefault) {
          error(item.position, "The pattern cannot be reached after the default");
        } else if (covered.canFind!(c => !item.patternType.isError && _types.isSubtype(_types.erasure(item.patternType), c))) {
          error(item.position, "The pattern is already covered by an earlier case");
        }
      }
      inScope(null, {
        if (item.patternNode !is null) {
          item.local = declareLocal(item.patternName, item.patternType, item.position, false);
          item.local.hasInitializer = true;
        }
        if (item.guard !is null) {
          if (item.patternNode is null) {
            error(item.guard.position, "'when' needs a pattern");
          }
          checkCondition(item.guard);
          introduce(bindings(item.guard, true));
        }
        if (item.result !is null) {
          if (body_.isExpression) {
            check(item.result, expected);
            _results[$ - 1] ~= &item.result;
          } else {
            check(item.result);
          }
        }
        // Variables of a group are visible in the following ones
        if (!body_.isArrow) {
          auto shared_ = _scope.parent;
          foreach (statement; item.statements) {
            analyzeStatement(statement);
          }
          foreach (name, local; _scope.variables) {
            if (local !is item.local) {
              shared_.variables[name] = local;
            }
          }
        } else {
          foreach (statement; item.statements) {
            analyzeStatement(statement);
          }
        }
      });
      if (item.patternNode !is null && (item.guard is null || item.guard.constant.isTrue)) {
        covered ~= _types.erasure(item.patternType);
      }
    }
    _scope = _scope.parent;

    body_.isExhaustive = !hasDefault && !type.isError && !type.isPrimitive && isCovered(type, covered, constants);
    if (!hasDefault && !body_.isExhaustive && !type.isError && (body_.isExpression || body_.hasPatterns)) {
      error(body_.position, "The switch does not cover all possible values, add a default");
    }
    if (!body_.isExpression) {
      return voidType;
    }

    auto results = _results[$ - 1];
    _results.length--;
    _expectedResults.length--;
    if (results.length == 0) {
      error(body_.position, "The switch expression has no result");
      return errorType;
    }
    body_.type = commonResult(results, expected);
    return body_.type;
  }

  private bool isCovered(Type type, Type[] covered, const bool[string] constants) {
    auto erased = _types.erasure(type);
    if (covered.canFind!(c => _types.isSubtype(erased, c))) {
      return true;
    }
    if (!erased.isClass) {
      return false;
    }
    auto symbol = erased.symbol;
    if (symbol.kind == ClassKind.enum_) {
      return symbol.declaration.enumConstants.length > 0 && constants.length == symbol.declaration.enumConstants.length;
    }
    if (!(symbol.modifiers & Modifier.sealed_) || !symbol.isAbstract || symbol.permitted.length == 0) {
      return false;
    }
    foreach (item; symbol.permitted) {
      if (!isCovered(Type.of(item), covered, null)) {
        return false;
      }
    }
    return true;
  }

  /// Type of an expression that has one of several results.
  private Type commonResult(Expression*[] results, Type expected) {
    Type[] all;
    foreach (result; results) {
      auto type = result.type;
      if (type.isError) {
        return errorType;
      }
      if (type.isVoid) {
        error(result.position, "The expression has no value");
        return errorType;
      }
      all ~= type;
    }
    bool isSame = true;
    bool isNumeric = true;
    bool isBoolean = true;
    foreach (type; all) {
      isSame &= type.kind == all[0].kind && _types.isSame(type, all[0]);
      isNumeric &= _types.unboxed(type).isNumeric;
      isBoolean &= _types.unboxed(type).isBoolean;
    }
    if (isSame && all[0].isPrimitive) {
      return all[0];
    }
    if (isBoolean && !isSame) {
      return booleanType;
    }
    if (isNumeric && !(isSame && !all[0].isPrimitive)) {
      return numericResult(results, all);
    }
    if (expected !is null && expected.isReference && !expected.isAny && !expected.isNull) {
      bool fits = true;
      foreach (result; results) {
        fits &= isConvertible(*result, expected);
      }
      if (fits) {
        return expected;
      }
    }
    auto common = all[0];
    foreach (type; all[1 .. $]) {
      common = _types.commonType(common, type);
    }
    return common.isPrimitive ? _types.boxed(common) : common;
  }

  private Type numericResult(Expression*[] results, Type[] all) {
    // `condition ? 'a' : 0` is a char if the constant fits
    foreach (type; all) {
      auto candidate = _types.unboxed(type);
      if (candidate.kind >= TypeKind.int_) {
        continue;
      }
      bool fits = true;
      foreach (i, other; all) {
        auto value = _types.unboxed(other);
        fits &= value.kind == candidate.kind || (other.kind == TypeKind.int_ && isConvertible(*results[i], candidate))
          || (candidate.kind == TypeKind.short_ && value.kind == TypeKind.byte_);
      }
      if (fits) {
        return candidate;
      }
    }
    auto common = _types.unboxed(all[0]);
    foreach (type; all[1 .. $]) {
      common = TypeSystem.promoted(common, _types.unboxed(type));
    }
    return common;
  }

  // Conversions

  private static string mismatch(Type type, Type target) {
    if (type.isNumeric && target.isNumeric) {
      return "The conversion from '" ~ type.toString ~ "' to '" ~ target.toString ~ "' may lose information, use a cast";
    }
    return "'" ~ type.toString ~ "' cannot be converted to '" ~ target.toString ~ "'";
  }

  /// Whether a checked expression can be assigned, including constants that fit into a smaller type.
  private bool isConvertible(Expression expression, Type target) {
    if (_types.isAssignable(expression.type, target)) {
      return true;
    }
    const kind = expression.constant.kind;
    if (kind != TypeKind.int_ && kind != TypeKind.short_ && kind != TypeKind.char_ && kind != TypeKind.byte_) {
      return false;
    }
    auto value = _types.unboxed(target);
    if (!expression.type.isPrimitive || !value.isIntegral || value.kind == TypeKind.long_
        || (!target.isPrimitive && value.kind == TypeKind.int_)) {
      return false;
    }
    return arithmetic.convert(expression.constant, value).integer == expression.constant.integer;
  }

  /// Check an expression whose value is assigned to something of the given type.
  private void checkAssignable(ref Expression expression, Type target) {
    auto type = check(expression, target);
    if (type.isVoid) {
      error(expression.position, "The expression has no value");
    } else if (!isConvertible(expression, target)) {
      error(expression.position, mismatch(type, target));
    }
  }

  private void checkInitializer(ref Expression expression, Type type) {
    if (auto array = cast(ArrayExpression) expression) {
      checkArray(array, type);
    } else {
      checkAssignable(expression, type);
    }
  }

  private void checkArray(ArrayExpression array, Type type) {
    array.type = type;
    if (!type.isArray) {
      if (!type.isError) {
        error(array.position, "An array initializer cannot be converted to '" ~ type.toString ~ "'");
      }
      foreach (ref element; array.elements) {
        if (!cast(ArrayExpression) element) {
          check(element);
        }
      }
      return;
    }
    foreach (ref element; array.elements) {
      checkInitializer(element, type.element);
    }
  }

  private void checkCondition(ref Expression expression) {
    auto type = check(expression, booleanType);
    if (!type.isError && !_types.unboxed(type).isBoolean) {
      error(expression.position, "A condition has to be 'boolean', not '" ~ type.toString ~ "'");
    }
  }

  // Expressions

  /**
   * Determine the type of an expression.
   *
   * Params:
   *   expected = type that the context needs, or null. It only helps to infer
   *     types, the caller still has to check the result.
   */
  private Type check(ref Expression expression, Type expected = null) {
    if (expression.type is null || !cast(LiteralExpression) expression) {
      // The call can replace the expression, so the order matters
      auto type = checkKind(expression, expected);
      expression.type = type;
    }
    return expression.type;
  }

  private Type checkKind(ref Expression expression, Type expected) {
    if (auto node = cast(NameExpression) expression) {
      return checkName(node);
    }
    if (auto node = cast(CallExpression) expression) {
      return checkCall(node, expected);
    }
    if (auto node = cast(LiteralExpression) expression) {
      if (node.isNull) {
        return nullType;
      }
      return node.constant.isText ? _types.text : primitiveType(node.constant.kind);
    }
    if (auto node = cast(FieldExpression) expression) {
      return checkField(node);
    }
    if (auto node = cast(BinaryExpression) expression) {
      return checkBinary(node);
    }
    if (auto node = cast(UnaryExpression) expression) {
      return checkUnary(node);
    }
    if (auto node = cast(AssignExpression) expression) {
      return checkAssign(node);
    }
    if (auto node = cast(IndexExpression) expression) {
      return checkIndex(node);
    }
    if (auto node = cast(NewExpression) expression) {
      if (auto creation = toTextCreation(node)) {
        expression = creation;
        return checkCall(creation, expected);
      }
      return checkNew(node, expected);
    }
    if (auto node = cast(ConditionalExpression) expression) {
      checkCondition(node.condition);
      inScope(bindings(node.condition, true), { check(node.whenTrue, expected); });
      inScope(bindings(node.condition, false), { check(node.whenFalse, expected); });
      auto type = commonResult([&node.whenTrue, &node.whenFalse], expected);
      if (node.condition.constant.isDefined && node.whenTrue.constant.isDefined && node.whenFalse.constant.isDefined) {
        node.constant = arithmetic.convert(node.condition.constant.isTrue ? node.whenTrue.constant : node.whenFalse.constant, type);
      }
      return type;
    }
    if (auto node = cast(CastExpression) expression) {
      return checkCast(node);
    }
    if (auto node = cast(InstanceOfExpression) expression) {
      return checkInstanceOf(node);
    }
    if (auto node = cast(ThisExpression) expression) {
      return checkThis(node);
    }
    if (auto node = cast(NewArrayExpression) expression) {
      return checkNewArray(node);
    }
    if (auto node = cast(LambdaExpression) expression) {
      return checkStandaloneFunction(node, expected);
    }
    if (auto node = cast(ReferenceExpression) expression) {
      return checkStandaloneFunction(node, expected);
    }
    if (auto node = cast(SwitchExpression) expression) {
      _targets ~= JumpTarget(null, null, node.body_);
      scope (exit) _targets.length--;
      return analyzeSwitch(node.body_, expected);
    }
    if (auto node = cast(ClassLiteralExpression) expression) {
      node.literalType = resolve(node.typeNode);
      return _types.named("Class", [_types.boxed(node.literalType)]);
    }
    if (cast(ArrayExpression) expression) {
      error(expression.position, "An array initializer is only possible in a declaration, use 'new type[] {...}'");
      return errorType;
    }
    assert(false, "Unknown expression");
  }

  private Type checkName(NameExpression node) {
    if (node.local !is null) {
      captureVariable(node.local, node.position);
      return node.local.type;
    }
    for (auto item = _scope; item !is null; item = item.parent) {
      if (auto known = node.name in item.variables) {
        node.local = *known;
        captureVariable(node.local, node.position);
        node.constant = node.local.constant;
        return node.local.type;
      }
      if (item.boundary !is null) {
        if (auto field = _table.findField(item.boundary, node.name)) {
          node.field = field;
          node.site = item.boundary;
          return useField(node, field, item.boundary.thisType);
        }
      }
    }
    error(node.position, "Unknown variable '" ~ node.name ~ "'");
    return errorType;
  }

  private Type useField(Expression node, FieldSymbol field, Type site) {
    if (field.isStatic) {
      use(field.owner);
      node.constant = constantOf(field);
    } else if (auto name = cast(NameExpression) node) {
      if (!canReach(name.site)) {
        error(node.position, "The instance field '" ~ field.name ~ "' cannot be used in a static context");
      }
    }
    if (!isVisible(field.owner, field.modifiers)) {
      error(node.position, "The field '" ~ field.name ~ "' of '" ~ field.owner.name ~ "' is not visible here");
    }
    return _types.upperBound(_types.memberType(field.type, site, field.owner));
  }

  /// Whether private and library members can be used in the current class.
  private bool isVisible(ClassSymbol owner, uint modifiers) {
    if (modifiers & Modifier.private_) {
      return outermost(owner) is outermost(_class);
    }
    if (!owner.isLibrary || _class.isLibrary || (modifiers & Modifier.public_)) {
      return true;
    }
    if (modifiers & Modifier.protected_) {
      for (auto item = _class; item !is null; item = item.enclosing) {
        if (item.isSubclassOf(owner)) {
          return true;
        }
      }
    }
    return false;
  }

  private static ClassSymbol outermost(ClassSymbol symbol) {
    while (symbol.enclosing !is null) {
      symbol = symbol.enclosing;
    }
    return symbol;
  }

  /// Value of a final field that is known at compile time.
  private Constant constantOf(FieldSymbol field) {
    if (field.constantState == 0) {
      field.constantState = 1;
      if (field.isFinal && field.declaration.initializer !is null && (field.type.isPrimitive || field.type.isString)
          && canBeConstant(field.declaration.initializer)) {
        // Errors are reported when the class itself is analyzed
        auto diagnostics = _diagnostics;
        _diagnostics = new DiagnosticBag;
        scope (exit) _diagnostics = diagnostics;
        within(field.owner, contextFor(field.owner, null, true), {
          check(field.declaration.initializer);
          if (!_diagnostics.hasErrors && isConvertible(field.declaration.initializer, field.type)) {
            field.constant = arithmetic.convert(field.declaration.initializer.constant, field.type);
          }
        });
      }
      field.constantState = 2;
    }
    return field.constant;
  }

  private static bool canBeConstant(Expression expression) {
    if (auto node = cast(UnaryExpression) expression) {
      return canBeConstant(node.operand);
    }
    if (auto node = cast(BinaryExpression) expression) {
      return canBeConstant(node.left) && canBeConstant(node.right);
    }
    if (auto node = cast(CastExpression) expression) {
      return canBeConstant(node.operand);
    }
    if (auto node = cast(ConditionalExpression) expression) {
      return canBeConstant(node.condition) && canBeConstant(node.whenTrue) && canBeConstant(node.whenFalse);
    }
    if (auto node = cast(FieldExpression) expression) {
      return canBeConstant(node.target);
    }
    return cast(LiteralExpression) expression || cast(NameExpression) expression;
  }

  /**
   * Check the part before a dot, which may also be a class.
   *
   * Returns: the class, or null if it is an expression, which then has a type
   */
  private ClassSymbol checkQualifier(ref Expression target) {
    if (auto name = cast(NameExpression) target) {
      if (name.local is null && !isVariable(name.name)) {
        if (auto symbol = _table.find(name.name, place)) {
          name.classSymbol = symbol;
          _table.completeMembers(symbol);
          target.type = Type.of(symbol);
          return symbol;
        }
        error(name.position, isVariableName(name.name) ? "Unknown variable '" ~ name.name ~ "'"
            : _table.unknownClass(name.name, place));
        target.type = errorType;
        return null;
      }
    } else if (auto field = cast(FieldExpression) target) {
      if (auto names = qualifiedName(field)) {
        // java.util.List or Outer.Inner
        if (!isVariable(names[0])) {
          auto symbol = _table.find(names[0], place);
          bool isPackage;
          if (symbol is null && _table.isPackageRoot(names[0])) {
            auto node = new TypeNode;
            node.position = target.position;
            node.kind = TypeKind.class_;
            node.names = names;
            isPackage = true;
            auto type = resolve(node);
            if (type.isError) {
              target.type = type;
              return null;
            }
            symbol = type.symbol;
          } else if (symbol !is null) {
            foreach (name; names[1 .. $]) {
              _table.completeMembers(symbol);
              symbol = _table.findField(symbol, name) !is null ? null : _table.findMemberClass(symbol, name);
              if (symbol is null) {
                break;
              }
            }
          }
          if (symbol !is null) {
            field.classSymbol = symbol;
            _table.completeMembers(symbol);
            target.type = Type.of(symbol);
            return symbol;
          }
        }
      }
    }
    check(target);
    return null;
  }

  private static bool isVariableName(string name) {
    import std.ascii : isLower;

    return name[0].isLower;
  }

  private bool isVariable(string name) {
    for (auto item = _scope; item !is null; item = item.parent) {
      if (name in item.variables || (item.boundary !is null && _table.findField(item.boundary, name) !is null)) {
        return true;
      }
    }
    return false;
  }

  /// Parts of a name like a.b.c, or null for other expressions.
  private static string[] qualifiedName(Expression expression) {
    string[] names;
    while (true) {
      if (auto name = cast(NameExpression) expression) {
        return name.name ~ names;
      }
      auto field = cast(FieldExpression) expression;
      if (field is null) {
        return null;
      }
      names = field.name ~ names;
      expression = field.target;
    }
  }

  private Type checkField(FieldExpression node) {
    auto symbol = checkQualifier(node.target);
    auto site = node.target.type;
    if (site.isError) {
      return errorType;
    }
    if (symbol is null && site.isArray && node.name == "length") {
      node.isLength = true;
      return intType;
    }
    auto owner = site.isVariable && site.variable.bounds.length ? site.variable.bounds[0] : site;
    auto field = owner.isClass ? _table.findField(owner.symbol, node.name) : null;
    if (field is null) {
      error(node.position, "'" ~ site.toString ~ "' has no field '" ~ node.name ~ "'");
      return errorType;
    }
    if (symbol !is null && !field.isStatic) {
      error(node.position, "The instance field '" ~ node.name ~ "' needs an object of the class '" ~ symbol.name ~ "'");
    }
    node.field = field;
    auto type = useField(node, field, owner);
    if (symbol is null) {
      // `object.CONSTANT` still evaluates the object
      node.constant = Constant.init;
    }
    return type;
  }

  private Type checkThis(ThisExpression node) {
    auto site = _class;
    if (node.qualifier !is null) {
      auto type = resolve(node.qualifier);
      if (type.isError) {
        return type;
      }
      site = type.symbol;
    }
    node.site = site;
    if (!canReach(site)) {
      error(node.position, "'this' of '" ~ site.name ~ "' cannot be used in a static context");
    }
    return node.isSuper && site.superclass !is null ? site.superclass : site.thisType;
  }

  private Type checkIndex(IndexExpression node) {
    auto type = check(node.array);
    auto index = check(node.index);
    if (!index.isError && (!_types.isAssignable(index, intType))) {
      error(node.index.position, "An array index has to be 'int', not '" ~ index.toString ~ "'");
    }
    if (type.isArray) {
      return type.element;
    }
    if (!type.isError) {
      error(node.array.position, "'" ~ type.toString ~ "' is not an array");
    }
    return errorType;
  }

  private Type checkCast(CastExpression node) {
    auto type = resolve(node.typeNode);
    foreach (other; node.typeNode.others) {
      resolve(other);
    }
    auto operand = check(node.operand, type);
    if (!_types.isCastable(operand, type)) {
      error(node.position, "'" ~ operand.toString ~ "' cannot be cast to '" ~ type.toString ~ "'");
    }
    if (type.isPrimitive || type.isString) {
      node.constant = arithmetic.convert(node.operand.constant, type);
    }
    return type;
  }

  private Type checkInstanceOf(InstanceOfExpression node) {
    auto operand = check(node.operand);
    node.tested = resolve(node.typeNode);
    if (operand.isPrimitive || operand.isVoid) {
      error(node.position, "'instanceof' needs an object, not '" ~ operand.toString ~ "'");
    } else if (node.tested.isPrimitive || !_types.isCastable(operand, node.tested)) {
      error(node.position, "'" ~ operand.toString ~ "' can never be an instance of '" ~ node.tested.toString ~ "'");
    } else if (node.tested.isVariable && !_types.isSubtype(operand, node.tested)) {
      error(node.position, "The type '" ~ node.tested.toString ~ "' is not known while the program runs");
    }
    if (node.name.length) {
      // The variable becomes visible where the test is known to be successful
      auto saved = _scope;
      _scope = new LocalScope(_scope);
      node.local = declareLocal(node.name, node.tested, node.position, node.isFinal);
      node.local.hasInitializer = true;
      node.local.isPatternVariable = true;
      _scope = saved;
    }
    return booleanType;
  }

  private Type checkNewArray(NewArrayExpression node) {
    auto type = resolve(node.elementNode);
    if (type.isVariable || (type.isClass && type.arguments.canFind!(a => !a.isWildcard || a.element !is null))) {
      error(node.position, "An array of the generic type '" ~ type.toString ~ "' cannot be created");
    }
    foreach (_; 0 .. node.sizes.length + node.extraDimensions) {
      type = Type.arrayOf(type);
    }
    foreach (ref size; node.sizes) {
      auto sizeType = check(size);
      if (!_types.isAssignable(sizeType, intType)) {
        error(size.position, "The size of an array has to be 'int', not '" ~ sizeType.toString ~ "'");
      }
    }
    if (node.initializer !is null) {
      checkArray(node.initializer, type);
    }
    return type;
  }

  // Operators

  private Type checkUnary(UnaryExpression node) {
    auto type = check(node.operand);
    if (type.isError) {
      return type;
    }
    auto value = _types.unboxed(type);
    bool fits;
    switch (node.operator) with (UnaryOperator) {
      case not: fits = value.isBoolean; break;
      case complement: fits = value.isIntegral; break;
      default: fits = value.isNumeric;
    }
    if (!fits) {
      error(node.position, "The operator '" ~ unaryOperatorTexts[node.operator] ~ "' is not possible for '" ~ type.toString ~ "'");
      return errorType;
    }
    if (node.operator >= UnaryOperator.preIncrement) {
      checkTarget(node.operand, true);
      return type;
    }
    if (node.operator != UnaryOperator.not) {
      value = TypeSystem.promoted(value);
    }
    node.constant = foldUnary(node.operator, node.operand.constant, value);
    return value;
  }

  /// Make sure that a checked expression can be changed.
  private void checkTarget(Expression target, bool readsValue) {
    FieldSymbol field;
    if (auto name = cast(NameExpression) target) {
      name.constant = Constant.init;
      if (name.local !is null) {
        auto local = name.local;
        if (local.owner !is _function) {
          local.isReassigned = true;
        } else if (local.hasInitializer || readsValue) {
          local.isReassigned = true;
          if (local.isFinal) {
            error(name.position, "The final variable '" ~ local.name ~ "' cannot be changed");
          }
        }
        return;
      }
      field = name.field;
    } else if (auto access = cast(FieldExpression) target) {
      access.constant = Constant.init;
      if (access.isLength) {
        error(access.position, "The length of an array cannot be changed");
        return;
      }
      field = access.field;
    } else if (!cast(IndexExpression) target) {
      if (!target.type.isError) {
        error(target.position, "Only variables, fields and array elements can be changed");
      }
      return;
    }
    if (field !is null && field.isFinal) {
      // Final fields get their value in an initializer or constructor of their class
      const isInitializing = !_function.isLambda && _function.owner is field.owner && field.declaration.initializer is null
        && !readsValue && (_function.method is null || _function.method.isConstructor)
        && (field.isStatic == (_function.isStatic && _function.method is null))
        && (cast(FieldExpression) target is null || cast(ThisExpression) (cast(FieldExpression) target).target !is null);
      if (!isInitializing) {
        error(target.position, "The final field '" ~ field.name ~ "' cannot be changed");
      }
    }
  }

  private Type checkAssign(AssignExpression node) {
    auto type = check(node.target);
    checkTarget(node.target, node.operator != BinaryOperator.none);
    if (node.operator == BinaryOperator.none) {
      checkAssignable(node.value, type);
      return type;
    }
    auto value = check(node.value);
    if (type.isError || value.isError) {
      return type;
    }
    if (node.operator == BinaryOperator.add && !type.isPrimitive && _types.isSubtype(_types.text, type) && !type.isAny
        && (type.isString || value.isString)) {
      node.operandType = _types.text;
      requireText(type);
      requireText(value);
      if (value.isVoid) {
        error(node.value.position, "The expression has no value");
      }
      return type;
    }
    node.operandType = operandType(node.operator, type, value);
    if (node.operandType is null || (!type.isPrimitive && !_types.unboxed(type).isPrimitive)) {
      operatorError(node.position, binaryOperatorTexts[node.operator] ~ "=", type, value);
      return errorType;
    }
    return type;
  }

  private void operatorError(Position position, string operator, Type left, Type right) {
    error(position, "The operator '" ~ operator ~ "' is not possible for '" ~ left.toString ~ "' and '" ~ right.toString ~ "'");
  }

  /// Common type for an operator that is not a text concatenation, or null.
  private Type operandType(BinaryOperator operator, Type left, Type right) {
    auto x = _types.unboxed(left);
    auto y = _types.unboxed(right);
    with (BinaryOperator) {
      final switch (operator) {
        case none:
          assert(false);
        case add, subtract, multiply, divide, remainder, less, lessOrEqual, greater, greaterOrEqual:
          return x.isNumeric && y.isNumeric ? TypeSystem.promoted(x, y) : null;
        case shiftLeft, shiftRight, shiftRightUnsigned:
          return x.isIntegral && y.isIntegral ? TypeSystem.promoted(x) : null;
        case and, or, xor:
          if (x.isBoolean && y.isBoolean) {
            return booleanType;
          }
          return x.isIntegral && y.isIntegral ? TypeSystem.promoted(x, y) : null;
        case conditionalAnd, conditionalOr:
          return x.isBoolean && y.isBoolean ? booleanType : null;
        case equal, notEqual:
          if (left.isPrimitive || right.isPrimitive) {
            if (x.isNumeric && y.isNumeric) {
              return TypeSystem.promoted(x, y);
            }
            if (x.isBoolean && y.isBoolean) {
              return booleanType;
            }
            return null;
          }
          if (left.isVoid || right.isVoid || (!_types.isCastable(left, right) && !_types.isCastable(right, left))) {
            return null;
          }
          return left.isString && right.isString ? left : _types.object;
      }
    }
  }

  private Type checkBinary(BinaryExpression node) {
    auto left = check(node.left);
    Type right;
    if (node.operator == BinaryOperator.conditionalAnd || node.operator == BinaryOperator.conditionalOr) {
      inScope(bindings(node.left, node.operator == BinaryOperator.conditionalAnd), { right = check(node.right); });
    } else {
      right = check(node.right);
    }
    const isBoolean = node.operator >= BinaryOperator.less;
    if (left.isError || right.isError) {
      return isBoolean ? booleanType : node.operator == BinaryOperator.add && (left.isString || right.isString)
        ? _types.text : errorType;
    }
    if (node.operator == BinaryOperator.add && (left.isString || right.isString)) {
      if (left.isVoid || right.isVoid) {
        error(left.isVoid ? node.left.position : node.right.position, "The expression has no value");
      }
      requireText(left);
      requireText(right);
      node.operandType = _types.text;
      node.constant = foldBinary(node.operator, node.left.constant, node.right.constant, node.operandType);
      return node.operandType;
    }
    node.operandType = operandType(node.operator, left, right);
    if (node.operandType is null) {
      operatorError(node.position, binaryOperatorTexts[node.operator], left, right);
      return isBoolean ? booleanType : errorType;
    }
    if ((node.operator == BinaryOperator.divide || node.operator == BinaryOperator.remainder)
        && node.operandType.isIntegral && node.right.constant.isDefined && node.right.constant.integer == 0) {
      _diagnostics.warning(node.position, "Division by zero");
    }
    if ((node.operator == BinaryOperator.equal || node.operator == BinaryOperator.notEqual) && node.operandType.isString
        && !_class.isLibrary) {
      _diagnostics.warning(node.position, "Strings are compared by identity here, use 'equals' to compare their text");
    }
    node.constant = foldBinary(node.operator, node.left.constant, node.right.constant, node.operandType);
    return isBoolean ? booleanType : node.operandType;
  }

  /// Objects are converted into texts by a method of the library.
  private void requireText(Type type) {
    if (type.isReference && !type.isString) {
      method("String", "textOf");
    }
  }

  // Calls

  /// A method seen from the type it is called on.
  private struct Candidate {
    MethodSymbol method;
    Type[] parameterTypes;
    Type returnType;
    bool isVariadic; /// The call passes the elements of the last parameter
    TypeVariable[] variables; /// Type parameters that have to be inferred

    /// Type of the parameter for an argument
    Type parameter(size_t index) {
      return isVariadic && index + 1 >= parameterTypes.length ? parameterTypes[$ - 1].element : parameterTypes[index];
    }
  }

  private struct Resolution {
    MethodSymbol method; /// Null after an error
    Type returnType;
    bool isVariadic;
    Type[] thrown;
    Type[] typeArguments;
  }

  private Candidate candidateFor(MethodSymbol method, Type site, TypeVariable[] extra) {
    Candidate result;
    result.method = method;
    result.variables = extra ~ method.typeParameters;
    foreach (type; method.parameterTypes) {
      result.parameterTypes ~= extra.length ? type : _types.memberType(type, site, method.owner);
    }
    result.returnType = method.isConstructor ? site : _types.memberType(method.returnType, site, method.owner);
    return result;
  }

  private static bool isDeferred(Expression argument) {
    return cast(LambdaExpression) argument || cast(ReferenceExpression) argument;
  }

  /**
   * Choose the method for a call and check the arguments.
   *
   * Params:
   *   classVariables = type parameters of a class whose constructor is called with `<>`
   */
  private Resolution resolveCall(Position position, string name, MethodSymbol[] methods, Type site,
    ref Expression[] arguments, Type expected, Type[] typeArguments = null, TypeVariable[] classVariables = null) {
    Candidate[] candidates;
    MethodSymbol[] hidden;
    foreach (method; methods) {
      if (!isVisible(method.owner, method.modifiers)) {
        hidden ~= method;
        continue;
      }
      const count = method.parameterTypes.length;
      if (arguments.length == count || (method.isVariadic && arguments.length + 1 >= count)) {
        candidates ~= candidateFor(method, site, classVariables);
      }
    }
    if (candidates.length == 0) {
      foreach (ref argument; arguments) {
        if (!isDeferred(argument)) {
          check(argument);
        }
      }
      if (hidden.length == methods.length) {
        error(position, "'" ~ name ~ "' is not visible here");
      } else {
        error(position, "'" ~ name ~ "' cannot be called with " ~ arguments.length.to!string ~ " argument(s), expected "
            ~ signatures(methods));
      }
      return Resolution(null, errorType);
    }

    bool isChecked;
    if (candidates.length > 1) {
      isChecked = true;
      bool hasErrors;
      foreach (ref argument; arguments) {
        if (!isDeferred(argument)) {
          hasErrors |= check(argument).isError;
        }
      }
      candidates = selectApplicable(candidates, arguments);
      if (candidates.length == 0) {
        if (!hasErrors) {
          string types;
          foreach (i, argument; arguments) {
            types ~= (i ? ", " : "") ~ (isDeferred(argument) ? "function" : argument.type.toString);
          }
          error(position, "'" ~ name ~ "' cannot be called with (" ~ types ~ "), expected " ~ signatures(methods));
        }
        return Resolution(null, errorType);
      }
      if (candidates.length > 1) {
        candidates = mostSpecific(candidates, arguments.length);
      }
      if (candidates.length > 1) {
        if (!hasErrors) {
          error(position, "The call of '" ~ name ~ "' is ambiguous, it fits to " ~ candidates[0].method.signature ~ " and "
              ~ candidates[1].method.signature);
        }
        return Resolution(null, errorType);
      }
    } else if (candidates[0].method.isVariadic) {
      // A single argument can be the array itself
      if (arguments.length != candidates[0].parameterTypes.length) {
        candidates[0].isVariadic = true;
      } else if (!isDeferred(arguments[$ - 1])) {
        // Checked without its context, which depends on the way it is passed
        auto last = check(arguments[$ - 1]);
        candidates[0].isVariadic = !last.isNull && !last.isArray && !last.isError
          || last.isArray && !_types.isAssignable(last, _types.erasure(candidates[0].parameterTypes[$ - 1]));
      } else {
        candidates[0].isVariadic = true;
      }
    }
    return apply(position, name, candidates[0], arguments, isChecked, expected, typeArguments);
  }

  private static string signatures(MethodSymbol[] methods) {
    string result;
    foreach (i, method; methods) {
      if (i == 4) {
        return result ~ ", ...";
      }
      result ~= (i ? ", " : "") ~ method.signature;
    }
    return result;
  }

  /// Methods that accept the arguments, tried like in the language specification in three phases.
  private Candidate[] selectApplicable(Candidate[] candidates, Expression[] arguments) {
    foreach (phase; 0 .. 3) {
      Candidate[] result;
      foreach (candidate; candidates) {
        if (phase == 2) {
          if (!candidate.method.isVariadic) {
            continue;
          }
          candidate.isVariadic = true;
        } else if (candidate.parameterTypes.length != arguments.length) {
          continue;
        }
        if (isApplicable(candidate, arguments, phase > 0)) {
          result ~= candidate;
        }
      }
      if (result.length) {
        return result;
      }
    }
    return null;
  }

  private bool isApplicable(Candidate candidate, Expression[] arguments, bool withBoxing) {
    auto inference = Inference(_types, candidate.variables);
    foreach (i, argument; arguments) {
      if (!isDeferred(argument)) {
        inference.fromArgument(candidate.parameter(i), argument.type);
      }
    }
    foreach (i, argument; arguments) {
      auto parameter = _types.parameterBound(inference.apply(candidate.parameter(i)));
      if (isDeferred(argument)) {
        if (!isFunctionCompatible(argument, parameter)) {
          return false;
        }
      } else if (!_types.isAssignable(argument.type, parameter, withBoxing)) {
        return false;
      }
    }
    return true;
  }

  /// Whether the form of a lambda or method reference fits to an interface.
  private bool isFunctionCompatible(Expression argument, Type type) {
    auto method = _types.functionOf(type);
    if (method is null) {
      return false;
    }
    if (auto lambda = cast(LambdaExpression) argument) {
      if (lambda.parameters.length != method.parameterTypes.length) {
        return false;
      }
      if (lambda.expression !is null) {
        return !method.returnType.isVoid || cast(CallExpression) lambda.expression || cast(AssignExpression) lambda.expression
          || cast(NewExpression) lambda.expression || cast(UnaryExpression) lambda.expression;
      }
      return method.returnType.isVoid || returnsValue(lambda.block);
    }
    auto parameters = functionParameters(type, method);
    auto reference = cast(ReferenceExpression) argument;
    return reference.name == "new" || canReference(reference, parameters);
  }

  /// Whether a block has a `return` with a value or never ends.
  private static bool returnsValue(Statement statement) {
    if (auto block = cast(BlockStatement) statement) {
      foreach (item; block.statements) {
        if (returnsValue(item)) {
          return true;
        }
      }
      return block.statements.length && cast(ThrowStatement) block.statements[$ - 1] !is null;
    }
    if (auto result = cast(ReturnStatement) statement) {
      return result.value !is null;
    }
    if (auto item = cast(IfStatement) statement) {
      return returnsValue(item.whenTrue) || (item.whenFalse !is null && returnsValue(item.whenFalse));
    }
    if (auto item = cast(ForStatement) statement) {
      return returnsValue(item.body_);
    }
    if (auto item = cast(ForEachStatement) statement) {
      return returnsValue(item.body_);
    }
    if (auto item = cast(WhileStatement) statement) {
      return returnsValue(item.body_);
    }
    if (auto item = cast(LabeledStatement) statement) {
      return returnsValue(item.body_);
    }
    if (auto item = cast(TryStatement) statement) {
      foreach (clause; item.catches) {
        if (returnsValue(clause.body_)) {
          return true;
        }
      }
      return returnsValue(item.body_) || (item.finally_ !is null && returnsValue(item.finally_));
    }
    if (auto item = cast(SwitchStatement) statement) {
      foreach (part; item.body_.cases) {
        foreach (inner; part.statements) {
          if (returnsValue(inner)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  private Candidate[] mostSpecific(Candidate[] candidates, size_t count) {
    bool isMoreSpecific(Candidate x, Candidate y) {
      foreach (i; 0 .. count) {
        auto left = _types.erasure(x.parameter(i));
        auto right = _types.erasure(y.parameter(i));
        if (_types.functionOf(left) !is null && _types.functionOf(right) !is null) {
          continue;
        }
        if (!_types.isAssignable(left, right, false)) {
          return false;
        }
      }
      return true;
    }

    Candidate[] best;
    foreach (i, candidate; candidates) {
      bool isBest = true;
      foreach (j, other; candidates) {
        isBest &= i == j || isMoreSpecific(candidate, other);
      }
      if (isBest) {
        best ~= candidate;
      }
    }
    if (best.length > 1) {
      // The same signature from several interfaces
      foreach (candidate; best) {
        if (!candidate.method.isAbstract) {
          return [candidate];
        }
      }
      return best[0 .. 1];
    }
    return best.length ? best : candidates;
  }

  /// Infer the type arguments of the chosen method and convert the arguments.
  private Resolution apply(Position position, string name, Candidate candidate, ref Expression[] arguments, bool isChecked,
    Type expected, Type[] typeArguments) {
    auto method = candidate.method;
    auto inference = Inference(_types, candidate.variables);
    if (typeArguments.length) {
      if (typeArguments.length == method.typeParameters.length) {
        inference.exact[$ - typeArguments.length .. $] = typeArguments[];
      } else {
        error(position, "'" ~ name ~ "' needs " ~ method.typeParameters.length.to!string ~ " type argument(s)");
      }
    }
    inference.fromResult(candidate.returnType, expected);
    foreach (i, ref argument; arguments) {
      if (isDeferred(argument)) {
        continue;
      }
      auto parameter = candidate.parameter(i);
      if (!isChecked && argument.type is null) {
        check(argument, _types.parameterBound(inference.apply(parameter)));
      }
      inference.fromArgument(parameter, argument.type);
    }
    bool hasErrors;
    foreach (i, ref argument; arguments) {
      if (isDeferred(argument)) {
        checkFunction(argument, candidate.parameter(i), inference);
        hasErrors |= argument.type.isError;
      }
    }

    foreach (i, argument; arguments) {
      auto parameter = _types.parameterBound(inference.apply(candidate.parameter(i)));
      hasErrors |= argument.type.isError;
      if (argument.type.isVoid) {
        error(argument.position, "The expression has no value");
        hasErrors = true;
      } else if (!_types.isAssignable(argument.type, parameter)) {
        error(argument.position, "'" ~ name ~ "' expects '" ~ parameter.toString ~ "' as argument "
            ~ (i + 1).to!string ~ ", but got '" ~ argument.type.toString ~ "'");
        hasErrors = true;
      }
    }

    auto solution = inference.solution;
    if (!hasErrors) {
      foreach (i, variable; inference.variables) {
        foreach (bound; variable.bounds) {
          auto required = inference.apply(bound);
          if (!_types.isSubtype(solution[i], required)) {
            error(position, "The type '" ~ solution[i].toString ~ "' does not fit to '" ~ variable.name ~ " extends "
                ~ required.toString ~ "' of '" ~ name ~ "'");
          }
        }
      }
    }
    call(method);
    Resolution result;
    result.method = method;
    result.isVariadic = candidate.isVariadic;
    result.typeArguments = solution;
    result.returnType = candidate.returnType.isVoid ? voidType : inference.apply(candidate.returnType);
    foreach (exception; method.exceptions) {
      auto type = inference.apply(exception);
      result.thrown ~= type.isAny ? _types.named("RuntimeException") : _types.erasure(type);
    }
    return result;
  }

  private Type checkCall(CallExpression node, Type expected) {
    Type[] typeArguments;
    foreach (argument; node.typeArguments) {
      typeArguments ~= resolve(argument);
    }
    if (node.name == "this" || node.name == "super") {
      return checkConstructorCall(node);
    }

    Type site;
    MethodSymbol[] methods;
    ClassSymbol qualifier;
    if (node.isSuperCall) {
      site = superType(node);
      if (site is null) {
        return errorType;
      }
      methods = _table.findMethods(site, node.name);
      node.site = _class;
      if (!canReach(_class)) {
        error(node.position, "'super' cannot be used in a static context");
      }
    } else if (node.target is null) {
      // The innermost class that has a method with this name
      for (auto item = _scope; item !is null; item = item.parent) {
        if (item.boundary !is null) {
          methods = _table.findMethods(item.boundary.thisType, node.name);
          if (methods.length) {
            node.site = item.boundary;
            site = item.boundary.thisType;
            break;
          }
        }
      }
    } else {
      qualifier = checkQualifier(node.target);
      site = node.target.type;
      if (site.isError || site.isPrimitive || site.isVoid || site.isNull) {
        if (!site.isError) {
          error(node.position, "'" ~ site.toString ~ "' has no methods");
        }
        checkRemaining(node.arguments);
        return errorType;
      }
      if (site.isArray && node.name == "clone" && node.arguments.length == 0) {
        node.isArrayClone = true;
        return site;
      }
      methods = _table.findMethods(site, node.name);
    }
    if (methods.length == 0) {
      error(node.position, node.target is null && !node.isSuperCall ? "Unknown method '" ~ node.name ~ "'"
          : "'" ~ site.toString ~ "' has no method '" ~ node.name ~ "'");
      checkRemaining(node.arguments);
      return errorType;
    }

    auto resolution = resolveCall(node.position, node.name, methods, site, node.arguments, expected, typeArguments);
    auto method = resolution.method;
    if (method is null) {
      return errorType;
    }
    node.method = method;
    node.isVariadicCall = resolution.isVariadic;
    node.thrown = resolution.thrown;
    if (!method.isStatic) {
      if (qualifier !is null) {
        error(node.position, "The instance method '" ~ method.signature ~ "' needs an object of the class '"
            ~ qualifier.name ~ "'");
      } else if (node.target is null && !node.isSuperCall && !canReach(node.site)) {
        error(node.position, "The instance method '" ~ method.signature ~ "' cannot be called from a static context");
      }
    } else if (node.target !is null && qualifier is null && method.owner.isInterface) {
      error(node.position, "Static methods of interfaces have to be called with the name of the interface");
    }
    if (node.isSuperCall && method.isAbstract) {
      error(node.position, "The abstract method '" ~ method.signature ~ "' cannot be called directly");
    }
    if (method.name == "getClass" && method.owner.isLibrary && method.owner.name == "Object") {
      return _types.named("Class", [Type.wildcard(_types.erasure(site), false)]);
    }
    return resolution.returnType.isVoid ? voidType : _types.upperBound(resolution.returnType);
  }

  /// Report errors in arguments of calls that cannot be resolved.
  private void checkRemaining(ref Expression[] arguments) {
    foreach (ref argument; arguments) {
      if (!isDeferred(argument)) {
        check(argument);
      }
    }
  }

  private Type superType(CallExpression node) {
    if (node.target is null) {
      if (_class.superclass is null) {
        error(node.position, "'super' is not possible in an interface, use 'Interface.super'");
        return null;
      }
      return _class.superclass;
    }
    auto symbol = checkQualifier(node.target);
    if (symbol !is null) {
      foreach (base; _class.interfaces) {
        if (base.symbol is symbol) {
          return base;
        }
      }
      error(node.position, "'" ~ symbol.name ~ "' is not a direct interface of this class");
    }
    return null;
  }

  private Type checkConstructorCall(CallExpression node) {
    auto method = _function.method;
    auto first = method is null || !method.isConstructor || method.declaration.body_.statements.length == 0 ? null
      : cast(ExpressionStatement) method.declaration.body_.statements[0];
    if (first is null || first.expression !is node) {
      error(node.position, "'" ~ node.name ~ "(...)' has to be the first statement of a constructor");
      return voidType;
    }
    auto site = node.name == "this" ? _class.thisType : _class.superclass;
    if (_class.kind == ClassKind.enum_ && node.name == "super") {
      error(node.position, "The constructor of an enum cannot call 'super'");
      return voidType;
    }
    _function.isConstructorCall = true;
    scope (exit) _function.isConstructorCall = false;
    _table.completeMembers(site.symbol);
    auto resolution = resolveCall(node.position, site.symbol.name, site.symbol.constructors, site, node.arguments, null);
    node.method = resolution.method;
    node.isVariadicCall = resolution.isVariadic;
    node.thrown = resolution.thrown;
    if (node.method is method) {
      error(node.position, "The constructor calls itself");
    }
    return voidType;
  }

  /// The machine cannot change texts, so `new String(...)` becomes a call of a method that returns one.
  private CallExpression toTextCreation(NewExpression node) {
    if (node.outer !is null || node.body_ !is null || node.typeNode.names != ["String"]
        || _table.find("String", place) !is _table.library("String")) {
      return null;
    }
    auto name = new NameExpression;
    name.position = node.position;
    name.name = "String";
    auto call = new CallExpression;
    call.position = node.position;
    call.target = name;
    call.name = "$create";
    call.arguments = node.arguments;
    return call;
  }

  private Type checkNew(NewExpression node, Type expected) {
    Type type;
    if (node.outer !is null) {
      auto outer = check(node.outer);
      if (outer.isError) {
        return outer;
      }
      auto symbol = outer.isClass ? _table.findMemberClass(outer.symbol, node.typeNode.names[0]) : null;
      if (symbol is null || symbol.isStaticContext) {
        error(node.position, "'" ~ outer.toString ~ "' has no inner class '" ~ node.typeNode.names[0] ~ "'");
        return errorType;
      }
      _table.completeHeader(symbol);
      Type[] arguments;
      foreach (argument; node.typeNode.arguments) {
        arguments ~= resolve(argument);
      }
      type = Type.of(symbol, arguments);
    } else {
      type = resolve(node.typeNode);
    }
    if (type.isError) {
      checkRemaining(node.arguments);
      return type;
    }
    if (!type.isClass) {
      error(node.position, "'" ~ type.toString ~ "' is not a class");
      return errorType;
    }
    auto symbol = type.symbol;
    _table.completeMembers(symbol);
    if (type.arguments.canFind!(a => a.isWildcard)) {
      error(node.position, "A wildcard is not possible here");
    }
    if (symbol.kind == ClassKind.enum_ && node.enumName is null) {
      error(node.position, "Objects of the enum '" ~ symbol.name ~ "' cannot be created");
      return errorType;
    }
    if (symbol.isAbstract && node.body_ is null) {
      error(node.position, "The " ~ (symbol.isInterface ? "interface" : "abstract class") ~ " '" ~ symbol.name
          ~ "' cannot be instantiated");
      checkRemaining(node.arguments);
      return type;
    }
    if (node.body_ !is null && symbol.isFinal) {
      error(node.position, "The class '" ~ symbol.name ~ "' cannot be extended");
    }

    node.classSymbol = symbol;
    if (symbol.isInterface) {
      if (node.arguments.length) {
        error(node.position, "An interface has no constructor with parameters");
      }
      if (node.typeNode.isDiamond) {
        type = expected !is null && expected.isClass && expected.symbol is symbol ? withoutWildcards(expected) : type;
      }
    } else {
      auto variables = node.typeNode.isDiamond ? symbol.parameters : null;
      auto resolution = resolveCall(node.position, symbol.name, symbol.constructors,
        variables.length ? symbol.thisType : type, node.arguments, expected, null, variables);
      if (resolution.method is null) {
        return variables.length ? errorType : type;
      }
      node.constructor = resolution.method;
      node.isVariadicCall = resolution.isVariadic;
      node.thrown = resolution.thrown;
      if (variables.length) {
        type = resolution.returnType;
      }
    }
    use(symbol);
    if (node.body_ !is null) {
      node.classSymbol = declareAnonymous(node, type);
    }
    checkCreation(node);
    // Enum constants with a body still have the type of the enum
    return node.body_ !is null && node.enumName is null ? Type.of(node.classSymbol) : type;
  }

  private Type withoutWildcards(Type type) {
    Type[] arguments;
    foreach (argument; type.arguments) {
      arguments ~= argument.isWildcard ? (argument.element is null ? _types.object : argument.element) : argument;
    }
    return Type.of(type.symbol, arguments);
  }

  /// Everything that the constructor of an inner class needs has to be available.
  private void checkCreation(NewExpression node) {
    for (auto symbol = node.classSymbol; symbol !is null;
        symbol = symbol.superclass is null ? null : symbol.superclass.symbol) {
      foreach (local; symbol.captures) {
        // Inside of the class itself, its own copy is used
        if (!isInside(_class, symbol)) {
          captureVariable(local, node.position);
        }
      }
      if (symbol.outer is null || (node.outer !is null && symbol is node.classSymbol)) {
        continue;
      }
      if (!canReachHolder(symbol.outer)) {
        error(node.position, "An object of the inner class '" ~ symbol.name ~ "' needs an instance of '"
            ~ symbol.enclosing.name ~ "', which does not exist in a static context");
        return;
      }
    }
  }

  private bool canReachHolder(Holder target) {
    for (Holder holder = _function.holder; holder !is null; holder = holder.outer) {
      if (fitsHolder(holder, target)) {
        return !(_function.isConstructorCall && holder is _function.holder);
      }
    }
    return false;
  }

  /// Objects of subclasses can serve as surrounding instance as well.
  static bool fitsHolder(Holder holder, Holder target) {
    if (holder is target) {
      return true;
    }
    auto symbol = cast(ClassSymbol) holder;
    auto other = cast(ClassSymbol) target;
    return symbol !is null && other !is null && symbol.isSubclassOf(other);
  }

  private ClassSymbol declareAnonymous(NewExpression node, Type base) {
    if (node.body_.symbol !is null) {
      return node.body_.symbol;
    }
    foreach (member; node.body_.members) {
      auto method = cast(MethodDeclaration) member;
      if (method !is null && method.isConstructor) {
        error(method.position, "An anonymous class cannot have constructors");
      }
    }
    const count = _table.all.length;
    auto symbol = _table.declareLocal(node.body_, _class);
    if (base.symbol.isInterface) {
      symbol.interfaces = [base];
    } else {
      symbol.superclass = base;
    }
    prepareLocalClass(symbol);
    analyzeNested(count);
    return symbol;
  }

  // Lambdas and method references

  private Type[] functionParameters(Type type, MethodSymbol method) {
    Type[] result;
    foreach (parameter; method.parameterTypes) {
      auto item = _types.memberType(parameter, type, method.owner);
      // `? super T` gives a T, nothing better is known for `?`
      if (item.isWildcard) {
        item = item.element is null ? anyType : item.element;
      }
      result ~= item;
    }
    return result;
  }

  private Type checkStandaloneFunction(Expression expression, Type expected) {
    if (expected is null || expected.isError) {
      if (expected is null) {
        error(expression.position, "The type of this function is unknown here");
      }
      return errorType;
    }
    auto inference = Inference(_types, null);
    checkFunction(expression, expected, inference);
    return expression.type;
  }

  /// Check a lambda or method reference that is passed to a parameter, and learn from its result.
  private void checkFunction(Expression expression, Type formal, ref Inference inference) {
    expression.type = errorType;
    auto method = _types.functionOf(formal);
    if (method is null) {
      error(expression.position, "A function cannot be converted to '" ~ inference.apply(formal).toString
          ~ "', which is not a functional interface");
      return;
    }
    if (method.typeParameters.length) {
      error(expression.position, "A generic method cannot be implemented by a function");
      return;
    }

    auto reference = cast(ReferenceExpression) expression;
    auto lambda = cast(LambdaExpression) expression;
    ClassSymbol referenceClass;
    if (reference !is null) {
      if (!checkReferenceTarget(reference, referenceClass)) {
        return;
      }
      if (referenceClass !is null && reference.name != "new" && method.parameterTypes.length) {
        // Type::method tells the type of the receiver
        auto first = _types.memberType(method.parameterTypes[0], formal, method.owner);
        if (first.isWildcard && first.element !is null) {
          first = first.element;
        }
        if (inference.apply(first).isAny && _table.findMethods(reference.typeNode is null ? reference.target.type
            : Type.of(referenceClass), reference.name).canFind!(m => !m.isStatic
              && m.parameterTypes.length + 1 == method.parameterTypes.length)) {
          inference.fromArgument(first, Type.of(referenceClass));
        }
      }
    }

    if (lambda !is null) {
      if (lambda.parameters.length != method.parameterTypes.length) {
        error(expression.position, "The lambda needs " ~ method.parameterTypes.length.to!string ~ " parameter(s) for '"
            ~ method.owner.name ~ "." ~ method.signature ~ "'");
        return;
      }
      if (lambda.hasTypes) {
        foreach (i, parameter; lambda.parameters) {
          auto item = _types.memberType(method.parameterTypes[i], formal, method.owner);
          if (item.isWildcard && item.element !is null) {
            item = item.element;
          }
          inference.fromArgument(item, resolve(parameter.typeNode));
        }
      }
    }

    auto type = inference.apply(formal);
    auto parameters = functionParameters(type, method);
    if (reference !is null) {
      lambda = toLambda(reference, referenceClass, parameters);
      if (lambda is null) {
        return;
      }
    }

    // The result may depend on type arguments that only the body can tell
    auto formalResult = _types.memberType(method.returnType, formal, method.owner);
    if (formalResult.isWildcard) {
      formalResult = formalResult.element is null || formalResult.isSuper ? _types.object : formalResult.element;
    }
    const isOpen = !method.returnType.isVoid && isUnknown(formalResult, inference);
    auto result = isOpen ? null : method.returnType.isVoid ? voidType : _types.upperBound(inference.apply(formalResult));
    auto actual = checkLambda(lambda, method, formal.symbol, parameters, result, isOpen ? inference.apply(formalResult) : result);
    if (isOpen) {
      if (actual.isError) {
        return;
      }
      if (actual.isVoid) {
        error(expression.position, "The function has to return a value for '" ~ method.owner.name ~ "." ~ method.signature ~ "'");
        return;
      }
      inference.fromArgument(formalResult, actual);
      lambda.returnType = _types.upperBound(inference.apply(formalResult));
    }
    lambda.type = inference.apply(formal);
    expression.type = lambda.type;
    if (actual.isError) {
      expression.type = errorType;
    }
  }

  /// Whether a type contains type parameters without a known argument.
  private static bool isUnknown(Type type, ref Inference inference) {
    if (type.isVariable) {
      auto solution = inference.solution(true);
      foreach (i, variable; inference.variables) {
        if (variable is type.variable) {
          return solution[i] is null;
        }
      }
      return false;
    }
    foreach (argument; type.arguments) {
      if (isUnknown(argument, inference)) {
        return true;
      }
    }
    return type.element !is null && isUnknown(type.element, inference);
  }

  /// Returns the type of the result, if `result` is null.
  private Type checkLambda(LambdaExpression lambda, MethodSymbol method, ClassSymbol interface_, Type[] parameters, Type result, Type hint) {
    auto holder = new LambdaHolder;
    holder.lambda = lambda;
    holder.outer = _function.holder;
    holder.origin = _function;
    lambda.holder = holder;
    lambda.implemented = method;
    lambda.returnType = result;
    lambda.exceptions = method.exceptions;
    _program.lambdas ~= lambda;
    if (interface_ !in _lambdaInterfaces) {
      _lambdaInterfaces[interface_] = true;
      use(interface_);
      instantiate(interface_);
    }

    auto context = new FunctionContext;
    context.parent = _function;
    context.holder = holder;
    context.owner = _class;
    context.isLambda = true;
    context.returnType = result;
    context.isConstructorCall = false;
    lambda.context = context;

    auto savedFunction = _function;
    auto savedTargets = _targets;
    auto savedScope = _scope;
    scope (exit) {
      _function = savedFunction;
      _targets = savedTargets;
      _scope = savedScope;
    }
    _function = context;
    _targets = null;
    _scope = new LocalScope(_scope);
    foreach (i, parameter; lambda.parameters) {
      auto type = _types.upperBound(parameters[i]);
      if (lambda.hasTypes) {
        auto declared = resolve(parameter.typeNode);
        if (declared.isPrimitive != type.isPrimitive || !_types.isSame(declared, type)) {
          error(parameter.position, "The parameter needs the type '" ~ type.toString ~ "'");
        }
        type = declared;
      }
      auto local = declareLocal(parameter.name, type, parameter.position, parameter.isFinal);
      local.hasInitializer = true;
      lambda.locals ~= local;
      lambda.parameterTypes ~= type;
    }

    Type actual = result;
    if (lambda.expression !is null) {
      if (result is null) {
        actual = check(lambda.expression, hint);
        if (actual.isNull) {
          actual = anyType;
        }
      } else if (result.isVoid) {
        check(lambda.expression);
        if (!cast(CallExpression) lambda.expression && !cast(AssignExpression) lambda.expression
            && !cast(NewExpression) lambda.expression && !(cast(UnaryExpression) lambda.expression
              && (cast(UnaryExpression) lambda.expression).operator >= UnaryOperator.preIncrement)) {
          error(lambda.expression.position, "The lambda must not return a value here");
        }
      } else {
        checkAssignable(lambda.expression, result);
        if (lambda.expression.type.isError) {
          actual = errorType;
        }
      }
    } else {
      analyzeBlock(lambda.block);
      if (result is null) {
        actual = context.returned.length ? context.returned[0] : voidType;
        foreach (type; context.returned[context.returned.length ? 1 : 0 .. $]) {
          if (type.isError || actual.isError) {
            actual = errorType;
          } else if (type.isVoid || actual.isVoid) {
            actual = voidType;
          } else if (type.kind != actual.kind || !_types.isSame(type, actual)) {
            actual = type.isNumeric && actual.isNumeric ? TypeSystem.promoted(type, actual) : _types.commonType(actual, type);
          }
        }
      }
    }
    return actual;
  }

  /// Find out whether the part before `::` is a class. Returns false after an error.
  private bool checkReferenceTarget(ReferenceExpression reference, out ClassSymbol symbol) {
    if (reference.typeNode !is null) {
      auto type = resolve(reference.typeNode);
      if (type.isClass) {
        symbol = type.symbol;
      }
      return !type.isError;
    }
    symbol = checkQualifier(reference.target);
    if (symbol !is null) {
      auto node = new TypeNode;
      node.position = reference.target.position;
      node.kind = TypeKind.class_;
      node.names = qualifiedName(reference.target);
      node.isDiamond = symbol.parameters.length > 0 && reference.name == "new";
      reference.typeNode = node;
    }
    return !reference.target.type.isError;
  }

  private bool accepts(MethodSymbol method, Type site, Type[] arguments) {
    if (arguments.length != method.parameterTypes.length && !(method.isVariadic
        && arguments.length + 1 >= method.parameterTypes.length)) {
      return false;
    }
    auto inference = Inference(_types, method.typeParameters);
    auto candidate = candidateFor(method, site, null);
    foreach (isVariadic; [false, true]) {
      if (isVariadic ? !method.isVariadic : arguments.length != method.parameterTypes.length) {
        continue;
      }
      candidate.isVariadic = isVariadic;
      bool fits = true;
      foreach (i, argument; arguments) {
        inference.fromArgument(candidate.parameter(i), argument);
      }
      foreach (i, argument; arguments) {
        fits &= _types.isAssignable(argument, _types.parameterBound(inference.apply(candidate.parameter(i))));
      }
      if (fits) {
        return true;
      }
    }
    return false;
  }

  /// Whether a method reference can be called with the parameters.
  private bool canReference(ReferenceExpression reference, Type[] parameters) {
    ClassSymbol symbol;
    if (!checkReferenceTarget(reference, symbol)) {
      return false;
    }
    if (symbol is null) {
      return _table.findMethods(reference.target.type, reference.name).canFind!(m => accepts(m, reference.target.type, parameters));
    }
    return findReferenced(symbol, resolve(reference.typeNode), reference.name, parameters, true)
      || findReferenced(symbol, resolve(reference.typeNode), reference.name, parameters, false);
  }

  private bool findReferenced(ClassSymbol symbol, Type site, string name, Type[] parameters, bool isStatic) {
    foreach (method; _table.findMethods(site, name)) {
      if (method.isStatic != isStatic) {
        continue;
      }
      if (isStatic ? accepts(method, site, parameters)
          : parameters.length > 0 && _types.isAssignable(parameters[0], _types.erasure(site)) && accepts(method, site, parameters[1 .. $])) {
        return true;
      }
    }
    return false;
  }

  /// Rewrite `x::f` as `(a, b) -> x.f(a, b)`. Returns null after an error.
  private LambdaExpression toLambda(ReferenceExpression reference, ClassSymbol symbol, Type[] parameters) {
    const position = reference.position;
    auto lambda = new LambdaExpression;
    lambda.position = position;
    Expression[] arguments;
    foreach (i; 0 .. parameters.length) {
      auto parameter = new ParameterNode;
      parameter.position = position;
      parameter.name = "$" ~ i.to!string ~ "_" ~ position.line.to!string ~ "_" ~ position.column.to!string;
      lambda.parameters ~= parameter;
      auto name = new NameExpression;
      name.position = position;
      name.name = parameter.name;
      arguments ~= name;
    }
    reference.lambda = lambda;

    if (reference.name == "new") {
      if (reference.typeNode.dimensions) {
        auto array = new NewArrayExpression;
        array.position = position;
        array.elementNode = new TypeNode;
        array.elementNode.position = position;
        array.elementNode.kind = reference.typeNode.kind;
        array.elementNode.names = reference.typeNode.names;
        array.extraDimensions = reference.typeNode.dimensions - 1;
        array.sizes = arguments;
        lambda.expression = array;
        return lambda;
      }
      auto creation = new NewExpression;
      creation.position = position;
      creation.typeNode = reference.typeNode;
      creation.arguments = arguments;
      lambda.expression = creation;
      return lambda;
    }

    auto call = new CallExpression;
    call.position = position;
    call.name = reference.name;
    call.arguments = arguments;
    lambda.expression = call;
    if (symbol !is null) {
      auto site = resolve(reference.typeNode);
      const hasStatic = findReferenced(symbol, site, reference.name, parameters, true);
      if (!hasStatic && !findReferenced(symbol, site, reference.name, parameters, false)) {
        string types;
        foreach (i, parameter; parameters) {
          types ~= (i ? ", " : "") ~ parameter.toString;
        }
        error(position, "'" ~ symbol.name ~ "' has no method '" ~ reference.name ~ "' for the parameters (" ~ types ~ ")");
        return null;
      }
      if (hasStatic) {
        auto name = new NameExpression;
        name.position = position;
        name.name = symbol.name;
        call.target = reference.target is null ? name : reference.target;
      } else {
        call.target = arguments[0];
        call.arguments = arguments[1 .. $];
      }
      return lambda;
    }

    if (reference.target is null) {
      error(position, "Only 'new' can be used behind '::' for this type");
      return null;
    }
    if (cast(ThisExpression) reference.target) {
      call.target = reference.target;
      return lambda;
    }
    // The object is evaluated once, when the function is created
    if (reference.receiver is null) {
      auto local = new LocalSymbol;
      local.name = "$receiver";
      local.type = reference.target.type;
      local.position = position;
      local.owner = _function;
      local.hasInitializer = true;
      reference.receiver = local;
    }
    auto receiver = new NameExpression;
    receiver.position = position;
    receiver.name = "$receiver";
    receiver.local = reference.receiver;
    call.target = receiver;
    return lambda;
  }
}
