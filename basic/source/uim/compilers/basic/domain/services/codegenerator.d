module uim.compilers.basic.domain.services.codegenerator;

import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.services.arithmetic;
import uim.compilers.basic.domain.services.builtins;
import uim.compilers.basic.domain.types;

@safe:

/// Translates an analyzed program without errors into bytecode.
struct CodeGenerator {
  private struct LoopContext {
    string kind;
    int exitLabel;
  }

  private ProgramTree _tree;
  private Bytecode _output;
  private int[double] _numberIndexes;
  private int[string] _textIndexes;
  private int[string] _dataLabels;

  // Jump operands hold label ids until `resolveLabels` replaces them.
  private int[] _labelAddresses;
  private size_t[] _labelUses;

  // State of the current procedure
  private size_t _procedure;
  private int[string] _userLabels;
  private LoopContext[] _loops;
  private uint _line;

  this(ProgramTree tree, Procedure[] procedures) {
    _tree = tree;
    _output.procedures = procedures;
  }

  /// Generate the bytecode of the whole program.
  Bytecode generate() {
    collectData(_tree.statements);
    emitBody(_tree.statements);
    emit(Opcode.end);
    foreach (i, procedure; _tree.procedures) {
      _procedure = i + 1;
      _output.procedures[_procedure].entry = cast(int) _output.code.length;
      emitBody(procedure.statements);
      emit(Opcode.leave);
    }
    resolveLabels();
    return _output;
  }

  // Infrastructure

  private void emit(Opcode opcode, int a = 0, int b = 0) {
    _output.code ~= Instruction(opcode, a, b);
    _output.lines ~= _line;
  }

  private int newLabel() {
    _labelAddresses ~= -1;
    return cast(int) _labelAddresses.length - 1;
  }

  private void place(int label) {
    _labelAddresses[label] = cast(int) _output.code.length;
  }

  private void emitJump(Opcode opcode, int label, int b = 0) {
    _labelUses ~= _output.code.length;
    emit(opcode, label, b);
  }

  private void resolveLabels() {
    // Jumps to jumps go straight to the final destination.
    int addressOf(int label) {
      auto address = _labelAddresses[label];
      foreach (_; 0 .. 8) {
        if (_output.code[address].opcode != Opcode.jump) {
          break;
        }
        address = _labelAddresses[_output.code[address].a];
      }
      return address;
    }

    int[] addresses;
    foreach (use; _labelUses) {
      addresses ~= addressOf(_output.code[use].a);
    }
    foreach (table; _output.jumpTables) {
      foreach (ref entry; table) {
        entry = addressOf(entry);
      }
    }
    foreach (i, use; _labelUses) {
      _output.code[use].a = addresses[i];
    }
  }

  private int userLabel(string name) {
    if (auto label = name in _userLabels) {
      return *label;
    }
    return _userLabels[name] = newLabel();
  }

  private int textIndex(string text) {
    if (auto index = text in _textIndexes) {
      return *index;
    }
    _output.texts ~= text;
    return _textIndexes[text] = cast(int) _output.texts.length - 1;
  }

  private int numberIndex(double number) {
    if (auto index = number in _numberIndexes) {
      return *index;
    }
    _output.numbers ~= number;
    return _numberIndexes[number] = cast(int) _output.numbers.length - 1;
  }

  /// Hidden variable of the current procedure
  private Reference newTemporary(DataType type) {
    auto temporary = new Reference(Position(_line, 1), null);
    temporary.kind = ReferenceKind.scalar;
    temporary.type = type;
    temporary.isLocal = _procedure > 0;
    temporary.index = _output.procedures[_procedure].localCount++;
    return temporary;
  }

  private void collectData(Statement[] statements) {
    foreach (statement; statements) {
      if (auto label = cast(Label) statement) {
        _dataLabels[label.name] = cast(int) _output.data.length;
      } else if (auto data = cast(Data) statement) {
        _output.data ~= data.items;
      }
      foreach (block; statement.blocks) {
        collectData(block);
      }
    }
  }

  // Statements

