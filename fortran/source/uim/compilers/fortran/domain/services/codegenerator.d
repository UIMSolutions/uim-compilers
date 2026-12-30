module uim.compilers.fortran.domain.services.codegenerator;

import std.algorithm : among;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.services.analyzer;
import uim.compilers.fortran.domain.services.arithmetic;
import uim.compilers.fortran.domain.services.intrinsics;
import uim.compilers.fortran.domain.types;

@safe:

/// Translates an analyzed program into bytecode.
struct CodeGenerator {
  private ProgramTree _tree;
  private Bytecode _result;
  private Unit _unit;
  private uint _line;
  private int[] _labels;       /// Address of every jump label
  private size_t[] _jumps;     /// Instructions whose `c` is still a label
  private int[string] _names;  /// Labels of the source program
  private int _returnLabel;
  private int _elementIndex = -1; /// Local with the position while whole arrays are processed
  private int[string] _texts;
  private int[long] _integers;
  private int[long] _reals;

  this(ProgramTree tree, Analysis analysis) {
    _tree = tree;
    _result.globalCount = analysis.globalCount;
    _result.globalArrays = analysis.globalArrays;
  }

  Bytecode generate() {
    foreach (unit; _tree.units) {
      generateUnit(unit);
    }
    foreach (index; _jumps) {
      _result.code[index].c = _labels[_result.code[index].c];
    }
    return _result;
  }

  // Building blocks

  private void emit(Opcode opcode, int a = 0, int b = 0, int c = 0) {
    _result.code ~= Instruction(opcode, a, b, c);
    _result.lines ~= _line;
  }

  /// Emit an instruction whose `c` is a label.
  private void emitJump(Opcode opcode, int label, int a = 0, int b = 0) {
    _jumps ~= _result.code.length;
    emit(opcode, a, b, label);
  }

  private int newLabel() {
    _labels ~= -1;
    return cast(int) _labels.length - 1;
  }

  private void place(int label) {
    _labels[label] = cast(int) _result.code.length;
  }

  private int newLocal() {
    return _unit.localCount++;
  }

  /// Returns the encoded slot.
  private int newArray(DataType type) {
    _unit.arrays ~= ArrayLayout(type, -1);
    return ~(cast(int) _unit.arrays.length - 1);
  }

  private void constant(DataType type, Value value) {
    int add() {
      _result.constants ~= Constant(type, value);
      return cast(int) _result.constants.length - 1;
    }

    const index = type == DataType.text ? _texts.require(value.text, add())
      : type == DataType.real_ ? _reals.require(value.integer, add()) : _integers.require(value.integer, add());
    emit(Opcode.pushConstant, index);
  }

  private void integer(long value) {
    constant(DataType.integer, Value.of(value));
  }

  // Program units

  private void generateUnit(Unit unit) {
    _unit = unit;
    _names = null;
    _line = unit.position.line;
    _returnLabel = newLabel();
    const isMain = unit is _tree.units[0];
    Procedure procedure;
    procedure.name = unit.name;
    procedure.entry = cast(int) _result.code.length;

    if (isMain) {
      foreach (other; _tree.modules ~ _tree.units) {
        foreach (symbol; other.ordered) {
          if (symbol.isGlobal) {
            initialize(symbol);
          }
        }
      }
    }
    foreach (symbol; unit.ordered) {
      if (!symbol.isGlobal && symbol.constant is null) {
        initialize(symbol);
      }
    }
    block(unit.statements);
    place(_returnLabel);
    emit(isMain ? Opcode.end : Opcode.leave);

    procedure.parameterCount = unit.parameterCount;
    procedure.arrayParameterCount = unit.arrayParameterCount;
    procedure.localCount = unit.localCount;
    procedure.arrays = unit.arrays;
    procedure.resultSlot = unit.result is null ? -1 : unit.result.slot;
    _result.procedures ~= procedure;
  }

