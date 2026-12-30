module uim.compilers.python.domain.services.codegenerator;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.constantfolder;
import uim.compilers.python.domain.types;

@safe:

/// Translates the analyzed syntax tree into bytecode.
struct CodeGenerator {
  /// Something that `break`, `continue` or `return` has to leave in an orderly way.
  private enum BlockKind {
    loop,
    handled, /// Body of `try` with `except`
    guarded, /// Body of `try` with `finally`, or of `with`
    cleanup  /// The `finally` block itself, its return address is on the stack
  }

  private struct Block {
    BlockKind kind;
    int breakLabel;
    int continueLabel;
    bool hasIterator;
    int cleanupLabel;
  }

  /// State of the function that is being generated
  private struct Unit {
    Code code;
    Scope scope_;
    Block[] blocks;
    int[] activeExceptions; /// Locals with the exceptions of surrounding handlers
    int[] labels;           /// Address of every label
    int[string] names;
    int[string] constants;
  }

  private ProgramTree _tree;
  private Unit _unit;
  private uint _line = 1;
  private int[string] _globals;
  private string[] _globalNames;

  this(ProgramTree tree) {
    _tree = tree;
  }

  Bytecode generate() {
    begin("<module>", _tree.scope_);
    emit(_tree.body);
    emitNone();
    emit(Opcode.return_);
    auto main = finish();
    return Bytecode(main, _globalNames);
  }

  // Units

  private Unit begin(string name, Scope scope_) {
    auto outer = _unit;
    _unit = Unit.init;
    _unit.code = new Code;
    _unit.code.name = name;
    _unit.scope_ = scope_;
    _unit.code.isGenerator = scope_.isGenerator;
    _unit.code.isClassBody = scope_.kind == ScopeKind.class_;
    _unit.code.locals.length = scope_.locals.length;
    foreach (local, slot; scope_.locals) {
      _unit.code.locals[slot] = local;
    }
    _unit.code.ownCells = cast(int) scope_.captured.length;
    _unit.code.cells = scope_.captured ~ scope_.free;
    return outer;
  }

  /// Replace the labels by addresses.
  private Code finish() {
    foreach (ref instruction; _unit.code.instructions) {
      if (isJump(instruction.opcode)) {
        instruction.a = _unit.labels[instruction.a];
      } else if (instruction.opcode == Opcode.withExit || instruction.opcode == Opcode.loadNamespace) {
        instruction.b = _unit.labels[instruction.b];
      }
    }
    return _unit.code;
  }

  private static bool isJump(Opcode opcode) {
    switch (opcode) with (Opcode) {
      case jump, jumpIfFalse, jumpIfTrue, jumpIfFalseOrPop, jumpIfTrueOrPop, jumpUnless, forNext, setupTry, pushAddress:
        return true;
      default:
        return false;
    }
  }

  /// Close the current unit and create its function or class body in the surrounding one.
  private int closeInto(Unit outer) {
    auto code = finish();
    _unit = outer;
    foreach (name; code.cells[code.ownCells .. $]) {
      code.closure ~= _unit.scope_.cells[name];
    }
    _unit.code.children ~= code;
    return cast(int) _unit.code.children.length - 1;
  }

  // Instructions

  private void emit(Opcode opcode, int a = 0, int b = 0) {
    _unit.code.instructions ~= Instruction(opcode, a, b);
    _unit.code.lines ~= _line;
  }

  private int createLabel() {
    _unit.labels ~= -1;
    return cast(int) _unit.labels.length - 1;
  }

  private void place(int label) {
    _unit.labels[label] = cast(int) _unit.code.instructions.length;
  }

  private int createLocal() {
    _unit.code.locals ~= null;
    return cast(int) _unit.code.locals.length - 1;
  }

  private int nameIndex(string name) {
    if (auto known = name in _unit.names) {
      return *known;
    }
    _unit.code.names ~= name;
    return _unit.names[name] = cast(int) _unit.code.names.length - 1;
  }

  private int globalIndex(string name) {
    if (auto known = name in _globals) {
      return *known;
    }
    _globalNames ~= name;
    return _globals[name] = cast(int) _globalNames.length - 1;
  }