  private void emitBody(Statement[] statements) {
    _userLabels = null;
    _loops = null;
    emitAll(statements);
  }

  private void emitAll(Statement[] statements) {
    foreach (statement; statements) {
      _line = statement.position.line;
      emitStatement(statement);
    }
  }

  private void emitStatement(Statement statement) {
    if (auto s = cast(Assignment) statement) {
      emitStore(s.target, { emitAs(s.target.type, s.value); });
    } else if (auto s = cast(Print) statement) {
      emitPrint(s);
    } else if (auto s = cast(If) statement) {
      emitIf(s);
    } else if (auto s = cast(For) statement) {
      emitFor(s);
    } else if (auto s = cast(Loop) statement) {
      emitLoop(s);
    } else if (auto s = cast(Select) statement) {
      emitSelect(s);
    } else if (auto s = cast(Label) statement) {
      place(userLabel(s.name));
    } else if (auto s = cast(Jump) statement) {
      if (s.selector is null) {
        emitJump(s.isGosub ? Opcode.gosub : Opcode.jump, userLabel(s.targets[0]));
      } else {
        emitExpression(s.selector);
        int[] table;
        foreach (name; s.targets) {
          table ~= userLabel(name);
        }
        _output.jumpTables ~= table;
        emit(Opcode.onJump, cast(int) _output.jumpTables.length - 1, s.isGosub);
      }
    } else if (cast(GosubReturn) statement) {
      emit(Opcode.gosubReturn);
    } else if (auto s = cast(Exit) statement) {
      emitExit(s);
    } else if (auto s = cast(ProcedureCall) statement) {
      emitCall(s.procedure);
    } else if (auto s = cast(Dim) statement) {
      emitDim(s);
    } else if (auto s = cast(Input) statement) {
      emitInput(s);
    } else if (auto s = cast(Read) statement) {
      foreach (target; s.targets) {
        emitStore(target, {
          emit(target.type == DataType.text ? Opcode.readText : Opcode.readNumber);
          if (target.type == DataType.integer) {
            emit(Opcode.toInteger);
          }
        });
      }
    } else if (auto s = cast(Restore) statement) {
      emit(Opcode.restore, s.target is null ? 0 : _dataLabels[s.target]);
    } else if (auto s = cast(Swap) statement) {
      emitSwap(s);
    } else if (auto s = cast(Randomize) statement) {
      if (s.seed is null) {
        emit(Opcode.builtin, Builtin.timer);
      } else {
        emitExpression(s.seed);
      }
      emit(Opcode.randomize);
    } else if (cast(Stop) statement) {
      emit(Opcode.stop);
    } else if (cast(End) statement) {
      emit(Opcode.end);
    }
    // Data, SharedNames and ConstantDefinition have no runtime effect
  }

  private void emitPrint(Print statement) {
    bool newline = true;
    foreach (item; statement.items) {
      newline = false;
      final switch (item.kind) {
        case PrintItemKind.expression:
          emitExpression(item.expression);
          emit(item.expression.type == DataType.text ? Opcode.printText : Opcode.printNumber);
          newline = true;
          break;
        case PrintItemKind.zone:
          emit(Opcode.printZone);
          break;
        case PrintItemKind.separator:
          break;
        case PrintItemKind.tab:
          emitAs(DataType.integer, item.expression);
          emit(Opcode.printTab);
          break;
        case PrintItemKind.spaces:
          emitAs(DataType.integer, item.expression);
          emit(Opcode.printSpaces);
          break;
      }
    }
    if (newline) {
      emit(Opcode.printNewline);
    }
  }

  private void emitIf(If statement) {
    const end = newLabel();
    foreach (branch; statement.branches) {
      const next = newLabel();
      emitJumpUnless(branch.condition, next);
      emitAll(branch.statements);
      emitJump(Opcode.jump, end);
      place(next);
    }
    emitAll(statement.otherwise);
    place(end);
  }