  /// Give a variable its size and its first value. Numbers start as 0 without any code.
  private void initialize(Symbol symbol) {
    _line = symbol.position.line;
    if (symbol.rank > 0) {
      if (symbol.isDummy) {
        view(symbol);
      } else if (!symbol.isAllocatable) {
        bounds(symbol.bounds);
        emit(Opcode.declareArray, symbol.encodedSlot, symbol.rank);
        if (symbol.initial !is null) {
          storeArray(symbol, symbol.initial);
        }
      }
      return;
    }
    if (symbol.isDummy) {
      if (symbol.type == DataType.text && symbol.textLength >= 0) {
        load(symbol);
        store(symbol);
      }
    } else if (symbol.initial !is null) {
      value(symbol.initial);
      store(symbol);
    } else if (symbol.type == DataType.text && symbol.textLength > 0) {
      constant(DataType.text, Value.of(""));
      store(symbol);
    }
  }

  private void bounds(Bounds[] bounds) {
    foreach (item; bounds) {
      if (item.lower !is null) {
        value(item.lower);
      } else {
        integer(1);
      }
      if (item.upper !is null) {
        value(item.upper);
      } else {
        integer(0);
      }
    }
  }

  /// Apply the declared bounds of a dummy array.
  private void view(Symbol symbol) {
    if (symbol.isAllocatable) {
      if (symbol.intent == Intent.out_) {
        emit(Opcode.deallocateArray, symbol.encodedSlot, true);
      }
      return;
    }
    if (!symbol.bounds[0].isOpen) {
      bounds(symbol.bounds);
      emit(Opcode.viewArray, symbol.encodedSlot, symbol.rank, symbol.bounds[$ - 1].isAssumedSize);
      return;
    }
    foreach (item; symbol.bounds) {
      if (item.lower !is null) {
        value(item.lower);
      } else {
        integer(1);
      }
    }
    emit(Opcode.viewAssumed, symbol.encodedSlot, symbol.rank);
  }

  // Statements

  private void block(Statement[] statements) {
    foreach (item; statements) {
      _line = item.position.line;
      statement(item);
    }
  }

  private void statement(Statement statement) {
    if (auto item = cast(Assignment) statement) {
      assignment(item);
    } else if (auto item = cast(Print) statement) {
      print(item);
    } else if (auto item = cast(Read) statement) {
      read(item);
    } else if (auto item = cast(If) statement) {
      ifBlock(item);
    } else if (auto item = cast(Do) statement) {
      doLoop(item);
    } else if (auto item = cast(Select) statement) {
      select(item);
    } else if (auto item = cast(Call) statement) {
      callStatement(item.procedure);
    } else if (auto item = cast(Label) statement) {
      place(namedLabel(item.name));
    } else if (auto item = cast(Goto) statement) {
      emitJump(Opcode.jump, namedLabel(item.target));
    } else if (auto item = cast(LoopJump) statement) {
      emitJump(Opcode.jump, item.isCycle ? item.loop.cycleLabel : item.loop.exitLabel);
    } else if (auto item = cast(Allocate) statement) {
      foreach (i, symbol; item.symbols) {
        if (item.isDeallocate) {
          emit(Opcode.deallocateArray, symbol.encodedSlot);
        } else {
          bounds(item.bounds[i]);
          emit(Opcode.allocateArray, symbol.encodedSlot, symbol.rank);
        }
      }
    } else if (cast(Return) statement) {
      emitJump(Opcode.jump, _returnLabel);
    } else if (auto item = cast(Stop) statement) {
      stop(item);
    }
  }

  private int namedLabel(string name) {
    return _names.require(name, newLabel());
  }

  private void assignment(Assignment statement) {
    auto target = cast(Reference) statement.target;
    if (target.kind == ReferenceKind.wholeArray) {
      storeArray(target.symbol, statement.value);
      return;
    }
    if (target.kind == ReferenceKind.section) {
      if (statement.value.rank == 0) {
        value(statement.value);
        subscripts(target);
        emit(Opcode.fillSection, target.symbol.encodedSlot, target.symbol.rank);
      } else {
        const shape = build(statement.value);
        subscripts(target);
        emit(Opcode.storeSection, target.symbol.encodedSlot, target.symbol.rank, shape);
      }
      return;
    }
    value(statement.value);
    store(target);
  }