  private void emitConstant(Value value) {
    import std.format : format;

    string key;
    switch (value.kind) {
      case ValueKind.text: key = "t" ~ value.as!TextObject.text; break;
      case ValueKind.floating: key = format("f%a", value.floating); break;
      case ValueKind.integer: key = format("i%s", value.integer); break;
      case ValueKind.boolean: key = value.integer ? "true" : "false"; break;
      case ValueKind.none: key = "none"; break;
      default:
    }
    auto known = key in _unit.constants;
    if (key.length == 0 || known is null) {
      _unit.code.constants ~= value;
      const index = cast(int) _unit.code.constants.length - 1;
      if (key.length) {
        _unit.constants[key] = index;
      }
      emit(Opcode.pushConstant, index);
    } else {
      emit(Opcode.pushConstant, *known);
    }
  }

  private void emitNone() {
    emitConstant(Value.none);
  }

  // Names

  private void load(string name) {
    final switch (_unit.scope_.storageOf(name)) {
      case Storage.local: emit(Opcode.loadLocal, _unit.scope_.locals[name]); break;
      case Storage.cell: emit(Opcode.loadCell, _unit.scope_.cells[name]); break;
      case Storage.global: emit(Opcode.loadGlobal, globalIndex(name)); break;
      case Storage.namespace:
        // Not assigned yet: the name belongs to the surroundings of the class
        const found = createLabel();
        emit(Opcode.loadNamespace, nameIndex(name), found);
        if (auto cell = name in _unit.scope_.cells) {
          emit(Opcode.loadCell, *cell);
        } else {
          emit(Opcode.loadGlobal, globalIndex(name));
        }
        place(found);
    }
  }

  private void store(string name) {
    final switch (_unit.scope_.storageOf(name)) {
      case Storage.local: emit(Opcode.storeLocal, _unit.scope_.locals[name]); break;
      case Storage.cell: emit(Opcode.storeCell, _unit.scope_.cells[name]); break;
      case Storage.global: emit(Opcode.storeGlobal, globalIndex(name)); break;
      case Storage.namespace: emit(Opcode.storeNamespace, nameIndex(name)); break;
    }
  }

  private void remove(string name) {
    final switch (_unit.scope_.storageOf(name)) {
      case Storage.local: emit(Opcode.deleteLocal, _unit.scope_.locals[name]); break;
      case Storage.cell: emit(Opcode.deleteCell, _unit.scope_.cells[name]); break;
      case Storage.global: emit(Opcode.deleteGlobal, globalIndex(name)); break;
      case Storage.namespace: emit(Opcode.deleteNamespace, nameIndex(name)); break;
    }
  }

  // Statements

  private void emit(Statement[] statements) {
    foreach (statement; statements) {
      _line = statement.position.line;
      emit(statement);
    }
  }

  private void emit(Statement statement) {
    if (auto expression = cast(ExpressionStatement) statement) {
      emit(expression.expression);
      emit(Opcode.pop);
    } else if (auto assign = cast(AssignStatement) statement) {
      emit(assign.value);
      foreach (i, target; assign.targets) {
        if (i + 1 < assign.targets.length) {
          emit(Opcode.duplicate);
        }
        emitStore(target);
      }
    } else if (auto augmented = cast(AugmentedAssignStatement) statement) {
      emitAugmented(augmented);
    } else if (auto return_ = cast(ReturnStatement) statement) {
      emitReturn(return_);
    } else if (auto raise = cast(RaiseStatement) statement) {
      emitRaise(raise);
    } else if (auto delete_ = cast(DeleteStatement) statement) {
      foreach (target; delete_.targets) {
        emitDelete(target);
      }
    } else if (cast(BreakStatement) statement) {
      emit(Opcode.jump, unwindLoop().breakLabel);
    } else if (cast(ContinueStatement) statement) {
      emit(Opcode.jump, unwindLoop().continueLabel);
    } else if (auto assertion = cast(AssertStatement) statement) {
      const passed = createLabel();
      emit(assertion.condition);
      emit(Opcode.jumpIfTrue, passed);
      if (assertion.message !is null) {
        emit(assertion.message);
      }
      emit(Opcode.raiseAssertion, assertion.message !is null);
      place(passed);
    } else if (auto import_ = cast(ImportStatement) statement) {
      emitImport(import_);
    } else if (auto if_ = cast(IfStatement) statement) {
      emitIf(if_);
    } else if (auto while_ = cast(WhileStatement) statement) {
      emitWhile(while_);
    } else if (auto for_ = cast(ForStatement) statement) {
      emitFor(for_);
    } else if (auto try_ = cast(TryStatement) statement) {
      emitTry(try_);
    } else if (auto with_ = cast(WithStatement) statement) {
      emitWith(with_);
    } else if (auto function_ = cast(FunctionStatement) statement) {
      foreach (decorator; function_.decorators) {
        emit(decorator);
      }
      emitFunction(function_.function_);
      foreach (_; function_.decorators) {
        emit(Opcode.call, 1, -1);
      }
      store(function_.function_.name);
    } else if (auto class_ = cast(ClassStatement) statement) {
      emitClass(class_);
    }
    // Declarations and `pass` need no instructions
  }