  private void emitFor(For statement) {
    auto variable = statement.variable;

    // Literals are used directly, everything else is evaluated once.
    Expression once(Expression value) {
      if (cast(NumberLiteral) value && (variable.type != DataType.integer || value.type == DataType.integer)) {
        return value;
      }
      auto temporary = newTemporary(variable.type);
      emitStore(temporary, { emitAs(variable.type, value); });
      return temporary;
    }

    auto first = newTemporary(variable.type);
    emitStore(first, { emitAs(variable.type, statement.from); });
    auto limit = once(statement.to);
    auto step = statement.step is null ? null : once(statement.step);
    emitStore(variable, { emitLoad(first); });

    const top = newLabel(), exit = newLabel();
    place(top);
    emitLoad(variable);
    emitExpression(limit);
    auto fixedStep = cast(NumberLiteral) step;
    if (step is null || fixedStep !is null) {
      const isDown = fixedStep !is null && fixedStep.value < 0;
      emitJump(Opcode.jumpUnless, exit, isDown ? Comparison.greaterEqual : Comparison.lessEqual);
    } else {
      emitExpression(step);
      emitJump(Opcode.forTest, exit);
    }

    emitLoopBody("FOR", exit, statement.statements);

    _line = statement.position.line;
    emitStore(variable, {
      emitLoad(variable);
      if (step is null) {
        emit(Opcode.pushNumber, numberIndex(1));
      } else {
        emitExpression(step);
      }
      emit(Opcode.add);
      if (variable.type == DataType.integer) {
        emit(Opcode.toInteger);
      }
    });
    emitJump(Opcode.jump, top);
    place(exit);
  }

  private void emitLoopBody(string kind, int exit, Statement[] statements) {
    _loops ~= LoopContext(kind, exit);
    emitAll(statements);
    _loops = _loops[0 .. $ - 1];
  }

  private void emitLoop(Loop statement) {
    const top = newLabel(), exit = newLabel();
    place(top);
    if (statement.before == LoopTest.whileTrue) {
      emitJumpUnless(statement.condition, exit);
    } else if (statement.before == LoopTest.untilTrue) {
      emitJumpIf(statement.condition, exit);
    }
    emitLoopBody(statement.isWhile ? "WHILE" : "DO", exit, statement.statements);
    if (statement.after == LoopTest.none) {
      emitJump(Opcode.jump, top);
    } else {
      _line = statement.condition.position.line;
      if (statement.after == LoopTest.whileTrue) {
        emitJumpIf(statement.condition, top);
      } else {
        emitJumpUnless(statement.condition, top);
      }
    }
    place(exit);
  }

  private void emitSelect(Select statement) {
    auto subject = newTemporary(statement.subject.type);
    emitStore(subject, { emitExpression(statement.subject); });

    /// Jump if `subject comparison value` holds
    void jumpWhen(Comparison comparison, Expression value, int label) {
      emitLoad(subject);
      emitExpression(value);
      emitJumpUnlessCompared(negate(comparison), subject.type, label);
    }

    const end = newLabel();
    foreach (branch; statement.branches) {
      const next = newLabel();
      if (branch.tests.length) {
        const matched = newLabel();
        foreach (test; branch.tests) {
          _line = test.first.position.line;
          if (test.isRange) {
            const failed = newLabel();
            jumpWhen(Comparison.less, test.first, failed);
            jumpWhen(Comparison.lessEqual, test.last, matched);
            place(failed);
          } else {
            Comparison comparison;
            toComparison(test.operator, comparison);
            jumpWhen(comparison, test.first, matched);
          }
        }
        emitJump(Opcode.jump, next);
        place(matched);
      }
      emitAll(branch.statements);
      emitJump(Opcode.jump, end);
      place(next);
    }
    place(end);
  }

  private void emitExit(Exit statement) {
    if (statement.what == "SUB" || statement.what == "FUNCTION") {
      emit(Opcode.leave);
      return;
    }
    foreach_reverse (loop; _loops) {
      if (loop.kind == statement.what) {
        emitJump(Opcode.jump, loop.exitLabel);
        return;
      }
    }
  }