  private void storeArray(Symbol symbol, Expression source) {
    if (source.rank == 0) {
      value(source);
      emit(Opcode.fillArray, symbol.encodedSlot);
    } else {
      const shape = build(source);
      emit(Opcode.buildStore, symbol.encodedSlot, symbol.isAllocatable, shape);
    }
  }

  private void ifBlock(If statement) {
    const end = newLabel();
    foreach (i, item; statement.branches) {
      const next = newLabel();
      _line = item.condition.position.line;
      branch(item.condition, false, next);
      block(item.statements);
      if (i + 1 < statement.branches.length || statement.otherwise.length) {
        emitJump(Opcode.jump, end);
      }
      place(next);
    }
    block(statement.otherwise);
    place(end);
  }

  private void doLoop(Do statement) {
    statement.cycleLabel = newLabel();
    statement.exitLabel = newLabel();
    if (statement.variable !is null) {
      countedLoop(statement.variable.symbol.encodedSlot, statement.from, statement.to, statement.step, {
        block(statement.statements);
        place(statement.cycleLabel);
      });
    } else {
      place(statement.cycleLabel);
      if (statement.condition !is null) {
        branch(statement.condition, false, statement.exitLabel);
      }
      block(statement.statements);
      emitJump(Opcode.jump, statement.cycleLabel);
    }
    place(statement.exitLabel);
  }

  private void countedLoop(int variable, Expression from, Expression to, Expression step,
    scope void delegate() @safe body_) {
    value(from);
    value(to);
    if (step !is null) {
      value(step);
    } else {
      integer(1);
    }
    repeatLoop(variable, body_);
  }

  /// Loop over the start, end and step on the stack.
  private void repeatLoop(int variable, scope void delegate() @safe body_) {
    const counter = newLocal();
    newLocal(); // holds the step
    const start = newLabel();
    const exit = newLabel();
    emitJump(Opcode.doInit, exit, counter, variable);
    place(start);
    body_();
    emitJump(Opcode.doNext, start, counter, variable);
    place(exit);
  }

  private void select(Select statement) {
    const subject = newLocal();
    const type = statement.subject.type;
    value(statement.subject);
    emit(Opcode.storeLocal, subject);

    auto labels = new int[statement.branches.length];
    const end = newLabel();
    int otherwise = end;

    void test(Expression bound, Comparison comparison, int label) {
      emit(Opcode.loadLocal, subject);
      value(bound);
      emitJump(Opcode.jumpCompare, label, comparison, type);
    }

    foreach (i, item; statement.branches) {
      labels[i] = newLabel();
      if (item.isDefault) {
        otherwise = labels[i];
      }
      foreach (condition; item.tests) {
        if (!condition.isRange) {
          test(condition.first, Comparison.equal, labels[i]);
          continue;
        }
        const next = newLabel();
        if (condition.first !is null) {
          test(condition.first, Comparison.less, next);
        }
        if (condition.last !is null) {
          test(condition.last, Comparison.greater, next);
        }
        emitJump(Opcode.jump, labels[i]);
        place(next);
      }
    }
    emitJump(Opcode.jump, otherwise);
    foreach (i, item; statement.branches) {
      place(labels[i]);
      block(item.statements);
      emitJump(Opcode.jump, end);
    }
    place(end);
  }

  private void stop(Stop statement) {
    if (statement.code is null) {
      constant(DataType.text, Value.of(""));
    } else if (statement.code.type == DataType.text) {
      value(statement.code);
    } else {
      emit(Opcode.writeStart);
      value(statement.code);
      emit(Opcode.writeItem, DataType.integer);
      emit(Opcode.writeEnd, WriteTarget.text);
    }
    emit(Opcode.stop, statement.isError);
  }