  private void emitAugmented(AugmentedAssignStatement statement) {
    if (auto name = cast(NameExpression) statement.target) {
      load(name.name);
      emit(statement.value);
      emit(Opcode.binary, statement.operator, 1);
      store(name.name);
    } else if (auto attribute = cast(AttributeExpression) statement.target) {
      emit(attribute.object);
      emit(Opcode.duplicate);
      emit(Opcode.loadAttribute, nameIndex(attribute.name));
      emit(statement.value);
      emit(Opcode.binary, statement.operator, 1);
      emit(Opcode.swap);
      emit(Opcode.storeAttribute, nameIndex(attribute.name));
    } else if (auto index = cast(IndexExpression) statement.target) {
      emit(index.object);
      emit(index.index);
      emit(Opcode.duplicatePair);
      emit(Opcode.loadIndex);
      emit(statement.value);
      emit(Opcode.binary, statement.operator, 1);
      emit(Opcode.rotateThree);
      emit(Opcode.storeIndex);
    }
  }

  /// Pop a value into the target.
  private void emitStore(Expression target) {
    if (auto name = cast(NameExpression) target) {
      store(name.name);
    } else if (auto attribute = cast(AttributeExpression) target) {
      emit(attribute.object);
      emit(Opcode.storeAttribute, nameIndex(attribute.name));
    } else if (auto index = cast(IndexExpression) target) {
      emit(index.object);
      emit(index.index);
      emit(Opcode.storeIndex);
    } else if (auto sequence = cast(SequenceExpression) target) {
      ptrdiff_t star = -1;
      foreach (i, item; sequence.items) {
        if (cast(StarredExpression) item) {
          star = i;
        }
      }
      if (star < 0) {
        emit(Opcode.unpack, cast(int) sequence.items.length);
      } else {
        emit(Opcode.unpackStar, cast(int) star, cast(int)(sequence.items.length - star - 1));
      }
      foreach (item; sequence.items) {
        auto starred = cast(StarredExpression) item;
        emitStore(starred !is null ? starred.value : item);
      }
    }
  }

  private void emitDelete(Expression target) {
    if (auto name = cast(NameExpression) target) {
      remove(name.name);
    } else if (auto attribute = cast(AttributeExpression) target) {
      emit(attribute.object);
      emit(Opcode.deleteAttribute, nameIndex(attribute.name));
    } else if (auto index = cast(IndexExpression) target) {
      emit(index.object);
      emit(index.index);
      emit(Opcode.deleteIndex);
    }
  }

  private void emitImport(ImportStatement statement) {
    if (statement.from.length == 0) {
      foreach (item; statement.items) {
        emit(Opcode.importModule, nameIndex(item.name));
        store(item.target);
      }
      return;
    }
    emit(Opcode.importModule, nameIndex(statement.from));
    foreach (item; statement.items) {
      emit(Opcode.duplicate);
      emit(Opcode.loadAttribute, nameIndex(item.name), 1);
      store(item.target);
    }
    emit(Opcode.pop);
  }

