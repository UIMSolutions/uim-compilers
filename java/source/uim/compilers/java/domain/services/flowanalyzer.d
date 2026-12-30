module uim.compilers.java.domain.services.flowanalyzer;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.analyzer;
import uim.compilers.java.domain.services.typesystem;
import uim.compilers.java.domain.types;

@safe:

/// Set of variable numbers.
private struct VariableSet {
  size_t[] words;

  bool contains(int number) const {
    const index = number / (size_t.sizeof * 8);
    return index < words.length && (words[index] >> (number % (size_t.sizeof * 8)) & 1);
  }

  /// Sets are shared until they are changed.
  void add(int number) {
    const index = number / (size_t.sizeof * 8);
    auto copy = new size_t[index >= words.length ? index + 1 : words.length];
    copy[0 .. words.length] = words[];
    copy[index] |= cast(size_t) 1 << (number % (size_t.sizeof * 8));
    words = copy;
  }

  VariableSet intersection(const VariableSet other) const {
    if (words is other.words) {
      return VariableSet(words.dup);
    }
    VariableSet result;
    result.words.length = words.length < other.words.length ? words.length : other.words.length;
    foreach (i, ref word; result.words) {
      word = words[i] & other.words[i];
    }
    return result;
  }

  VariableSet united(const VariableSet other) const {
    if (words.length < other.words.length) {
      return other.united(this);
    }
    VariableSet result;
    result.words = words.dup;
    foreach (i, word; other.words) {
      result.words[i] |= word;
    }
    return result;
  }

  VariableSet without(const VariableSet other) const {
    VariableSet result;
    result.words = words.dup;
    foreach (i, ref word; result.words) {
      word &= i < other.words.length ? ~other.words[i] : size_t.max;
    }
    return result;
  }
}

/// What is known about the variables at one point of the program.
private struct State {
  VariableSet assigned; /// Certainly have a value
  VariableSet touched;  /// Possibly have a value
  bool isUnreachable;   /// Every statement about the variables is true

  static State join(State x, State y) {
    if (x.isUnreachable) {
      return y;
    }
    if (y.isUnreachable) {
      return x;
    }
    return State(x.assigned.intersection(y.assigned), x.touched.united(y.touched));
  }
}

/**
 * Follows the possible paths through a method.
 *
 * Reports variables without a value, unreachable statements, missing results
 * and checked exceptions that are neither caught nor declared.
 */
struct FlowAnalyzer {
  private TypeSystem _types;
  private DiagnosticBag _diagnostics;

  private State _state;
  private bool _isAlive = true;
  private LocalSymbol[] _variables;
  private int[] _loopDepths; /// Of the declaration of every variable
  private int _loopDepth;
  private VariableSet _changed; /// All variables with an assignment so far

  /// Target of `break`, `continue` and `yield`
  private static final class Target {
    Object key;
    State exits = State(VariableSet.init, VariableSet.init, true);
    bool hasExit;
    State repeats = State(VariableSet.init, VariableSet.init, true);
    bool hasRepeat;
  }

  private Target[] _targets;

  /// Exceptions that a try statement or method handles
  private static final class Guard {
    Type[] accepted;
    bool isFunction;
    Type[] passed; /// Checked exceptions from the try block
  }

  private Guard[] _guards;
  private Type[][LocalSymbol] _rethrown;

  this(TypeSystem types, DiagnosticBag diagnostics) {
    _types = types;
    _diagnostics = diagnostics;
  }

  void checkMethod(MethodSymbol method) {
    auto declaration = method.declaration;
    enterFunction(method.exceptions);
    foreach (local; declaration.locals) {
      declare(local, true);
    }
    scan(declaration.body_);
    if (_isAlive && !method.returnType.isVoid) {
      _diagnostics.error(declaration.body_.end, "The method '" ~ method.name ~ "' has to return a value");
    }
  }

  /**
   * Check that every final field gets exactly one value.
   *
   * The code was already checked, so this instance needs an own bag for repeated messages.
   */
  void checkFinalFields(ClassSymbol symbol, DiagnosticBag diagnostics) {
    checkFinalFields(symbol, diagnostics, true);
    checkFinalFields(symbol, diagnostics, false);
  }