  private void callStatement(Reference call) {
    if (call.kind == ReferenceKind.procedure) {
      callProcedure(call);
      return;
    }
    switch (call.name) {
      case "random_seed":
        emit(Opcode.randomSeed);
        break;
      case "random_number":
        auto target = cast(Reference) call.arguments[0];
        if (target.kind == ReferenceKind.wholeArray) {
          emit(Opcode.randomArray, target.symbol.encodedSlot);
        } else if (target.kind == ReferenceKind.section) {
          const slot = loadSection(target);
          emit(Opcode.randomArray, slot);
          storeSection(target, slot);
        } else {
          emit(Opcode.random);
          store(target);
        }
        break;
      case "cpu_time":
        emit(Opcode.clock);
        store(cast(Reference) call.arguments[0]);
        break;
      case "system_clock":
        emit(Opcode.clock);
        constant(DataType.real_, Value.of(1000.0));
        emit(Opcode.multiplyReal);
        emit(Opcode.toInteger);
        store(cast(Reference) call.arguments[0]);
        if (call.arguments.length > 1) {
          integer(1000);
          store(cast(Reference) call.arguments[1]);
        }
        break;
      default:
        assert(false, call.name);
    }
  }

  // Input and output

  private void print(Print statement) {
    if (statement.format !is null) {
      value(statement.format);
    }
    emit(Opcode.writeStart, statement.format !is null);
    foreach (item; statement.items) {
      writeItem(item);
    }
    if (statement.target !is null) {
      emit(Opcode.writeEnd, WriteTarget.text);
      store(cast(Reference) statement.target);
    } else {
      emit(Opcode.writeEnd, statement.isUnfinished ? WriteTarget.unfinished : WriteTarget.line);
    }
  }

  private void writeItem(Expression item) {
    if (auto loop = cast(ImpliedDo) item) {
      countedLoop(loop.variable.symbol.encodedSlot, loop.from, loop.to, loop.step, {
        foreach (inner; loop.items) {
          writeItem(inner);
        }
      });
      return;
    }
    if (item.rank == 0) {
      value(item);
      emit(Opcode.writeItem, item.type);
      return;
    }
    item = hoist(item);
    int slot;
    if (isStoredArray(item, slot)) {
      emit(Opcode.writeArray, slot);
    } else {
      elementwise(item, { emit(Opcode.writeItem, item.type); });
    }
  }

  private void read(Read statement) {
    if (statement.source !is null) {
      value(statement.source);
    }
    emit(Opcode.readStart, statement.source !is null, statement.readsLines);
    const failed = statement.status is null ? -1 : newLabel();
    foreach (item; statement.items) {
      readItem(item, failed);
    }
    if (failed >= 0) {
      place(failed);
    }
    emit(Opcode.readEnd, failed >= 0);
    if (failed >= 0) {
      emit(Opcode.pushStatus);
      store(cast(Reference) statement.status);
    }
  }

  private void readItem(Expression item, int failed) {
    void emitRead(Opcode opcode, int a) {
      if (failed >= 0) {
        emitJump(opcode, failed, a);
      } else {
        emit(opcode, a, 0, -1);
      }
    }

    if (auto loop = cast(ImpliedDo) item) {
      countedLoop(loop.variable.symbol.encodedSlot, loop.from, loop.to, loop.step, {
        foreach (inner; loop.items) {
          readItem(inner, failed);
        }
      });
      return;
    }
    auto target = cast(Reference) item;
    if (target.kind == ReferenceKind.wholeArray) {
      emitRead(Opcode.readArray, target.symbol.encodedSlot);
    } else if (target.kind == ReferenceKind.section) {
      const slot = loadSection(target);
      emitRead(Opcode.readArray, slot);
      storeSection(target, slot);
    } else {
      emitRead(Opcode.readItem, target.type);
      store(target);
    }
  }

  // Variables

  private void load(Symbol symbol) {
    emit(symbol.isGlobal ? Opcode.loadGlobal : Opcode.loadLocal, symbol.slot);
  }