  private void emitIf(IfStatement statement) {
    const end = createLabel();
    foreach (i, branch; statement.branches) {
      const next = createLabel();
      _line = branch.condition.position.line;
      emitCondition(branch.condition, next);
      emit(branch.body);
      if (i + 1 < statement.branches.length || statement.otherwise.length) {
        emit(Opcode.jump, end);
      }
      place(next);
    }
    emit(statement.otherwise);
    place(end);
  }

  /// Continue at the label if the condition is false.
  private void emitCondition(Expression condition, int whenFalse) {
    if (auto unary = cast(UnaryExpression) condition) {
      if (unary.operator == UnaryOperator.not) {
        emit(unary.operand);
        emit(Opcode.jumpIfTrue, whenFalse);
        return;
      }
    } else if (auto logical = cast(LogicalExpression) condition) {
      if (logical.isAnd) {
        foreach (operand; logical.operands) {
          emitCondition(operand, whenFalse);
        }
        return;
      }
    } else if (auto compare = cast(CompareExpression) condition) {
      if (compare.operands.length == 1) {
        emit(compare.first);
        emit(compare.operands[0]);
        _line = compare.position.line;
        emit(Opcode.jumpUnless, whenFalse, compare.operators[0]);
        return;
      }
    }
    emit(condition);
    emit(Opcode.jumpIfFalse, whenFalse);
  }

  private void emitWhile(WhileStatement statement) {
    const start = createLabel();
    const finished = createLabel();
    const end = createLabel();
    place(start);
    auto constant = cast(ConstantExpression) statement.condition;
    if (constant is null || constant.value.kind != ValueKind.boolean || !constant.value.integer) {
      emitCondition(statement.condition, finished);
    }
    _unit.blocks ~= Block(BlockKind.loop, end, start);
    emit(statement.body);
    _unit.blocks = _unit.blocks[0 .. $ - 1];
    emit(Opcode.jump, start);
    place(finished);
    emit(statement.otherwise);
    place(end);
  }

  private void emitFor(ForStatement statement) {
    const start = createLabel();
    const finished = createLabel();
    const leave = createLabel();
    const end = createLabel();
    emit(statement.iterable);
    emit(Opcode.getIterator);
    place(start);
    _line = statement.position.line;
    emit(Opcode.forNext, finished);
    emitStore(statement.target);
    _unit.blocks ~= Block(BlockKind.loop, leave, start, true);
    emit(statement.body);
    _unit.blocks = _unit.blocks[0 .. $ - 1];
    emit(Opcode.jump, start);
    place(leave);
    emit(Opcode.pop);
    emit(Opcode.jump, end);
    place(finished);
    emit(statement.otherwise);
    place(end);
  }

  // Leaving blocks

  /// Leave everything inside of the current loop.
  private Block unwindLoop() {
    foreach_reverse (block; _unit.blocks) {
      if (block.kind == BlockKind.loop) {
        return block;
      }
      unwind(block);
    }
    assert(false, "the analyzer accepts jumps only inside of loops");
  }

  private void unwind(Block block) {
    final switch (block.kind) {
      case BlockKind.loop:
        if (block.hasIterator) {
          emit(Opcode.pop);
        }
        break;
      case BlockKind.handled: emit(Opcode.endTry); break;
      case BlockKind.guarded:
        emit(Opcode.endTry);
        emitCleanupCall(block.cleanupLabel);
        break;
      case BlockKind.cleanup: emit(Opcode.pop); break;
    }
  }

  /// Run a finally block and come back.
  private void emitCleanupCall(int cleanupLabel) {
    const back = createLabel();
    emit(Opcode.pushAddress, back);
    emit(Opcode.jump, cleanupLabel);
    place(back);
  }

  private void emitReturn(ReturnStatement statement) {
    if (statement.value is null) {
      emitNone();
    } else {
      emit(statement.value);
    }
    if (_unit.blocks.length) {
      const result = createLocal();
      emit(Opcode.storeLocal, result);
      foreach_reverse (block; _unit.blocks) {
        unwind(block);
      }
      emit(Opcode.loadLocal, result);
    }
    emit(Opcode.return_);
  }