  private void checkFinalFields(ClassSymbol symbol, DiagnosticBag diagnostics, bool isStatic) {
    _finals = null;
    _finalDiagnostics = diagnostics;
    foreach (field; symbol.fieldList) {
      if (field.isFinal && field.isStatic == isStatic && field.declaration !is null
          && field.declaration.initializer is null) {
        auto local = new LocalSymbol;
        local.name = field.name;
        local.position = field.declaration.position;
        local.isFinal = true;
        _finals[field] = local;
        declare(local, false);
      }
    }
    if (_finals.length == 0) {
      return;
    }
    foreach (member; symbol.declaration.members) {
      if (((member.modifiers & Modifier.static_) != 0) != isStatic) {
        continue;
      }
      enterFunction([_types.named("Throwable")]);
      _isAlive = true;
      if (auto field = cast(FieldDeclaration) member) {
        scan(field.initializer);
      } else if (auto initializer = cast(InitializerDeclaration) member) {
        scan(initializer.body_);
      }
    }
    if (isStatic) {
      requireFinals(symbol.declaration.position);
      return;
    }
    auto start = _state;
    bool hasConstructor;
    foreach (constructor; symbol.constructors) {
      if (constructor.declaration is null || constructor.declaration.body_ is null
          || Analyzer.calledConstructor(constructor) !is null) {
        hasConstructor |= constructor.declaration !is null;
        continue;
      }
      hasConstructor = true;
      _state = start;
      _isAlive = true;
      foreach (local; constructor.declaration.locals) {
        declare(local, true);
      }
      scan(constructor.declaration.body_);
      if (_isAlive) {
        requireFinals(constructor.declaration.position);
      }
    }
    if (!hasConstructor) {
      requireFinals(symbol.declaration.position);
    }
  }

  /// All final fields need a value when a constructor ends.
  private void requireFinals(Position position) {
    foreach (field, local; _finals) {
      if (!_state.isUnreachable && !_state.assigned.contains(local.number)) {
        _finalDiagnostics.error(position, "The final field '" ~ field.name ~ "' does not get a value");
      }
    }
  }

  private LocalSymbol[FieldSymbol] _finals;  /// Stand-ins for the fields in checkFinalFields()
  private DiagnosticBag _finalDiagnostics;
  private int _lambdaDepth;

  /// Variable that an assignment changes, or null.
  private LocalSymbol targetOf(Expression target) {
    FieldSymbol field;
    if (auto name = cast(NameExpression) target) {
      if (name.local !is null) {
        return name.local;
      }
      field = name.field;
    } else if (auto access = cast(FieldExpression) target) {
      field = cast(ThisExpression) access.target ? access.field : null;
    }
    auto known = field in _finals;
    return known is null ? null : *known;
  }

  /// Check the initial value of a field.
  void checkExpression(Expression expression) {
    enterFunction(null);
    scan(expression);
  }

  void checkInitializer(BlockStatement body_) {
    enterFunction(null);
    scan(body_);
  }

  private void enterFunction(Type[] exceptions) {
    auto guard = new Guard;
    guard.isFunction = true;
    guard.accepted = exceptions;
    _guards ~= guard;
  }

  // Variables

  private void declare(LocalSymbol local, bool isAssigned) {
    local.number = cast(int) _variables.length;
    _variables ~= local;
    _loopDepths ~= _loopDepth;
    if (isAssigned) {
      _state.assigned.add(local.number);
      _state.touched.add(local.number);
    }
  }

  /// Variables of surrounding functions are not known here.
  private bool isKnown(LocalSymbol local) const {
    return local.number < _variables.length && _variables[local.number] is local;
  }

  private void use(LocalSymbol local, Position position) {
    if (isKnown(local) && !_state.isUnreachable && !_state.assigned.contains(local.number)) {
      _diagnostics.error(position, "The variable '" ~ local.name ~ "' may not have a value yet");
      _state.assigned.add(local.number);
    }
  }