  private void store(Symbol symbol) {
    if (symbol.type == DataType.text) {
      if (symbol.textLength >= 0) {
        emit(Opcode.fitText, symbol.textLength);
      } else if (symbol.textLength == Symbol.assumedLength) {
        load(symbol);
        emit(Opcode.fitLike);
      }
    }
    emit(symbol.isGlobal ? Opcode.storeGlobal : Opcode.storeLocal, symbol.slot);
  }

  /// Pop a value into a variable, array element or substring.
  private void store(Reference target) {
    if (target.range !is null) {
      // Subscripts are needed twice, to load the old text and to store the new one
      freeze(target);
      loadBase(target);
      range(target);
      emit(Opcode.replaceText);
    }
    if (target.kind == ReferenceKind.element) {
      foreach (argument; target.arguments) {
        value(argument);
      }
      emit(Opcode.storeElement, target.symbol.encodedSlot, target.symbol.rank);
    } else {
      store(target.symbol);
    }
  }

  /// Variable or element without its substring range.
  private void loadBase(Reference reference) {
    if (reference.kind == ReferenceKind.element) {
      foreach (argument; reference.arguments) {
        value(argument);
      }
      emit(Opcode.loadElement, reference.symbol.encodedSlot, reference.symbol.rank);
    } else {
      load(reference.symbol);
    }
  }

  private void range(Reference reference) {
    if (reference.range.from !is null) {
      value(reference.range.from);
    } else {
      integer(1);
    }
    if (reference.range.to !is null) {
      value(reference.range.to);
    } else {
      // Marks the end of the text
      integer(long.min);
    }
  }

  /// Evaluate subscripts and substring bounds now, so that they can be used several times.
  private void freeze(Reference reference) {
    foreach (ref argument; reference.arguments) {
      if (auto range = cast(Range) argument) {
        foreach (part; [0, 1, 2]) {
          auto bound = part == 0 ? range.from : part == 1 ? range.to : range.step;
          if (bound is null) {
            continue;
          }
          bound = frozen(bound);
          if (part == 0) {
            range.from = bound;
          } else if (part == 1) {
            range.to = bound;
          } else {
            range.step = bound;
          }
        }
      } else {
        argument = argument.rank > 0 ? hoist(argument) : frozen(argument);
      }
    }
    if (reference.range !is null) {
      if (reference.range.from !is null) {
        reference.range.from = frozen(reference.range.from);
      }
      if (reference.range.to !is null) {
        reference.range.to = frozen(reference.range.to);
      }
    }
  }

  private Expression frozen(Expression expression) {
    if (cast(Literal) expression || cast(Temporary) expression) {
      return expression;
    }
    const slot = newLocal();
    value(expression);
    emit(Opcode.storeLocal, slot);
    return new Temporary(expression, slot);
  }

  // Expressions

  /// Push the value of an expression. Arrays push the element at `_elementIndex`.
  private void value(Expression expression) {
    if (auto item = cast(Literal) expression) {
      constant(item.type, item.value);
    } else if (auto item = cast(Reference) expression) {
      reference(item);
    } else if (auto item = cast(Temporary) expression) {
      if (item.rank > 0) {
        emit(Opcode.loadLinear, item.slot, _elementIndex);
      } else {
        emit(Opcode.loadLocal, item.slot);
      }
    } else if (auto item = cast(Conversion) expression) {
      value(item.operand);
      emit(item.type == DataType.real_ ? Opcode.toReal : Opcode.toInteger);
    } else if (auto item = cast(Unary) expression) {
      value(item.operand);
      emit(item.operator == ".not." ? Opcode.not
        : item.type == DataType.real_ ? Opcode.negateReal : Opcode.negateInteger);
    } else if (auto item = cast(Binary) expression) {
      binary(item);
    } else {
      assert(false, "Unknown expression");
    }
  }