  private void emitDim(Dim statement) {
    foreach (declaration; statement.declarations) {
      if (!declaration.isArray || declaration.bounds.length == 0) {
        continue;
      }
      foreach (bounds; declaration.bounds) {
        if (bounds.lower is null) {
          emit(Opcode.pushNumber, numberIndex(0));
        } else {
          emitAs(DataType.integer, bounds.lower);
        }
        emitAs(DataType.integer, bounds.upper);
      }
      emit(statement.isRedim ? Opcode.redimArray : Opcode.dimArray,
        declaration.isLocal ? ~declaration.slot : declaration.slot, cast(int) declaration.bounds.length);
    }
  }

  private void emitInput(Input statement) {
    const prompt = textIndex(statement.prompt);
    if (statement.isLineInput) {
      emitStore(statement.targets[0], { emit(Opcode.lineInput, prompt); });
      return;
    }

    // All fields arrive on the stack at once, so they pass through
    // temporaries before indexes of array targets are evaluated.
    string fields;
    Reference[] temporaries;
    foreach (target; statement.targets) {
      final switch (target.type) {
        case DataType.number: fields ~= 'N'; break;
        case DataType.integer: fields ~= 'I'; break;
        case DataType.text: fields ~= 'S'; break;
      }
      temporaries ~= newTemporary(target.type);
    }
    emit(Opcode.input, prompt, textIndex(fields));
    foreach_reverse (temporary; temporaries) {
      emitStore(temporary, {});
    }
    foreach (i, target; statement.targets) {
      auto temporary = temporaries[i];
      emitStore(target, { emitLoad(temporary); });
    }
  }

  private void emitSwap(Swap statement) {
    // Indexes such as INT(RND * 10) must not be evaluated twice.
    void stabilize(Reference reference) {
      foreach (ref argument; reference.arguments) {
        if (cast(NumberLiteral) argument is null) {
          auto temporary = newTemporary(DataType.integer);
          auto original = argument;
          emitStore(temporary, { emitAs(DataType.integer, original); });
          argument = temporary;
        }
      }
    }

    stabilize(statement.left);
    stabilize(statement.right);
    auto previous = newTemporary(statement.left.type);
    emitStore(previous, { emitLoad(statement.left); });
    emitStore(statement.left, { emitLoad(statement.right); });
    emitStore(statement.right, { emitLoad(previous); });
  }

  // Variables

  /// Store the value pushed by `pushValue`.
  private void emitStore(Reference target, scope void delegate() @safe pushValue) {
    if (target.kind == ReferenceKind.element) {
      foreach (argument; target.arguments) {
        emitAs(DataType.integer, argument);
      }
      pushValue();
      emit(Opcode.storeElement, arrayOperand(target), cast(int) target.arguments.length);
    } else {
      pushValue();
      emit(target.isLocal ? Opcode.storeLocal : Opcode.storeGlobal, target.index);
    }
  }

  private void emitLoad(Reference source) {
    if (source.kind == ReferenceKind.element) {
      foreach (argument; source.arguments) {
        emitAs(DataType.integer, argument);
      }
      emit(Opcode.loadElement, arrayOperand(source), cast(int) source.arguments.length);
    } else {
      emit(source.isLocal ? Opcode.loadLocal : Opcode.loadGlobal, source.index);
    }
  }

  private static int arrayOperand(Reference array) {
    return array.isLocal ? ~array.index : array.index;
  }

  // Expressions

  private void emitAs(DataType type, Expression value) {
    emitExpression(value);
    if (type == DataType.integer && value.type != DataType.integer) {
      emit(Opcode.toInteger);
    }
  }

  private void emitExpression(Expression expression) {
    if (auto literal = cast(NumberLiteral) expression) {
      emit(Opcode.pushNumber, numberIndex(literal.value));
    } else if (auto literal = cast(TextLiteral) expression) {
      emit(Opcode.pushText, textIndex(literal.value));
    } else if (auto unary = cast(Unary) expression) {
      emitExpression(unary.operand);
      emit(unary.operator == "-" ? Opcode.negate : Opcode.bitNot);
    } else if (auto binary = cast(Binary) expression) {
      emitBinary(binary);
    } else if (auto reference = cast(Reference) expression) {
      switch (reference.kind) {
        case ReferenceKind.builtin:
          emitBuiltin(reference);
          break;
        case ReferenceKind.procedure:
          emitCall(reference);
          break;
        default:
          emitLoad(reference);
      }
    }
  }