  private void assign(LocalSymbol local, Position position) {
    if (!isKnown(local)) {
      return;
    }
    if (_state.touched.contains(local.number) || _loopDepth > _loopDepths[local.number]) {
      if (local.isFinal && !local.isReassigned) {
        const isField = local.owner is null;
        (isField ? _finalDiagnostics : _diagnostics).error(position,
          "The final " ~ (isField ? "field" : "variable") ~ " '" ~ local.name ~ "' may already have a value");
      }
      local.isReassigned = true;
    }
    if (!_state.assigned.contains(local.number)) {
      _state.assigned.add(local.number);
    }
    if (!_state.touched.contains(local.number)) {
      _state.touched.add(local.number);
    }
    if (!_changed.contains(local.number)) {
      _changed.add(local.number);
    }
  }

  // Exceptions

  private bool isChecked(Type type) {
    return !type.isError && !_types.isSubtype(type, _types.named("RuntimeException"))
      && !_types.isSubtype(type, _types.named("Error"));
  }

  private void raise(Type type, Position position) {
    if (!isChecked(type)) {
      return;
    }
    foreach_reverse (guard; _guards) {
      if (!guard.isFunction) {
        guard.passed ~= type;
      }
      foreach (accepted; guard.accepted) {
        if (accepted.isError || _types.isSubtype(type, accepted)) {
          return;
        }
      }
      if (guard.isFunction) {
        break;
      }
    }
    _diagnostics.error(position, "The exception '" ~ type.toString ~ "' has to be caught or declared with 'throws'");
  }

  // Targets

  private Target enterTarget(Object key) {
    auto target = new Target;
    target.key = key;
    _targets ~= target;
    return target;
  }

  private void leaveTarget() {
    _targets.length--;
  }

  private void exitTo(Object key, bool isRepeat) {
    foreach_reverse (target; _targets) {
      if (target.key is key) {
        if (isRepeat) {
          target.repeats = State.join(target.repeats, _state);
          target.hasRepeat |= _isAlive;
        } else {
          target.exits = State.join(target.exits, _state);
          target.hasExit |= _isAlive;
        }
        break;
      }
    }
    stop();
  }

  private void stop() {
    _isAlive = false;
    _state.isUnreachable = true;
  }

  // Statements

  private void scan(Statement statement) {
    auto block = cast(BlockStatement) statement;
    if (!_isAlive && !(block !is null && block.statements.length == 0)) {
      _diagnostics.error(statement.position, "This statement can never be reached");
      _isAlive = true;
    }
    if (block !is null) {
      foreach (item; block.statements) {
        scan(item);
      }
    } else if (auto expression = cast(ExpressionStatement) statement) {
      scan(expression.expression);
    } else if (auto variable = cast(VariableStatement) statement) {
      if (variable.initializer !is null) {
        declare(variable.local, false);
        scan(variable.initializer);
        _state.assigned.add(variable.local.number);
        _state.touched.add(variable.local.number);
      } else {
        declare(variable.local, false);
      }
    } else if (auto conditional = cast(IfStatement) statement) {
      State whenTrue, whenFalse;
      scanCondition(conditional.condition, whenTrue, whenFalse);
      _state = whenTrue;
      scan(conditional.whenTrue);
      auto state = _state;
      const isAlive = _isAlive;
      _state = whenFalse;
      _isAlive = true;
      if (conditional.whenFalse !is null) {
        scan(conditional.whenFalse);
      }
      _state = State.join(state, _state);
      _isAlive |= isAlive;
    } else if (auto loop = cast(WhileStatement) statement) {
      scanWhile(loop);
    } else if (auto loop = cast(ForStatement) statement) {
      foreach (item; loop.initializers) {
        scan(item);
      }
      _loopDepth++;
      auto target = enterTarget(loop);
      State whenTrue = _state, whenFalse = _state;
      whenFalse.isUnreachable = true;
      const isEndless = loop.condition is null || loop.condition.constant.isTrue;
      if (loop.condition !is null) {
        scanCondition(loop.condition, whenTrue, whenFalse);
        _isAlive = !loop.condition.constant.isFalse;
      }
      _state = whenTrue;
      scan(loop.body_);
      _state = State.join(_state, target.repeats);
      foreach (update; loop.updates) {
        scan(update);
      }
      leaveTarget();
      _loopDepth--;
      _state = State.join(whenFalse, target.exits);
      _isAlive = !isEndless || target.hasExit;
    } else if (auto loop = cast(ForEachStatement) statement) {
      scan(loop.iterable);
      if (loop.iterator !is null) {
        // Declared by the library without exceptions
      }
      auto before = _state;
      _loopDepth++;
      auto target = enterTarget(loop);
      declare(loop.local, true);
      scan(loop.body_);
      leaveTarget();
      _loopDepth--;
      _state = State.join(before, target.exits);
      _isAlive = true;
    } else if (auto result = cast(ReturnStatement) statement) {
      if (result.value !is null) {
        scan(result.value);
      }
      if (_lambdaDepth == 0) {
        requireFinals(result.position);
      }
      stop();
    } else if (auto jump = cast(JumpStatement) statement) {
      exitTo(jump.target, jump.isContinue);
    } else if (auto result = cast(YieldStatement) statement) {
      scan(result.value);
      exitTo(result.target, false);
    } else if (auto labeled = cast(LabeledStatement) statement) {
      auto target = enterTarget(labeled);
      scan(labeled.body_);
      leaveTarget();
      _state = State.join(_state, target.exits);
      _isAlive |= target.hasExit;
    } else if (auto thrown = cast(ThrowStatement) statement) {
      scanThrow(thrown);
    } else if (auto guarded = cast(TryStatement) statement) {
      scanTry(guarded);
    } else if (auto choice = cast(SwitchStatement) statement) {
      scanSwitch(choice.body_, choice);
    } else if (auto assertion = cast(AssertStatement) statement) {
      auto before = _state;
      State whenTrue, whenFalse;
      scanCondition(assertion.condition, whenTrue, whenFalse);
      if (assertion.message !is null) {
        _state = whenFalse;
        scan(assertion.message);
      }
      _state = before;
    } else if (auto guarded = cast(SynchronizedStatement) statement) {
      scan(guarded.lock);
      scan(guarded.body_);
    }
  }