  private void binary(Binary expression) {
    const operator = expression.operator;
    if (operator.among(".and.", ".or.")) {
      const isFalse = newLabel();
      const end = newLabel();
      branch(expression, false, isFalse);
      integer(1);
      emitJump(Opcode.jump, end);
      place(isFalse);
      integer(0);
      place(end);
      return;
    }

    value(expression.left);
    value(expression.right);
    Comparison comparison;
    if (toComparison(operator, comparison)) {
      emit(Opcode.compare, comparison, expression.left.type);
      return;
    }
    const isReal = expression.type == DataType.real_;
    switch (operator) {
      case ".eqv.": emit(Opcode.compare, Comparison.equal, DataType.logical); break;
      case ".neqv.": emit(Opcode.compare, Comparison.notEqual, DataType.logical); break;
      case "//": emit(Opcode.concat); break;
      case "+": emit(isReal ? Opcode.addReal : Opcode.addInteger); break;
      case "-": emit(isReal ? Opcode.subtractReal : Opcode.subtractInteger); break;
      case "*": emit(isReal ? Opcode.multiplyReal : Opcode.multiplyInteger); break;
      case "/": emit(isReal ? Opcode.divideReal : Opcode.divideInteger); break;
      case "**":
        emit(!isReal ? Opcode.powerInteger
          : expression.right.type == DataType.real_ ? Opcode.powerReal : Opcode.powerRealInteger);
        break;
      default: assert(false, operator);
    }
  }

  /// Jump if a condition has the given value. The right side of .AND. and .OR. is only evaluated if necessary.
  private void branch(Expression condition, bool when, int label) {
    if (auto item = cast(Unary) condition) {
      branch(item.operand, !when, label);
      return;
    }
    if (auto item = cast(Literal) condition) {
      if ((item.value.integer != 0) == when) {
        emitJump(Opcode.jump, label);
      }
      return;
    }
    if (auto item = cast(Binary) condition) {
      if (item.operator.among(".and.", ".or.")) {
        // A single side decides about .AND. when it is false, and about .OR. when it is true
        const decisive = item.operator == ".or.";
        if (when == decisive) {
          branch(item.left, when, label);
          branch(item.right, when, label);
        } else {
          const skip = newLabel();
          branch(item.left, decisive, skip);
          branch(item.right, when, label);
          place(skip);
        }
        return;
      }
      Comparison comparison;
      if (toComparison(item.operator, comparison)) {
        value(item.left);
        value(item.right);
        emitJump(Opcode.jumpCompare, label, when ? comparison : opposite(comparison), item.left.type);
        return;
      }
    }
    value(condition);
    emitJump(when ? Opcode.jumpIfTrue : Opcode.jumpIfFalse, label);
  }

  private void reference(Reference expression) {
    final switch (expression.kind) {
      case ReferenceKind.scalar, ReferenceKind.element:
        loadBase(expression);
        if (expression.range !is null) {
          range(expression);
          emit(Opcode.substring);
        }
        break;
      case ReferenceKind.wholeArray:
        emit(Opcode.loadLinear, expression.symbol.encodedSlot, _elementIndex);
        break;
      case ReferenceKind.procedure:
        callProcedure(expression);
        emit(Opcode.pushResult);
        break;
      case ReferenceKind.intrinsic:
        intrinsic(expression);
        break;
      case ReferenceKind.section:
        assert(false, "Sections are copied before their elements are used");
      case ReferenceKind.unresolved:
        assert(false, "Unresolved name");
    }
  }

  private void intrinsic(Reference call) {
    const function_ = cast(Intrinsic) call.index;
    if (function_ < Intrinsic.all) {
      foreach (argument; call.arguments) {
        value(argument);
      }
      emit(Opcode.intrinsic, function_, cast(int) call.arguments.length, call.arguments[0].type);
      return;
    }

    int slot() {
      int result;
      return isStoredArray(call.arguments[0], result) ? result : storeTemporary(call.arguments[0]);
    }

    void reduce(Reduction reduction) {
      build(call.arguments[0]);
      emit(Opcode.buildReduce, reduction, call.arguments[0].type);
    }

    switch (function_) {
      case Intrinsic.allocated: emit(Opcode.isAllocated, slot); break;
      case Intrinsic.size:
        if (call.arguments.length == 1) {
          emit(Opcode.arraySize, slot);
        } else {
          value(call.arguments[1]);
          emit(Opcode.arrayExtent, slot);
        }
        break;
      case Intrinsic.lbound, Intrinsic.ubound:
        value(call.arguments[1]);
        emit(Opcode.arrayBound, slot, function_ == Intrinsic.ubound);
        break;
      case Intrinsic.sum: reduce(Reduction.sum); break;
      case Intrinsic.product: reduce(Reduction.product); break;
      case Intrinsic.maxval: reduce(Reduction.maxval); break;
      case Intrinsic.minval: reduce(Reduction.minval); break;
      case Intrinsic.count: reduce(Reduction.count); break;
      case Intrinsic.any: reduce(Reduction.any); break;
      case Intrinsic.all: reduce(Reduction.all); break;
      default: assert(false, "Unknown intrinsic function");
    }
  }