  private void emitBinary(Binary binary) {
    emitExpression(binary.left);
    emitExpression(binary.right);
    const isText = binary.left.type == DataType.text;
    Comparison comparison;
    if (toComparison(binary.operator, comparison)) {
      emit(isText ? Opcode.compareTexts : Opcode.compareNumbers, comparison);
      return;
    }
    switch (binary.operator) {
      case "+": emit(isText ? Opcode.concat : Opcode.add); break;
      case "-": emit(Opcode.subtract); break;
      case "*": emit(Opcode.multiply); break;
      case "/": emit(Opcode.divide); break;
      case "\\": emit(Opcode.integerDivide); break;
      case "MOD": emit(Opcode.modulo); break;
      case "^": emit(Opcode.power); break;
      case "AND": emit(Opcode.bitAnd); break;
      case "OR": emit(Opcode.bitOr); break;
      case "XOR": emit(Opcode.bitXor); break;
      default: assert(false, "Unknown operator " ~ binary.operator);
    }
  }

  private void emitBuiltin(Reference reference) {
    foreach (i, argument; reference.arguments) {
      emitExpression(argument);
      if (reference.index == Builtin.string_ && i == 1 && argument.type == DataType.text) {
        emit(Opcode.builtin, Builtin.asc, 1); // STRING$ accepts a character or its code
      }
    }
    emit(Opcode.builtin, reference.index, cast(int) reference.arguments.length);
  }

  private void emitCall(Reference reference) {
    auto procedure = _tree.procedures[reference.index];
    // Arrays go last, nested calls in scalar arguments pass their own arrays.
    foreach (i, argument; reference.arguments) {
      if (!procedure.parameters[i].isArray) {
        emitAs(procedure.parameters[i].type, argument);
      }
    }
    foreach (i, argument; reference.arguments) {
      if (procedure.parameters[i].isArray) {
        emit(Opcode.pushArray, arrayOperand(cast(Reference) argument));
      }
    }
    emit(Opcode.call, reference.index + 1);
  }

  // Conditions

  private static Comparison negate(Comparison comparison) {
    final switch (comparison) {
      case Comparison.equal: return Comparison.notEqual;
      case Comparison.notEqual: return Comparison.equal;
      case Comparison.less: return Comparison.greaterEqual;
      case Comparison.lessEqual: return Comparison.greater;
      case Comparison.greater: return Comparison.lessEqual;
      case Comparison.greaterEqual: return Comparison.less;
    }
  }

  /// Compare the two values on the stack, jump unless the comparison holds.
  private void emitJumpUnlessCompared(Comparison comparison, DataType type, int label) {
    if (type == DataType.text) {
      emit(Opcode.compareTexts, comparison);
      emitJump(Opcode.jumpIfFalse, label);
    } else {
      emitJump(Opcode.jumpUnless, label, comparison);
    }
  }

  private void emitCondition(Expression condition, int label, bool jumpWhen) {
    if (auto literal = cast(NumberLiteral) condition) {
      if ((literal.value != 0) == jumpWhen) {
        emitJump(Opcode.jump, label);
      }
      return;
    }
    auto binary = cast(Binary) condition;
    Comparison comparison;
    if (binary !is null && toComparison(binary.operator, comparison)) {
      emitExpression(binary.left);
      emitExpression(binary.right);
      emitJumpUnlessCompared(jumpWhen ? negate(comparison) : comparison, binary.left.type, label);
      return;
    }
    emitExpression(condition);
    if (jumpWhen) {
      emit(Opcode.pushNumber, numberIndex(0));
      emitJump(Opcode.jumpUnless, label, Comparison.equal);
    } else {
      emitJump(Opcode.jumpIfFalse, label);
    }
  }

  private void emitJumpUnless(Expression condition, int label) {
    emitCondition(condition, label, false);
  }

  private void emitJumpIf(Expression condition, int label) {
    emitCondition(condition, label, true);
  }
}