  private void emitRaise(RaiseStatement statement) {
    if (statement.exception is null) {
      if (_unit.activeExceptions.length) {
        emit(Opcode.loadLocal, _unit.activeExceptions[$ - 1]);
        emit(Opcode.reraise);
      } else {
        emit(Opcode.raise, 0);
      }
      return;
    }
    emit(statement.exception);
    if (statement.cause !is null) {
      emit(statement.cause);
    }
    emit(Opcode.raise, statement.cause is null ? 1 : 2);
  }

  /// `finally` is a subroutine: it ends with the address or exception given on the stack.
  private void emitGuarded(scope void delegate() @safe body, scope void delegate() @safe cleanup) {
    const cleanupLabel = createLabel();
    const end = createLabel();
    emit(Opcode.setupTry, cleanupLabel);
    _unit.blocks ~= Block(BlockKind.guarded, 0, 0, false, cleanupLabel);
    body();
    _unit.blocks = _unit.blocks[0 .. $ - 1];
    emit(Opcode.endTry);
    emit(Opcode.pushAddress, end);
    place(cleanupLabel);
    _unit.blocks ~= Block(BlockKind.cleanup);
    cleanup();
    _unit.blocks = _unit.blocks[0 .. $ - 1];
    emit(Opcode.endFinally);
    place(end);
  }

  private void emitTry(TryStatement statement) {
    if (statement.cleanup.length) {
      emitGuarded({ emitHandlers(statement); }, { emit(statement.cleanup); });
    } else {
      emitHandlers(statement);
    }
  }

  private void emitHandlers(TryStatement statement) {
    if (statement.handlers.length == 0) {
      emit(statement.body);
      return;
    }
    const caught = createLabel();
    const end = createLabel();
    emit(Opcode.setupTry, caught);
    _unit.blocks ~= Block(BlockKind.handled);
    emit(statement.body);
    _unit.blocks = _unit.blocks[0 .. $ - 1];
    emit(Opcode.endTry);
    emit(statement.otherwise);
    emit(Opcode.jump, end);

    place(caught);
    const exception = createLocal();
    emit(Opcode.storeLocal, exception);
    foreach (handler; statement.handlers) {
      const next = createLabel();
      _line = handler.position.line;
      if (handler.type !is null) {
        emit(Opcode.loadLocal, exception);
        emit(handler.type);
        emit(Opcode.matchException);
        emit(Opcode.jumpIfFalse, next);
      }
      if (handler.name.length) {
        emit(Opcode.loadLocal, exception);
        store(handler.name);
      }
      _unit.activeExceptions ~= exception;
      emit(handler.body);
      _unit.activeExceptions = _unit.activeExceptions[0 .. $ - 1];
      if (handler.name.length) {
        // The name is gone after the handler. It may be deleted already, so assign it first.
        emitNone();
        store(handler.name);
        remove(handler.name);
      }
      emit(Opcode.jump, end);
      place(next);
    }
    emit(Opcode.loadLocal, exception);
    emit(Opcode.reraise);
    place(end);
  }

  private void emitWith(WithStatement statement) {
    const manager = createLocal();
    const suppressed = createLabel();
    emit(statement.context);
    emit(Opcode.withEnter, manager);
    emitGuarded({
      if (statement.target !is null) {
        emitStore(statement.target);
      } else {
        emit(Opcode.pop);
      }
      emit(statement.body);
    }, {
      _line = statement.position.line;
      emit(Opcode.withExit, manager, suppressed);
    });
    place(suppressed);
  }

  // Functions and classes

  private void emitFunction(FunctionNode node) {
    const line = _line;
    foreach (parameter; ordered(node.parameters)) {
      if (parameter.defaultValue !is null) {
        emit(parameter.defaultValue);
      }
    }
    auto outer = begin(node.name, node.scope_);
    layoutParameters(node);
    _line = node.position.line;
    if (node.expression !is null) {
      emit(node.expression);
    } else {
      emit(node.body);
      emitNone();
    }
    emit(Opcode.return_);
    const index = closeInto(outer);
    _line = line;
    emit(Opcode.makeFunction, index);
  }