  /**
   * Call a procedure. Fortran passes variables by reference: scalars are copied
   * into the frame of the procedure and back afterwards, arrays are shared.
   */
  private void callProcedure(Reference call) {
    auto unit = _tree.units[call.index];
    Reference[] results;
    Reference[] sections;
    int[] sectionSlots;
    foreach (i, argument; call.arguments) {
      auto dummy = unit.dummies[i];
      if (dummy.rank > 0) {
        int slot;
        auto section = cast(Reference) argument;
        if (section !is null && section.kind == ReferenceKind.section) {
          slot = loadSection(section);
          if (dummy.isAssigned && !section.symbol.isParameter && section.symbol.intent != Intent.in_) {
            sections ~= section;
            sectionSlots ~= slot;
          }
        } else if (!isStoredArray(argument, slot)) {
          slot = storeTemporary(argument);
        }
        emit(Opcode.pushArray, slot);
        continue;
      }
      auto variable = cast(Reference) argument;
      if (dummy.isAssigned && variable !is null && variable.symbol !is null && !variable.symbol.isParameter
        && variable.symbol.intent != Intent.in_) {
        freeze(variable);
        results ~= variable;
      } else {
        results ~= null;
      }
      value(argument);
    }
    emit(Opcode.call, call.index);
    foreach_reverse (variable; results) {
      if (variable is null) {
        emit(Opcode.drop);
      } else {
        store(variable);
      }
    }
    foreach (i, section; sections) {
      storeSection(section, sectionSlots[i]);
    }
  }

  // Array sections

  /// Push the description of a part of an array, see `SubscriptKind`.
  private void subscripts(Reference section) {
    void describe(SubscriptKind kind, Expression first, Expression second = null, Expression third = null) {
      integer(kind);
      foreach (i, item; [first, second, third]) {
        if (item !is null) {
          value(item);
        } else {
          integer(i == 2 ? 1 : long.min);
        }
      }
    }

    foreach (argument; section.arguments) {
      if (auto range = cast(Range) argument) {
        describe(SubscriptKind.range, range.from, range.to, range.step);
      } else if (argument.rank > 0) {
        int slot;
        if (!isStoredArray(argument, slot)) {
          slot = storeTemporary(argument);
        }
        describe(SubscriptKind.list, new Literal(argument.position, DataType.integer, Value.of(cast(long) slot)));
      } else {
        describe(SubscriptKind.index, argument);
      }
    }
  }

  /// Copy a section into a temporary array. Its subscripts are fixed, so that it can be stored later.
  private int loadSection(Reference section) {
    freeze(section);
    const slot = newArray(section.type);
    subscripts(section);
    emit(Opcode.loadSection, section.symbol.encodedSlot, section.symbol.rank, slot);
    return slot;
  }

  private void storeSection(Reference section, int slot) {
    emit(Opcode.buildStart);
    emit(Opcode.buildArray, slot);
    subscripts(section);
    emit(Opcode.storeSection, section.symbol.encodedSlot, section.symbol.rank, slot);
  }

  // Whole arrays

  /// Is this an array variable that needs no calculation?
  private static bool isStoredArray(Expression expression, out int slot) {
    if (auto item = cast(Temporary) expression) {
      slot = item.slot;
      return item.rank > 0;
    }
    auto reference = cast(Reference) expression;
    if (reference is null || reference.kind != ReferenceKind.wholeArray) {
      return false;
    }
    slot = reference.symbol.encodedSlot;
    return true;
  }