  private void scanWhile(WhileStatement loop) {
    _loopDepth++;
    auto target = enterTarget(loop);
    State whenTrue, whenFalse;
    if (loop.isDoWhile) {
      scan(loop.body_);
      _state = State.join(_state, target.repeats);
      const reachesCondition = _isAlive || target.hasRepeat;
      scanCondition(loop.condition, whenTrue, whenFalse);
      _isAlive = (reachesCondition && !loop.condition.constant.isTrue) || target.hasExit;
    } else {
      scanCondition(loop.condition, whenTrue, whenFalse);
      _state = whenTrue;
      _isAlive = !loop.condition.constant.isFalse;
      scan(loop.body_);
      _isAlive = !loop.condition.constant.isTrue || target.hasExit;
    }
    leaveTarget();
    _loopDepth--;
    _state = State.join(whenFalse, target.exits);
  }

  private void scanThrow(ThrowStatement statement) {
    scan(statement.value);
    auto name = cast(NameExpression) statement.value;
    if (name !is null && name.local !is null && !name.local.isReassigned) {
      // Only the exceptions of the try block can leave a catch clause that throws its own again
      if (auto exceptions = name.local in _rethrown) {
        foreach (type; *exceptions) {
          raise(type, statement.position);
        }
        stop();
        return;
      }
    }
    raise(statement.value.type, statement.position);
    stop();
  }

  private void scanTry(TryStatement statement) {
    auto before = _state;
    const changedBefore = _changed;
    auto guard = new Guard;
    foreach (clause; statement.catches) {
      guard.accepted ~= clause.types;
    }
    _guards ~= guard;
    foreach (resource; statement.resources) {
      scan(resource);
    }
    foreach (type; statement.closeExceptions) {
      raise(type, statement.position);
    }
    scan(statement.body_);
    _guards.length--;

    State interrupted() {
      auto result = before;
      result.touched = before.touched.united(_changed.without(changedBefore));
      return result;
    }

    auto after = _state;
    bool isAlive = _isAlive;
    foreach (clause; statement.catches) {
      _state = interrupted();
      _isAlive = true;
      declare(clause.local, true);
      Type[] passed;
      foreach (type; guard.passed) {
        foreach (caught; clause.types) {
          if (_types.isSubtype(type, caught)) {
            passed ~= type;
          }
        }
      }
      foreach (caught; clause.types) {
        checkCaught(caught, guard.passed, clause.position);
      }
      _rethrown[clause.local] = passed;
      scan(clause.body_);
      after = State.join(after, _state);
      isAlive |= _isAlive;
    }
    if (statement.finally_ !is null) {
      _state = interrupted();
      _isAlive = true;
      scan(statement.finally_);
      if (_isAlive) {
        after.assigned = after.assigned.united(_state.assigned);
        after.touched = after.touched.united(_state.touched);
        _isAlive = isAlive;
      } else {
        after.isUnreachable = true;
      }
    } else {
      _isAlive = isAlive;
    }
    _state = after;
  }