  /// Parameters in the order of their locals
  private static Parameter[] ordered(Parameter[] parameters) {
    import std.algorithm : sort, SwapStrategy;

    auto result = parameters.dup;
    result.sort!((x, y) => x.kind < y.kind, SwapStrategy.stable);
    return result;
  }

  private void layoutParameters(FunctionNode node) {
    auto code = _unit.code;
    auto locals = _unit.scope_.locals;
    // `*args` stands before the keyword-only parameters in the source, but behind them in the locals
    foreach (i, parameter; ordered(node.parameters)) {
      const slot = cast(int) i;
      const previous = locals[parameter.name];
      if (previous != slot) {
        const other = code.locals[slot];
        code.locals[previous] = other;
        locals[other] = previous;
        code.locals[slot] = parameter.name;
        locals[parameter.name] = slot;
      }
      if (auto cell = parameter.name in _unit.scope_.cells) {
        code.capturedParameters ~= [slot, *cell];
      }
      if (parameter.defaultValue !is null) {
        code.defaultParameters ~= slot;
      }
      final switch (parameter.kind) {
        case ParameterKind.positionalOnly:
          code.positionalOnly++;
          code.positionalCount++;
          break;
        case ParameterKind.regular: code.positionalCount++; break;
        case ParameterKind.keywordOnly: code.keywordOnlyCount++; break;
        case ParameterKind.rest: code.restSlot = slot; break;
        case ParameterKind.keywords: code.keywordSlot = slot; break;
      }
    }
  }

  private void emitClass(ClassStatement statement) {
    foreach (decorator; statement.decorators) {
      emit(decorator);
    }
    foreach (base; statement.bases) {
      emit(base);
    }
    emit(Opcode.buildTuple, cast(int) statement.bases.length);
    const line = _line;
    auto outer = begin(statement.name, statement.scope_);
    emit(statement.body);
    emitNone();
    emit(Opcode.return_);
    const index = closeInto(outer);
    _line = line;
    emit(Opcode.makeClass, index);
    foreach (_; statement.decorators) {
      emit(Opcode.call, 1, -1);
    }
    store(statement.name);
  }

  // Expressions

  /// Push the value of an expression.
  private void emit(Expression expression) {
    _line = expression.position.line;
    Value constant;
    if (auto known = cast(ConstantExpression) expression) {
      emitConstant(known.value);
    } else if (auto name = cast(NameExpression) expression) {
      load(name.name);
    } else if ((cast(BinaryExpression) expression || cast(UnaryExpression) expression) && fold(expression, constant)) {
      emitConstant(constant);
    } else if (auto binary = cast(BinaryExpression) expression) {
      emit(binary.left);
      emit(binary.right);
      _line = binary.position.line;
      emit(Opcode.binary, binary.operator);
    } else if (auto call = cast(CallExpression) expression) {
      emitCall(call);
    } else if (auto attribute = cast(AttributeExpression) expression) {
      emit(attribute.object);
      _line = attribute.position.line;
      emit(Opcode.loadAttribute, nameIndex(attribute.name));
    } else if (auto index = cast(IndexExpression) expression) {
      emit(index.object);
      emit(index.index);
      _line = index.position.line;
      emit(Opcode.loadIndex);
    } else if (auto unary = cast(UnaryExpression) expression) {
      emit(unary.operand);
      emit(Opcode.unary, unary.operator);
    } else if (auto compare = cast(CompareExpression) expression) {
      emitCompare(compare);
    } else if (auto logical = cast(LogicalExpression) expression) {
      const end = createLabel();
      foreach (i, operand; logical.operands) {
        emit(operand);
        if (i + 1 < logical.operands.length) {
          emit(logical.isAnd ? Opcode.jumpIfFalseOrPop : Opcode.jumpIfTrueOrPop, end);
        }
      }
      place(end);
    } else if (auto conditional = cast(ConditionalExpression) expression) {
      const otherwise = createLabel();
      const end = createLabel();
      emitCondition(conditional.condition, otherwise);
      emit(conditional.whenTrue);
      emit(Opcode.jump, end);
      place(otherwise);
      emit(conditional.whenFalse);
      place(end);
    } else if (auto slice = cast(SliceExpression) expression) {
      foreach (bound; [slice.start, slice.stop, slice.step]) {
        if (bound is null) {
          emitNone();
        } else {
          emit(bound);
        }
      }
      emit(Opcode.buildSlice);
    } else if (auto sequence = cast(SequenceExpression) expression) {
      emitSequence(sequence);
    } else if (auto dictionary = cast(DictionaryExpression) expression) {
      emitDictionary(dictionary);
    } else if (auto joined = cast(JoinedTextExpression) expression) {
      foreach (part; joined.parts) {
        emit(part);
      }
      emit(Opcode.buildText, cast(int) joined.parts.length);
    } else if (auto formatted = cast(FormattedExpression) expression) {
      emit(formatted.value);
      if (formatted.format !is null) {
        emit(formatted.format);
      }
      emit(Opcode.formatValue, formatted.conversion, formatted.format !is null);
    } else if (auto lambda = cast(LambdaExpression) expression) {
      emitFunction(lambda.function_);
    } else if (auto comprehension = cast(ComprehensionExpression) expression) {
      emitComprehension(comprehension);
    } else if (auto yield = cast(YieldExpression) expression) {
      emitYield(yield);
    } else if (auto named = cast(NamedExpression) expression) {
      emit(named.value);
      emit(Opcode.duplicate);
      store(named.target.name);
    } else {
      assert(false, "unknown expression");
    }
  }