  private int storeTemporary(Expression expression) {
    const shape = build(expression);
    const slot = newArray(expression.type);
    emit(Opcode.buildStore, slot, true, shape);
    return slot;
  }

  /// Collect the elements of an array expression in a new list. Returns an array with the same shape or `noSlot`.
  private int build(Expression expression) {
    if (auto constructor = cast(ArrayConstructor) expression) {
      emit(Opcode.buildStart);
      foreach (item; constructor.items) {
        appendItem(item);
      }
      return noSlot;
    }
    auto source = hoist(expression);
    emit(Opcode.buildStart);
    int slot;
    if (isStoredArray(source, slot)) {
      emit(Opcode.buildArray, slot);
      return slot;
    }
    return elementwise(source, { emit(Opcode.buildAppend); });
  }

  private void appendItem(Expression item) {
    if (auto loop = cast(ImpliedDo) item) {
      countedLoop(loop.variable.symbol.encodedSlot, loop.from, loop.to, loop.step, {
        foreach (inner; loop.items) {
          appendItem(inner);
        }
      });
      return;
    }
    if (item.rank == 0) {
      value(item);
      emit(Opcode.buildAppend);
      return;
    }
    item = hoist(item);
    int slot;
    if (isStoredArray(item, slot)) {
      emit(Opcode.buildArray, slot);
    } else {
      elementwise(item, { emit(Opcode.buildAppend); });
    }
  }

  /**
   * Evaluate the parts of an array expression that are the same for every
   * element once. This also keeps function calls from being repeated.
   */
  private Expression hoist(Expression expression) {
    if (expression.rank == 0) {
      auto variable = cast(Reference) expression;
      const isSimple = variable !is null && variable.kind == ReferenceKind.scalar && variable.range is null;
      return isSimple ? expression : frozen(expression);
    }
    if (cast(ArrayConstructor) expression) {
      return new Temporary(expression, storeTemporary(expression));
    }
    if (auto item = cast(Conversion) expression) {
      item.operand = hoist(item.operand);
    } else if (auto item = cast(Unary) expression) {
      item.operand = hoist(item.operand);
    } else if (auto item = cast(Binary) expression) {
      item.left = hoist(item.left);
      item.right = hoist(item.right);
    } else if (auto item = cast(Reference) expression) {
      if (item.kind == ReferenceKind.section) {
        return new Temporary(item, loadSection(item));
      }
      foreach (ref argument; item.arguments) {
        argument = hoist(argument);
      }
    }
    return expression;
  }

  private static void collectArrays(Expression expression, ref int[] slots) {
    int slot;
    if (isStoredArray(expression, slot)) {
      slots ~= slot;
    } else if (auto item = cast(Conversion) expression) {
      collectArrays(item.operand, slots);
    } else if (auto item = cast(Unary) expression) {
      collectArrays(item.operand, slots);
    } else if (auto item = cast(Binary) expression) {
      collectArrays(item.left, slots);
      collectArrays(item.right, slots);
    } else if (auto item = cast(Reference) expression) {
      foreach (argument; item.arguments) {
        collectArrays(argument, slots);
      }
    }
  }

  /// Push every element of a hoisted array expression and let `consume` handle it.
  private int elementwise(Expression expression, scope void delegate() @safe consume) {
    int[] slots;
    collectArrays(expression, slots);
    foreach (slot; slots[1 .. $]) {
      if (slot != slots[0]) {
        emit(Opcode.conform, slots[0], slot);
      }
    }
    const outer = _elementIndex;
    scope (exit) _elementIndex = outer;
    _elementIndex = newLocal();
    integer(0);
    emit(Opcode.arraySize, slots[0]);
    integer(1);
    emit(Opcode.subtractInteger);
    integer(1);
    repeatLoop(~_elementIndex, {
      value(expression);
      consume();
    });
    return slots[0];
  }
}