  /// Catching a checked exception that never occurs is a mistake.
  private void checkCaught(Type caught, Type[] passed, Position position) {
    if (!isChecked(caught) || caught.isClassNamed("Exception") || caught.isClassNamed("Throwable")) {
      return;
    }
    foreach (type; passed) {
      if (_types.isSubtype(type, caught) || _types.isSubtype(caught, type)) {
        return;
      }
    }
    _diagnostics.error(position, "The exception '" ~ caught.toString ~ "' is never thrown in the 'try' block");
  }

  private void scanSwitch(SwitchBody body_, Object key) {
    scan(body_.subject);
    auto start = _state;
    auto target = enterTarget(key);
    bool hasDefault = body_.isExhaustive;
    stop();
    foreach (item; body_.cases) {
      hasDefault |= item.hasDefault;
      // Old-style groups can also be entered from the previous one
      _state = body_.isArrow ? start : State.join(_state, start);
      _isAlive = true;
      if (item.local !is null) {
        declare(item.local, true);
      }
      if (item.guard !is null) {
        State whenTrue, whenFalse;
        scanCondition(item.guard, whenTrue, whenFalse);
        _state = whenTrue;
      }
      if (item.result !is null) {
        scan(item.result);
        exitTo(key, false);
      } else {
        foreach (statement; item.statements) {
          scan(statement);
        }
        if (body_.isArrow) {
          if (body_.isExpression && _isAlive) {
            _diagnostics.error(item.position, "This case has to give a result with 'yield'");
          }
          exitTo(key, false);
        }
      }
    }
    if (body_.isExpression) {
      if (_isAlive) {
        _diagnostics.error(body_.end, "The switch expression has to give a result with 'yield'");
      }
      _state = target.exits;
      _isAlive = true; // A switch that always throws ends the program anyway
    } else {
      if (!hasDefault || body_.cases.length == 0) {
        _state = State.join(_state, start);
        _isAlive = true;
      }
      _state = State.join(_state, target.exits);
      _isAlive |= target.hasExit;
    }
    leaveTarget();
  }

  // Expressions

  /// Scan a condition and tell both outcomes apart.
  private void scanCondition(Expression expression, out State whenTrue, out State whenFalse) {
    if (expression.constant.isDefined) {
      whenTrue = whenFalse = _state;
      if (expression.constant.isTrue) {
        whenFalse.isUnreachable = true;
      } else {
        whenTrue.isUnreachable = true;
      }
      return;
    }
    if (auto unary = cast(UnaryExpression) expression) {
      if (unary.operator == UnaryOperator.not) {
        scanCondition(unary.operand, whenFalse, whenTrue);
        return;
      }
    } else if (auto binary = cast(BinaryExpression) expression) {
      if (binary.operator == BinaryOperator.conditionalAnd || binary.operator == BinaryOperator.conditionalOr) {
        State leftTrue, leftFalse;
        scanCondition(binary.left, leftTrue, leftFalse);
        const isAnd = binary.operator == BinaryOperator.conditionalAnd;
        _state = isAnd ? leftTrue : leftFalse;
        State rightTrue, rightFalse;
        scanCondition(binary.right, rightTrue, rightFalse);
        whenTrue = isAnd ? rightTrue : State.join(leftTrue, rightTrue);
        whenFalse = isAnd ? State.join(leftFalse, rightFalse) : rightFalse;
        return;
      }
    }
    scan(expression);
    whenTrue = whenFalse = _state;
  }