  private void emitCompare(CompareExpression expression) {
    emit(expression.first);
    if (expression.operands.length == 1) {
      emit(expression.operands[0]);
      emit(Opcode.compare, expression.operators[0]);
      return;
    }
    const failed = createLabel();
    const end = createLabel();
    foreach (i, operand; expression.operands) {
      emit(operand);
      if (i + 1 < expression.operands.length) {
        emit(Opcode.duplicate);
        emit(Opcode.rotateThree);
        emit(Opcode.compare, expression.operators[i]);
        emit(Opcode.jumpIfFalseOrPop, failed);
      } else {
        emit(Opcode.compare, expression.operators[i]);
      }
    }
    emit(Opcode.jump, end);
    place(failed);
    emit(Opcode.swap);
    emit(Opcode.pop);
    place(end);
  }

  private void emitSequence(SequenceExpression expression) {
    bool hasStars;
    foreach (item; expression.items) {
      hasStars = hasStars || cast(StarredExpression) item !is null;
    }
    const isSet = expression.kind == ValueKind.set;
    if (!hasStars) {
      foreach (item; expression.items) {
        emit(item);
      }
      emit(isSet ? Opcode.buildSet : expression.kind == ValueKind.list ? Opcode.buildList : Opcode.buildTuple,
        cast(int) expression.items.length);
      return;
    }
    emit(isSet ? Opcode.buildSet : Opcode.buildList, 0);
    foreach (item; expression.items) {
      if (auto starred = cast(StarredExpression) item) {
        emit(starred.value);
        emit(isSet ? Opcode.setUpdate : Opcode.listExtend);
      } else {
        emit(item);
        emit(isSet ? Opcode.setAdd : Opcode.listAppend, 0);
      }
    }
    if (expression.kind == ValueKind.tuple) {
      emit(Opcode.listToTuple);
    }
  }

  private void emitDictionary(DictionaryExpression expression) {
    size_t direct;
    while (direct < expression.keys.length && expression.keys[direct] !is null) {
      emit(expression.keys[direct]);
      emit(expression.values[direct]);
      direct++;
    }
    emit(Opcode.buildDictionary, cast(int) direct);
    foreach (i; direct .. expression.keys.length) {
      if (expression.keys[i] is null) {
        emit(expression.values[i]);
        emit(Opcode.dictionaryUpdate, 0);
      } else {
        emit(expression.keys[i]);
        emit(expression.values[i]);
        emit(Opcode.dictionarySet, 0);
      }
    }
  }

  private void emitCall(CallExpression call) {
    bool hasStars;
    string[] keywords;
    foreach (argument; call.arguments) {
      hasStars = hasStars || argument.stars > 0;
      if (argument.name.length) {
        keywords ~= argument.name;
      }
    }
    if (hasStars) {
      emitSpreadCall(call);
      return;
    }

    auto method = cast(AttributeExpression) call.callee;
    if (method !is null) {
      emit(method.object);
      _line = method.position.line;
      emit(Opcode.loadMethod, nameIndex(method.name));
    } else {
      emit(call.callee);
    }
    foreach (argument; call.arguments) {
      emit(argument.value);
    }
    int names = -1;
    if (keywords.length) {
      _unit.code.keywords ~= keywords;
      names = cast(int) _unit.code.keywords.length - 1;
    }
    _line = call.position.line;
    emit(method !is null ? Opcode.callMethod : Opcode.call, cast(int) call.arguments.length, names);
  }

  private void emitSpreadCall(CallExpression call) {
    emit(call.callee);
    emit(Opcode.buildList, 0);
    foreach (argument; call.arguments) {
      if (argument.name.length == 0 && argument.stars < 2) {
        emit(argument.value);
        emit(argument.stars ? Opcode.listExtend : Opcode.listAppend, 0);
      }
    }
    emit(Opcode.buildDictionary, 0);
    foreach (argument; call.arguments) {
      if (argument.stars == 2) {
        emit(argument.value);
        emit(Opcode.dictionaryUpdate, 1);
      } else if (argument.name.length) {
        // One entry at a time, so that duplicates of `**` arguments are found
        emitConstant(Value(new TextObject(argument.name)));
        emit(argument.value);
        emit(Opcode.buildDictionary, 1);
        emit(Opcode.dictionaryUpdate, 1);
      }
    }
    _line = call.position.line;
    emit(Opcode.callSpread);
  }

  private void emitYield(YieldExpression expression) {
    if (!expression.isFrom) {
      if (expression.value is null) {
        emitNone();
      } else {
        emit(expression.value);
      }
      emit(Opcode.yield_);
      return;
    }
    const start = createLabel();
    const finished = createLabel();
    emit(expression.value);
    emit(Opcode.getIterator);
    emit(Opcode.duplicate);
    place(start);
    emit(Opcode.forNext, finished);
    emit(Opcode.yield_);
    emit(Opcode.pop);
    emit(Opcode.jump, start);
    place(finished);
    emit(Opcode.iteratorResult);
  }

  private void emitComprehension(ComprehensionExpression expression) {
    const line = _line;
    auto outer = begin(expression.scope_.name, expression.scope_);
    _unit.code.positionalCount = 1;
    const isGenerator = expression.kind == ValueKind.iterator;
    if (!isGenerator) {
      emit(expression.kind == ValueKind.list ? Opcode.buildList
          : expression.kind == ValueKind.set ? Opcode.buildSet : Opcode.buildDictionary, 0);
    }
    emitClauses(expression, 0);
    if (isGenerator) {
      emitNone();
    }
    emit(Opcode.return_);
    const index = closeInto(outer);
    _line = line;
    emit(Opcode.makeFunction, index);
    emit(expression.clauses[0].iterable);
    emit(Opcode.getIterator);
    _line = line;
    emit(Opcode.call, 1, -1);
  }

  private void emitClauses(ComprehensionExpression expression, size_t level) {
    if (level == expression.clauses.length) {
      const depth = cast(int) level;
      if (expression.key !is null) {
        emit(expression.key);
      }
      emit(expression.value);
      if (expression.kind == ValueKind.iterator) {
        emit(Opcode.yield_);
        emit(Opcode.pop);
      } else {
        emit(expression.kind == ValueKind.list ? Opcode.listAppend
            : expression.kind == ValueKind.set ? Opcode.setAdd : Opcode.dictionarySet, depth);
      }
      return;
    }
    auto clause = expression.clauses[level];
    const start = createLabel();
    const finished = createLabel();
    if (level == 0) {
      emit(Opcode.loadLocal, _unit.scope_.locals[".0"]);
    } else {
      emit(clause.iterable);
    }
    emit(Opcode.getIterator);
    place(start);
    emit(Opcode.forNext, finished);
    emitStore(clause.target);
    foreach (condition; clause.conditions) {
      emitCondition(condition, start);
    }
    emitClauses(expression, level + 1);
    emit(Opcode.jump, start);
    place(finished);
  }
}