  private void scan(Expression expression) {
    if (expression is null) {
      return;
    }
    if (auto name = cast(NameExpression) expression) {
      if (name.local !is null) {
        use(name.local, name.position);
      }
    } else if (auto call = cast(CallExpression) expression) {
      if (call.target !is null) {
        scan(call.target);
      }
      foreach (argument; call.arguments) {
        scan(argument);
      }
      foreach (type; call.thrown) {
        raise(type, call.position);
      }
    } else if (auto binary = cast(BinaryExpression) expression) {
      if (binary.operator == BinaryOperator.conditionalAnd || binary.operator == BinaryOperator.conditionalOr) {
        State whenTrue, whenFalse;
        scanCondition(binary, whenTrue, whenFalse);
        _state = State.join(whenTrue, whenFalse);
      } else {
        scan(binary.left);
        scan(binary.right);
      }
    } else if (auto unary = cast(UnaryExpression) expression) {
      scan(unary.operand);
      auto name = cast(NameExpression) unary.operand;
      if (unary.operator >= UnaryOperator.preIncrement && name !is null && name.local !is null) {
        assign(name.local, name.position);
      }
    } else if (auto assignment = cast(AssignExpression) expression) {
      auto target = targetOf(assignment.target);
      if (target is null || assignment.operator != BinaryOperator.none) {
        scan(assignment.target);
      }
      scan(assignment.value);
      if (target !is null) {
        assign(target, assignment.target.position);
      }
    } else if (auto field = cast(FieldExpression) expression) {
      if (field.classSymbol is null) {
        scan(field.target);
      }
    } else if (auto index = cast(IndexExpression) expression) {
      scan(index.array);
      scan(index.index);
    } else if (auto creation = cast(NewExpression) expression) {
      scan(creation.outer);
      foreach (argument; creation.arguments) {
        scan(argument);
      }
      foreach (type; creation.thrown) {
        raise(type, creation.position);
      }
    } else if (auto conditional = cast(ConditionalExpression) expression) {
      State whenTrue, whenFalse;
      scanCondition(conditional.condition, whenTrue, whenFalse);
      _state = whenTrue;
      scan(conditional.whenTrue);
      auto state = _state;
      _state = whenFalse;
      scan(conditional.whenFalse);
      _state = State.join(state, _state);
    } else if (auto cast_ = cast(CastExpression) expression) {
      scan(cast_.operand);
    } else if (auto test = cast(InstanceOfExpression) expression) {
      scan(test.operand);
      if (test.local !is null) {
        declare(test.local, true);
      }
    } else if (auto array = cast(NewArrayExpression) expression) {
      foreach (size; array.sizes) {
        scan(size);
      }
      scan(array.initializer);
    } else if (auto array = cast(ArrayExpression) expression) {
      foreach (element; array.elements) {
        scan(element);
      }
    } else if (auto lambda = cast(LambdaExpression) expression) {
      scanLambda(lambda);
    } else if (auto reference = cast(ReferenceExpression) expression) {
      if (reference.receiver !is null) {
        scan(reference.target);
        declare(reference.receiver, true);
      }
      scanLambda(reference.lambda);
    } else if (auto choice = cast(SwitchExpression) expression) {
      scanSwitch(choice.body_, choice.body_);
    }
  }

  private void scanLambda(LambdaExpression lambda) {
    if (lambda is null || lambda.context is null) {
      return;
    }
    auto state = _state;
    const isAlive = _isAlive;
    auto targets = _targets;
    _targets = null;
    enterFunction(lambda.exceptions);
    _lambdaDepth++;
    _isAlive = true;
    foreach (local; lambda.locals) {
      declare(local, true);
    }
    if (lambda.expression !is null) {
      scan(lambda.expression);
    } else {
      scan(lambda.block);
      if (_isAlive && lambda.returnType !is null && !lambda.returnType.isVoid) {
        _diagnostics.error(lambda.block.end, "The lambda has to return a value");
      }
    }
    _lambdaDepth--;
    _guards.length--;
    _targets = targets;
    _state = state;
    _isAlive = isAlive;
  }
}
