module uim.compilers.cobol.domain.services.codegenerator;

import std.algorithm : canFind, max;
import std.conv : to;
import std.utf : toUTF32;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.services.functions;
import uim.compilers.cobol.domain.services.layouter;
import uim.compilers.cobol.domain.services.texts;
import uim.compilers.cobol.domain.types;

@safe:

/// How a value takes part in moves and comparisons.
private enum Category {
  invalid, /// An error was reported
  number,
  text,
  group,
  figurative
}

/// Ends the generation. Some short sources repeat their operands many times.
private final class ProgramTooLarge : Exception {
  this() pure nothrow {
    super("The program is too large");
  }
}

/// Paragraph or section of the current program.
private struct ProcedureSymbol {
  string name;
  string section;
  bool isSection;
  int id;
  int entry; /// Label
}

/// Data item after its constant subscripts were resolved.
private struct Place {
  int field = -1;
  int offset;
  bool isStatic; /// Otherwise, the place is on the stack
  bool isPart;   /// Reference modification
}

private struct NumberKey {
  ulong low;
  ulong high;
  int scale;
}

/// Checks the programs and translates them into bytecode.
struct CodeGenerator {
  private enum maxInstructions = 1_000_000;

  private ProgramUnit[] _units;
  private DiagnosticBag _diagnostics;
  private Layouter _layout;
  private Scope[] _scopes;
  private Scope _scope;
  private Bytecode _result;
  private int[] _labels;      /// Addresses
  private int _line;
  private int[dstring] _textIndexes;
  private int[NumberKey] _numberIndexes;
  private bool[string] _reported;
  private ProcedureSymbol[] _procedures;
  private int _program;
  private int _procedureCount;
  private string _section;
  private int _sentenceEnd;
  private int _paragraphEnd;
  private int _sectionEnd;
  private int[] _loopEnds;
  private int[] _loopCycles;

  this(ProgramUnit[] units, DiagnosticBag diagnostics, ExternalFunction[] externals = null) {
    _result.externals = externals;
    _units = units;
    _diagnostics = diagnostics;
    _layout = Layouter(diagnostics);
  }

  /// The result is only usable if there are no errors.
  Bytecode generate() {
    foreach (i, unit; _units) {
      foreach (other; _units[0 .. i]) {
        if (other.name == unit.name) {
          error(unit, "The program '" ~ unit.name ~ "' exists twice");
        }
      }
      _scopes ~= _layout.addProgram(unit);
    }
    _layout.finish();
    foreach (i, unit; _units) {
      _scope = _scopes[i];
      _result.programs ~= ProgramInfo(unit.name, 0, parametersOf(unit));
      resolveSizes();
    }
    try {
      foreach (i, unit; _units) {
        if (!_diagnostics.isFull) {
          generateProgram(cast(int) i, unit);
        }
      }
    } catch (ProgramTooLarge failure) {
      _diagnostics.error(Position(_line, 1), failure.msg);
      return Bytecode.init;
    }
    foreach (ref instruction; _result.code) {
      if (instruction.opcode.hasTarget && instruction.c >= 0) {
        instruction.c = _labels[instruction.c];
      }
    }
    _result.fields = _layout.fields;
    _result.records = _layout.records;
    _result.storageLength = _layout.storageLength;
    _result.argumentCount = _layout.argumentCount;
    return _result;
  }

  // Helpers

  private void error(const Node node, string message) {
    _diagnostics.error(node.position, message);
  }

  private void emit(Opcode opcode, int a = 0, int b = 0, int c = 0) {
    if (_result.code.length == maxInstructions) {
      throw new ProgramTooLarge;
    }
    _result.code ~= Instruction(opcode, a, b, c);
    _result.lines ~= _line;
  }

  private int newLabel() {
    _labels ~= -1;
    return cast(int) _labels.length - 1;
  }

  private void place(int label) {
    _labels[label] = cast(int) _result.code.length;
  }

  private void jump(int label) {
    emit(Opcode.jump, 0, 0, label);
  }

  private int newSlot() {
    return _result.slotCount++;
  }

  private int textIndex(dstring text) {
    if (auto index = text in _textIndexes) {
      return *index;
    }
    _result.texts ~= text;
    return _textIndexes[text] = cast(int) _result.texts.length - 1;
  }

  private void pushConstant(Decimal number) {
    const key = NumberKey(number.value.data.lo, number.value.data.hi, number.scale);
    auto index = key in _numberIndexes;
    if (index is null) {
      _result.numbers ~= number;
      _numberIndexes[key] = cast(int) _result.numbers.length - 1;
      index = key in _numberIndexes;
    }
    emit(Opcode.pushNumber, *index);
  }

  private void pushConstant(dstring text) {
    emit(Opcode.pushText, textIndex(text));
  }

  private ref Field fieldAt(int index) return {
    return _layout.fields[index];
  }

  // Names

  private bool matches(int field, string[] qualifiers) {
    int parent = field;
    foreach (qualifier; qualifiers) {
      do {
        if (parent < 0) {
          return false;
        }
        parent = fieldAt(parent).parent;
      } while (parent >= 0 && fieldAt(parent).name != qualifier);
      if (parent < 0) {
        return false;
      }
    }
    return true;
  }

  /// Index of the data item, or -1 after reporting an error.
  private int resolve(Reference reference) {
    if (reference.field >= 0) {
      return reference.field;
    }
    int found = -1;
    foreach (candidate; _scope.fields.get(reference.name, null)) {
      if (matches(candidate, reference.qualifiers)) {
        if (found >= 0) {
          error(reference, "The name '" ~ reference.name ~ "' is ambiguous. Qualify it with OF");
          return -1;
        }
        found = candidate;
      }
    }
    if (found < 0) {
      const name = _program.to!string ~ " " ~ reference.name;
      if (name !in _reported) {
        _reported[name] = true;
        error(reference, reference.name in _scope.conditions
          ? "'" ~ reference.name ~ "' is a condition-name and not a data item"
          : "The data item '" ~ reference.name ~ "' does not exist");
      }
    }
    reference.field = found;
    return found;
  }

  private static Reference withField(Reference original, int field) {
    auto result = new Reference;
    result.position = original.position;
    result.name = original.name;
    result.subscripts = original.subscripts;
    result.field = field;
    return result;
  }

  private bool findCondition(Reference reference, out ConditionName condition) {
    foreach (candidate; _scope.conditions.get(reference.name, null)) {
      // The item itself can be a qualifier
      if (reference.qualifiers.length == 0 || matches(candidate.field, reference.qualifiers)
          || (fieldAt(candidate.field).name == reference.qualifiers[0]
            && matches(candidate.field, reference.qualifiers[1 .. $]))) {
        condition = candidate;
        return true;
      }
    }
    return false;
  }

  private int[] parametersOf(ProgramUnit unit) {
    int[] result;
    foreach (parameter; unit.parameters) {
      if (auto field = parameter.name in _scope.linkage) {
        if (result.canFind(*field)) {
          error(parameter, "The argument '" ~ parameter.name ~ "' exists twice");
        }
        result ~= *field;
      } else {
        error(parameter, "'" ~ parameter.name ~ "' has to be an item with the level 1 or 77 in the LINKAGE SECTION");
      }
    }
    if (_scope is _scopes[0] && result.length) {
      error(unit.parameters[0], "The main program cannot have arguments");
    }
    return result;
  }

  private void resolveSizes() {
    foreach (table, reference; _scope.sizes) {
      const size = resolve(reference);
      if (size < 0) {
        continue;
      }
      if (!fieldAt(size).kind.isNumeric || dimensionsOf(size).length || reference.subscripts.length) {
        error(reference, "The size of a table needs a numeric item outside of tables");
        continue;
      }
      fieldAt(table).sizeField = size;
    }
  }

  /// Tables around a field, starting with the outermost one.
  private int[] dimensionsOf(int field) {
    int[] result;
    for (int i = field; i >= 0; i = fieldAt(i).parent) {
      if (fieldAt(i).occurs) {
        result = i ~ result;
      }
    }
    return result;
  }

  // Places

  /**
   * Resolve a data item.
   *
   * Params: isWhole = the table itself is meant and has no subscript of its own
   */
  private Place prepare(Reference reference, bool isWhole = false) {
    Place result;
    const field = resolve(reference);
    if (field < 0) {
      return result;
    }
    auto dimensions = dimensionsOf(field);
    if (isWhole && dimensions.length) {
      dimensions = dimensions[0 .. $ - 1];
    }
    if (reference.subscripts.length != dimensions.length) {
      error(reference, "'" ~ reference.name ~ "' needs " ~ (dimensions.length == 0 ? "no subscript"
          : dimensions.length == 1 ? "a subscript" : dimensions.length.to!string ~ " subscripts"));
      return result;
    }
    result.field = field;
    result.isPart = reference.start !is null;

    int[] tables;
    Expression[] subscripts;
    foreach (i, table; dimensions) {
      Decimal value;
      if (fieldAt(table).sizeField < 0 && isConstant(reference.subscripts[i], value)) {
        long number;
        if (!value.isInteger || !value.toLong(number) || number < 1 || number > fieldAt(table).occurs) {
          error(reference.subscripts[i], "The subscript " ~ value.toString ~ " is outside of 1 to "
              ~ fieldAt(table).occurs.to!string);
          number = 1;
        }
        result.offset += cast(int)((number - 1) * fieldAt(table).length);
      } else {
        tables ~= table;
        subscripts ~= reference.subscripts[i];
      }
    }
    result.isStatic = tables.length == 0 && !result.isPart;
    if (!result.isStatic) {
      emit(Opcode.locate, field, result.offset);
      foreach (i, table; tables) {
        pushNumber(subscripts[i]);
        emit(Opcode.index, table);
      }
      if (result.isPart) {
        pushSlice(reference.start, reference.length, Opcode.slice);
      }
    }
    return result;
  }

  private void pushSlice(Expression start, Expression length, Opcode opcode) {
    pushNumber(start);
    if (length !is null) {
      pushNumber(length);
    }
    emit(opcode, length !is null);
  }

  /// Push the place of a data item.
  private Place pushPlace(Reference reference, bool isWhole = false) {
    auto result = prepare(reference, isWhole);
    if (result.isStatic) {
      emit(Opcode.locate, result.field, result.offset);
    }
    return result;
  }

  // Values

  private Category categoryOf(Expression expression) {
    if (auto reference = cast(Reference) expression) {
      const field = resolve(reference);
      if (field < 0) {
        return Category.invalid;
      }
      const kind = fieldAt(field).kind;
      return reference.start !is null ? Category.text : kind == FieldKind.group ? Category.group
        : kind.isNumeric ? Category.number : Category.text;
    }
    if (cast(TextLiteral) expression) {
      return Category.text;
    }
    if (cast(Figurative) expression) {
      return Category.figurative;
    }
    if (auto call = cast(FunctionCall) expression) {
      return givesText(call) ? Category.text : Category.number;
    }
    if (auto kept = cast(KeptValue) expression) {
      return kept.isText ? Category.text : Category.number;
    }
    return Category.number;
  }

  /// Calculate an expression without data items while compiling.
  private static bool isConstant(Expression expression, out Decimal value) {
    if (auto literal = cast(NumberLiteral) expression) {
      value = literal.value;
      return true;
    }
    Decimal left, right;
    if (auto negation = cast(Negation) expression) {
      if (!isConstant(negation.operand, left)) {
        return false;
      }
      value = left.negated;
      return true;
    }
    auto binary = cast(BinaryExpression) expression;
    if (binary is null || !isConstant(binary.left, left) || !isConstant(binary.right, right)) {
      return false;
    }
    switch (binary.operator) {
      case '+': return add(left, right, value);
      case '-': return add(left, right.negated, value);
      case '*': return multiply(left, right, value);
      case '/': return !right.isZero && divide(left, right, value);
      default: return power(left, right, value);
    }
  }

  private void pushNumber(Expression expression) {
    Decimal constant;
    if (isConstant(expression, constant)) {
      pushConstant(constant);
    } else if (auto reference = cast(Reference) expression) {
      if (categoryOf(reference) == Category.invalid) {
        return;
      }
      if (categoryOf(reference) != Category.number) {
        error(reference, "'" ~ reference.name ~ "' is not a numeric item");
        return;
      }
      const place = prepare(reference);
      if (place.isStatic) {
        emit(Opcode.loadItem, place.field, place.offset);
      } else {
        emit(Opcode.loadNumber, place.field);
      }
    } else if (auto kept = cast(KeptValue) expression) {
      emit(Opcode.loadSlot, kept.slot);
    } else if (auto call = cast(FunctionCall) expression) {
      if (givesText(call)) {
        error(call, "The function " ~ call.name ~ " does not return a number");
        return;
      }
      pushCall(call);
    } else if (auto negation = cast(Negation) expression) {
      pushNumber(negation.operand);
      emit(Opcode.negate);
    } else if (auto binary = cast(BinaryExpression) expression) {
      pushNumber(binary.left);
      pushNumber(binary.right);
      emit(opcodeOf(binary.operator));
    } else {
      auto figurative = cast(Figurative) expression;
      if (figurative is null || !figurative.isZero) {
        error(expression, "A number is needed here");
      }
      pushConstant(Decimal(0));
    }
  }

  private static Opcode opcodeOf(char operator) pure nothrow @nogc {
    switch (operator) {
      case '+': return Opcode.add;
      case '-': return Opcode.subtract;
      case '*': return Opcode.multiply;
      case '/': return Opcode.divide;
      default: return Opcode.power;
    }
  }

  private bool givesText(FunctionCall call) {
    return call.external >= 0 ? _result.externals[call.external].givesText : findFunctionInfo(call.name).givesText;
  }

  private void pushCall(FunctionCall call) {
    if (call.external >= 0) {
      foreach (i, argument; call.arguments) {
        pushArgument(argument, _result.externals[call.external].parameters[i].isText);
      }
      emit(Opcode.callExternal, call.external, 0, -1);
      pushPart(call);
      return;
    }
    const index = findFunction(call.name);
    const info = functions[index];
    if (info.id == FunctionId.length) {
      // The length of an item is known, even if it is a whole table
      auto reference = cast(Reference) call.arguments[0];
      if (reference !is null && reference.start is null) {
        const field = resolve(reference);
        if (field >= 0) {
          const isTable = fieldAt(field).occurs && reference.subscripts.length == 0;
          pushConstant(Decimal(isTable ? fieldAt(field).totalLength : fieldAt(field).length));
        }
        return;
      }
    }
    foreach (argument; call.arguments) {
      if (info.takesText) {
        pushRaw(argument);
      } else {
        pushNumber(argument);
      }
    }
    emit(Opcode.callFunction, index, cast(int) call.arguments.length, call.option);
    pushPart(call);
  }

  /// Push an argument of a D function.
  private void pushArgument(Expression argument, bool isText) {
    if (!isText) {
      pushNumber(argument);
      return;
    }
    if (categoryOf(argument) == Category.number) {
      // The usual notation instead of the bare digits
      pushNumber(argument);
      emit(Opcode.numberToText);
      return;
    }
    pushText(argument);
    if (cast(Reference) argument) {
      // D texts have no fixed length, so the padding is of no use
      emit(Opcode.trimText);
    }
  }

  /// Apply the reference modification of a function call.
  private void pushPart(FunctionCall call) {
    if (call.start !is null) {
      if (!givesText(call)) {
        error(call, "Only texts have parts");
        return;
      }
      pushSlice(call.start, call.length, Opcode.sliceText);
    }
  }

  /// Push a value as text, numbers without sign and decimal point.
  private void pushText(Expression expression) {
    if (auto literal = cast(TextLiteral) expression) {
      pushConstant(literal.text.toUTF32);
    } else if (auto literal = cast(NumberLiteral) expression) {
      dstring digits;
      foreach (c; literal.text) {
        if (c != '.') {
          digits ~= c;
        }
      }
      pushConstant(digits);
    } else if (auto figurative = cast(Figurative) expression) {
      pushConstant(figurative.text);
    } else if (auto reference = cast(Reference) expression) {
      const category = categoryOf(reference);
      if (category != Category.invalid) {
        const place = pushPlace(reference);
        emit(category == Category.number ? Opcode.loadDigits : Opcode.loadText, place.field);
      }
    } else if (auto kept = cast(KeptValue) expression) {
      emit(kept.isText ? Opcode.loadTextSlot : Opcode.loadSlot, kept.slot);
      if (!kept.isText) {
        emit(Opcode.numberToText);
      }
    } else if (categoryOf(expression) == Category.text) {
      pushCall(cast(FunctionCall) expression);
    } else {
      pushNumber(expression);
      emit(Opcode.numberToText);
    }
  }

  /// Push the characters of a data item, or another value as text.
  private void pushRaw(Expression expression) {
    if (auto reference = cast(Reference) expression) {
      pushPlace(reference);
      emit(Opcode.loadText);
    } else {
      pushText(expression);
    }
  }

  private void pushDisplay(Expression expression) {
    auto reference = cast(Reference) expression;
    if (reference !is null && categoryOf(reference) == Category.number) {
      const place = pushPlace(reference);
      emit(Opcode.loadDisplay, place.field);
    } else if (auto literal = cast(NumberLiteral) expression) {
      pushConstant((literal.value.isNegative ? "-"d : ""d) ~ literal.text.toUTF32);
    } else {
      pushText(expression);
    }
  }

  // Assignments

  /// Pop a number into a data item. Calculations check the size, moves do not.
  private void storeNumber(Reference target, bool isRounded, bool isMove = false) {
    const field = resolve(target);
    if (field < 0) {
      return;
    }
    if (target.start !is null || !(fieldAt(field).kind.isNumeric || fieldAt(field).kind == FieldKind.numericEdited)) {
      error(target, "'" ~ target.name ~ "' is not a numeric item");
      return;
    }
    const place = prepare(target);
    if (isMove) {
      if (place.isStatic) {
        emit(Opcode.locate, place.field, place.offset);
      }
      emit(Opcode.moveNumber, field);
    } else if (place.isStatic) {
      emit(Opcode.storeItem, field, place.offset, isRounded);
    } else {
      emit(Opcode.storeNumber, field, 0, isRounded);
    }
  }

  /// Pop a text into a data item.
  private void storeText(Reference target) {
    const place = pushPlace(target);
    if (place.field >= 0) {
      const isRaw = place.isPart || fieldAt(place.field).kind == FieldKind.group;
      emit(isRaw ? Opcode.moveRaw : Opcode.moveText, place.field);
    }
  }

  /// target = target operator value
  private void assign(Reference target, char operator, Expression value) {
    if (operator != '=') {
      pushNumber(target);
    }
    pushNumber(value);
    if (operator != '=') {
      emit(opcodeOf(operator));
    }
    storeNumber(target, false);
  }

  private static NumberLiteral literalOf(long value, Position position) {
    auto literal = new NumberLiteral;
    literal.value = Decimal(value);
    literal.text = value.to!string;
    literal.position = position;
    return literal;
  }

  private void move(Expression source, Reference target) {
    const from = categoryOf(source);
    const to = categoryOf(target);
    if (from == Category.invalid || to == Category.invalid) {
      return;
    }
    const kind = fieldAt(target.field).kind;
    const wantsNumber = to == Category.number || (kind == FieldKind.numericEdited && target.start is null);

    if (auto figurative = cast(Figurative) source) {
      if (figurative.isZero && wantsNumber) {
        pushConstant(Decimal(0));
        storeNumber(target, false, true);
      } else if (to == Category.number) {
        error(source, "This value cannot be moved to the numeric item '" ~ target.name ~ "'");
      } else {
        pushPlace(target);
        emit(Opcode.fill, textIndex(figurative.text));
      }
    } else if (from == Category.group || to == Category.group) {
      pushRaw(source);
      pushPlace(target);
      emit(Opcode.moveRaw);
    } else if (wantsNumber && from == Category.number) {
      pushNumber(source);
      storeNumber(target, false, true);
    } else if (auto literal = wantsNumber ? cast(TextLiteral) source : null) {
      Decimal number;
      if (!parseNumber(literal.text.toUTF32, true, number)) {
        error(source, "The text is not a number for the numeric item '" ~ target.name ~ "'");
      }
      pushConstant(number);
      storeNumber(target, false, true);
    } else {
      pushText(source);
      storeText(target);
    }
  }

  private void moveAll(Expression source, Reference[] targets) {
    if (targets.length > 1) {
      source = keep(source, targets);
    }
    foreach (target; targets) {
      move(source, target);
    }
  }

  private int recordOf(int field) {
    while (fieldAt(field).parent >= 0) {
      field = fieldAt(field).parent;
    }
    // Different names can stand for the same storage
    return fieldAt(field).argument >= 0 ? -1 : fieldAt(field).offset;
  }

  /// Make sure that the first targets of a MOVE do not change its source.
  private Expression keep(Expression source, Reference[] targets) {
    const category = categoryOf(source);
    auto reference = cast(Reference) source;
    if (category == Category.invalid || (reference is null && cast(FunctionCall) source is null)) {
      return source;
    }
    if (reference is null || reference.start !is null) {
      auto kept = new KeptValue;
      kept.position = source.position;
      kept.isText = category == Category.text;
      if (kept.isText) {
        kept.slot = _result.textSlotCount++;
        pushText(source);
        emit(Opcode.storeTextSlot, kept.slot);
      } else {
        kept.slot = newSlot;
        pushNumber(source);
        emit(Opcode.storeSlot, kept.slot);
      }
      return kept;
    }
    bool mayOverlap = reference.subscripts.length > 0;
    foreach (target; targets) {
      const field = resolve(target);
      mayOverlap |= field >= 0 && (recordOf(field) < 0 || recordOf(reference.field) < 0
          || recordOf(field) == recordOf(reference.field));
    }
    return mayOverlap ? copyOf(reference, _layout.addCopy(reference.field)) : source;
  }

  /// Copy the characters of an item into a temporary one.
  private Reference copyOf(Expression source, int temporary) {
    auto copy = new Reference;
    copy.position = source.position;
    copy.field = temporary;
    pushRaw(source);
    pushPlace(copy);
    emit(Opcode.moveRaw);
    return copy;
  }

  private void moveCorresponding(Reference source, Reference target, int from, int to, ref bool isFound) {
    foreach (sourceChild; fieldAt(from).children) {
      foreach (targetChild; fieldAt(to).children) {
        const left = fieldAt(sourceChild);
        const right = fieldAt(targetChild);
        if (left.name.length == 0 || left.name != right.name || left.occurs || right.occurs || left.isRedefinition
            || right.isRedefinition) {
          continue;
        }
        if (left.kind == FieldKind.group && right.kind == FieldKind.group) {
          moveCorresponding(source, target, sourceChild, targetChild, isFound);
        } else {
          isFound = true;
          move(withField(source, sourceChild), withField(target, targetChild));
        }
      }
    }
  }

  // Conditions

  /// Continue at the label if the condition has the given result.
  private void branch(Condition condition, int label, bool result) {
    _line = condition.position.line ? condition.position.line : _line;
    if (auto relation = cast(Relation) condition) {
      compare(relation.comparison, relation.left, relation.right, label, result);
    } else if (auto junction = cast(Junction) condition) {
      if (junction.isAnd == result) {
        const skip = newLabel;
        branch(junction.left, skip, !result);
        branch(junction.right, label, result);
        place(skip);
      } else {
        branch(junction.left, label, result);
        branch(junction.right, label, result);
      }
    } else if (auto inversion = cast(Inversion) condition) {
      branch(inversion.operand, label, !result);
    } else if (auto constant = cast(ConstantCondition) condition) {
      if (constant.value == result) {
        jump(label);
      }
    } else if (auto test = cast(ClassTest) condition) {
      auto reference = cast(Reference) test.operand;
      if (reference is null) {
        error(test, "This condition needs a data item");
        return;
      }
      const place = pushPlace(reference);
      emit(result ? Opcode.jumpClass : Opcode.jumpNoClass, test.kind, place.isPart ? -1 : place.field, label);
    } else {
      branchNamed(cast(NamedCondition) condition, label, result);
    }
  }

  private void branchNamed(NamedCondition condition, int label, bool result) {
    auto reference = cast(Reference) condition.operand;
    ConditionName name;
    if (reference is null || !findCondition(reference, name)) {
      if (condition.previous !is null) {
        compare(condition.previous.comparison, condition.previous.left, condition.operand, label, result);
      } else {
        error(condition, "'" ~ reference.name ~ "' is not a condition-name");
      }
      return;
    }
    auto item = withField(reference, name.field);
    item.name = fieldAt(name.field).name;
    const skip = newLabel;
    const success = result ? label : skip;
    foreach (range; name.values) {
      if (range.last is null) {
        compare(Comparison.equal, item, range.first, success, true);
      } else {
        const next = newLabel;
        compare(Comparison.less, item, range.first, next, true);
        compare(Comparison.lessEqual, item, range.last, success, true);
        place(next);
      }
    }
    if (!result) {
      jump(label);
    }
    place(skip);
  }

  private void compare(Comparison comparison, Expression left, Expression right, int label, bool result) {
    const leftCategory = categoryOf(left), rightCategory = categoryOf(right);
    if (leftCategory == Category.invalid || rightCategory == Category.invalid) {
      return;
    }
    if (leftCategory == Category.figurative) {
      if (rightCategory == Category.figurative) {
        error(left, "The comparison needs a data item");
        return;
      }
      compare(comparison.mirrored, right, left, label, result);
      return;
    }
    if (!result) {
      comparison = comparison.negated;
    }
    auto figurative = cast(Figurative) right;
    if (leftCategory == Category.number && (rightCategory == Category.number
        || (figurative !is null && figurative.isZero))) {
      pushNumber(left);
      pushNumber(right);
      emit(Opcode.jumpNumbers, comparison, 0, label);
    } else if (figurative !is null) {
      pushRaw(left);
      emit(Opcode.jumpFill, comparison, textIndex(figurative.text), label);
    } else {
      const isRaw = leftCategory == Category.group || rightCategory == Category.group;
      foreach (operand; [left, right]) {
        if (isRaw) {
          pushRaw(operand);
        } else {
          pushText(operand);
        }
      }
      emit(Opcode.jumpTexts, comparison, 0, label);
    }
  }

  // Program structure

  private void generateProgram(int index, ProgramUnit unit) {
    _program = index;
    _scope = _scopes[index];
    _line = unit.position.line;
    _result.programs[index].entry = cast(int) _result.code.length;
    _result.procedures ~= ProcedureInfo(unit.name, cast(int) _result.code.length);
    if (index > 0) {
      foreach (record; _scope.localRecords) {
        emit(Opcode.resetStorage, record);
      }
    }

    _procedures = null;
    foreach (procedure; unit.procedures) {
      if (procedure.name.length) {
        foreach (other; _procedures) {
          if (other.name == procedure.name && other.section == procedure.section) {
            _diagnostics.error(procedure.position, "The name '" ~ procedure.name ~ "' exists twice");
          }
        }
        _procedures ~= ProcedureSymbol(procedure.name, procedure.section, procedure.isSection, _procedureCount++,
          newLabel);
      }
    }

    size_t next;
    int section = -1;
    _sectionEnd = newLabel;
    void endSection() {
      place(_sectionEnd);
      if (section >= 0) {
        emit(Opcode.procedureEnd, section);
      }
      _sectionEnd = newLabel;
    }

    foreach (procedure; unit.procedures) {
      int id = -1;
      if (procedure.name.length) {
        const symbol = _procedures[next++];
        if (symbol.isSection) {
          endSection();
          section = symbol.id;
        } else {
          id = symbol.id;
        }
        place(symbol.entry);
        _line = procedure.position.line;
        _result.procedures ~= ProcedureInfo(symbol.name, cast(int) _result.code.length);
      }
      _section = procedure.section;
      _paragraphEnd = newLabel;
      foreach (sentence; procedure.sentences) {
        _sentenceEnd = newLabel;
        generateAll(sentence.statements);
        place(_sentenceEnd);
      }
      place(_paragraphEnd);
      if (id >= 0) {
        emit(Opcode.procedureEnd, id);
      }
    }
    endSection();
    emit(index == 0 ? Opcode.end : Opcode.leave);
  }

  private bool findProcedure(ProcedureName name, out ProcedureSymbol result) {
    int count;
    foreach (symbol; _procedures) {
      if (symbol.name != name.name || (name.section.length && symbol.section != name.section)) {
        continue;
      }
      if (name.section.length == 0 && symbol.section == _section) {
        result = symbol;
        return true;
      }
      result = symbol;
      count++;
    }
    if (count != 1) {
      _diagnostics.error(name.position, "The paragraph '" ~ name.name
          ~ (count ? "' is ambiguous. Qualify it with OF" : "' does not exist"));
    }
    return count == 1;
  }

  private void generateAll(Statement[] statements) {
    foreach (statement; statements) {
      if (_diagnostics.isFull) {
        return;
      }
      _line = statement.position.line;
      generate(statement);
    }
  }

  private void generate(Statement statement) {
    if (auto s = cast(MoveStatement) statement) {
      generateMove(s);
    } else if (auto s = cast(ArithmeticStatement) statement) {
      generateArithmetic(s);
    } else if (auto s = cast(IfStatement) statement) {
      generateIf(s);
    } else if (auto s = cast(PerformStatement) statement) {
      generatePerform(s);
    } else if (auto s = cast(DisplayStatement) statement) {
      foreach (operand; s.operands) {
        pushDisplay(operand);
      }
      emit(Opcode.display, cast(int) s.operands.length, s.hasLineEnding);
    } else if (auto s = cast(EvaluateStatement) statement) {
      generateEvaluate(s);
    } else if (auto s = cast(ExitStatement) statement) {
      generateExit(s);
    } else if (auto s = cast(GoToStatement) statement) {
      generateGoTo(s);
    } else if (auto s = cast(AcceptStatement) statement) {
      generateAccept(s);
    } else if (auto s = cast(CallStatement) statement) {
      generateCall(s);
    } else if (auto s = cast(InitializeStatement) statement) {
      foreach (target; s.targets) {
        if (target.start !is null) {
          error(target, "INITIALIZE needs a whole item");
          continue;
        }
        const place = pushPlace(target);
        emit(Opcode.initialize, place.field);
      }
    } else if (auto s = cast(InspectStatement) statement) {
      generateInspect(s);
    } else if (auto s = cast(SearchStatement) statement) {
      generateSearch(s);
    } else if (auto s = cast(SetConditionStatement) statement) {
      generateSetCondition(s);
    } else if (auto s = cast(SortStatement) statement) {
      generateSort(s);
    } else if (auto s = cast(StringStatement) statement) {
      generateString(s);
    } else if (auto s = cast(UnstringStatement) statement) {
      generateUnstring(s);
    } else if (cast(StopStatement) statement) {
      emit(Opcode.stop);
    } else if (cast(NextSentenceStatement) statement) {
      jump(_sentenceEnd);
    } else {
      assert(cast(ContinueStatement) statement);
    }
  }

  // Statements

  private void generateMove(MoveStatement statement) {
    if (!statement.isCorresponding) {
      moveAll(statement.source, statement.targets);
      return;
    }
    auto source = cast(Reference) statement.source;
    foreach (target; statement.targets) {
      if (source is null || categoryOf(source) != Category.group || categoryOf(target) != Category.group) {
        error(statement, "MOVE CORRESPONDING needs two groups");
        return;
      }
      bool isFound;
      moveCorresponding(source, target, resolve(source), resolve(target), isFound);
      if (!isFound) {
        _diagnostics.warning(statement.position, "The groups have no items with the same name");
      }
    }
  }

  private void generateHandlers(Handlers handlers) {
    if (!handlers.hasFailure && handlers.success.length == 0) {
      return;
    }
    const failure = newLabel, done = newLabel;
    emit(Opcode.jumpIfFlag, 0, 0, failure);
    generateAll(handlers.success);
    jump(done);
    place(failure);
    generateAll(handlers.failure);
    place(done);
  }

  private void generateArithmetic(ArithmeticStatement statement) {
    const hasHandlers = statement.handlers.hasFailure || statement.handlers.success.length > 0;
    if (hasHandlers) {
      emit(Opcode.begin, statement.handlers.hasFailure);
    }
    auto value = statement.value;
    if (statement.remainder !is null) {
      // Calculate it first, because the result may replace an operand
      auto division = cast(BinaryExpression) value;
      const quotient = resolve(statement.receivers[0].target);
      if (quotient >= 0) {
        pushNumber(division.left);
        pushNumber(value);
        emit(Opcode.truncate, fieldAt(quotient).decimals);
        pushNumber(division.right);
        emit(Opcode.multiply);
        emit(Opcode.subtract);
      }
    }
    if (statement.receivers.length > 1) {
      auto kept = new KeptValue;
      kept.position = value.position;
      kept.slot = newSlot;
      pushNumber(value);
      emit(Opcode.storeSlot, kept.slot);
      value = kept;
    }
    foreach (receiver; statement.receivers) {
      if (statement.operator != '=') {
        pushNumber(receiver.target);
      }
      pushNumber(value);
      if (statement.operator != '=') {
        emit(opcodeOf(statement.operator));
      }
      storeNumber(receiver.target, receiver.isRounded);
    }
    if (statement.remainder !is null) {
      storeNumber(statement.remainder, false);
    }
    if (hasHandlers) {
      emit(Opcode.finish);
      generateHandlers(statement.handlers);
    }
  }

  private void generateIf(IfStatement statement) {
    const alternative = newLabel;
    branch(statement.condition, alternative, false);
    generateAll(statement.consequent);
    if (statement.alternative.length) {
      const done = newLabel;
      jump(done);
      place(alternative);
      generateAll(statement.alternative);
      place(done);
    } else {
      place(alternative);
    }
  }

  private void generatePerform(PerformStatement statement) {
    ProcedureSymbol first, last;
    const isNamed = statement.first.name.length > 0;
    if (isNamed && !(findProcedure(statement.first, first) & findProcedure(statement.last, last))) {
      return;
    }
    const line = _line;
    const done = newLabel, cycle = newLabel;

    void performBody() {
      if (isNamed) {
        emit(Opcode.perform, last.id, 0, first.entry);
        return;
      }
      _loopEnds ~= done;
      _loopCycles ~= cycle;
      generateAll(statement.statements);
      _loopEnds.length--;
      _loopCycles.length--;
      _line = line;
    }

    void vary(size_t level) @safe {
      auto loop = statement.varying[level];
      const start = newLabel, test = newLabel, end = newLabel;
      const isInnermost = level + 1 == statement.varying.length;

      void inner() {
        if (isInnermost) {
          performBody();
          place(cycle);
        } else {
          vary(level + 1);
        }
      }

      void advance() {
        assign(loop.variable, '+', loop.by);
        if (!isInnermost) {
          assign(statement.varying[level + 1].variable, '=', statement.varying[level + 1].from);
        }
      }

      if (statement.testsAfter) {
        place(start);
        inner();
        branch(loop.until, end, true);
        advance();
        jump(start);
      } else {
        jump(test);
        place(start);
        inner();
        advance();
        place(test);
        branch(loop.until, start, false);
      }
      place(end);
    }

    if (statement.varying.length) {
      foreach (loop; statement.varying) {
        assign(loop.variable, '=', loop.from);
      }
      vary(0);
    } else if (statement.until !is null) {
      const start = newLabel;
      if (!statement.testsAfter) {
        jump(cycle);
      }
      place(start);
      performBody();
      place(cycle);
      branch(statement.until, start, false);
    } else if (statement.times !is null) {
      const start = newLabel, slot = newSlot;
      pushNumber(statement.times);
      emit(Opcode.storeSlot, slot);
      jump(cycle);
      place(start);
      performBody();
      place(cycle);
      emit(Opcode.countDown, slot, 0, start);
    } else {
      performBody();
      place(cycle);
    }
    place(done);
  }

  private void generateEvaluate(EvaluateStatement statement) {
    const done = newLabel;
    foreach (item; statement.branches) {
      const start = newLabel, nextBranch = newLabel;
      foreach (alternative; item.alternatives) {
        const next = newLabel;
        foreach (i, object; alternative) {
          matchItem(statement.subjects[i], object, next, statement);
        }
        jump(start);
        place(next);
      }
      jump(nextBranch);
      place(start);
      generateAll(item.statements);
      jump(done);
      place(nextBranch);
    }
    generateAll(statement.otherwise);
    place(done);
  }

  /// Continue at the label if the object of WHEN does not match.
  private void matchItem(EvaluateItem subject, EvaluateItem object, int label, Statement statement) {
    if (object.value is null && object.condition is null) {
      return;
    }
    auto expected = cast(ConstantCondition) subject.condition;
    if (expected !is null) {
      branch(object.condition, label, !expected.value);
    } else if (subject.condition !is null) {
      auto constant = cast(ConstantCondition) object.condition;
      if (constant is null) {
        error(statement, "A condition can only be compared with TRUE and FALSE");
        return;
      }
      branch(subject.condition, label, !constant.value);
    } else if (object.value is null) {
      // `EVALUATE condition-name WHEN TRUE`
      auto named = new NamedCondition;
      named.position = subject.value.position;
      named.operand = subject.value;
      if (cast(Reference) subject.value is null) {
        error(statement, "A value cannot be compared with TRUE and FALSE");
        return;
      }
      branch(named, label, !(cast(ConstantCondition) object.condition).value);
    } else if (object.last is null) {
      compare(object.isNegated ? Comparison.notEqual : Comparison.equal, subject.value, object.value, label, false);
    } else if (object.isNegated) {
      const matching = newLabel;
      compare(Comparison.less, subject.value, object.value, matching, true);
      compare(Comparison.lessEqual, subject.value, object.last, label, true);
      place(matching);
    } else {
      compare(Comparison.less, subject.value, object.value, label, true);
      compare(Comparison.greater, subject.value, object.last, label, true);
    }
  }

  private void generateExit(ExitStatement statement) {
    final switch (statement.kind) {
      case ExitKind.paragraph:
        jump(_paragraphEnd);
        break;
      case ExitKind.section:
        jump(_sectionEnd);
        break;
      case ExitKind.perform, ExitKind.performCycle:
        if (_loopEnds.length == 0) {
          error(statement, "EXIT PERFORM needs an inline PERFORM around it");
          return;
        }
        jump(statement.kind == ExitKind.perform ? _loopEnds[$ - 1] : _loopCycles[$ - 1]);
        break;
      case ExitKind.program:
        if (_program > 0) {
          emit(Opcode.leave);
        }
        break;
      case ExitKind.goback:
        emit(_program > 0 ? Opcode.leave : Opcode.end);
        break;
    }
  }

  private void generateGoTo(GoToStatement statement) {
    ProcedureSymbol target;
    if (statement.selector is null) {
      if (findProcedure(statement.targets[0], target)) {
        jump(target.entry);
      }
      return;
    }
    const slot = newSlot;
    pushNumber(statement.selector);
    emit(Opcode.storeSlot, slot);
    foreach (i, name; statement.targets) {
      if (findProcedure(name, target)) {
        emit(Opcode.loadSlot, slot);
        pushConstant(Decimal(i + 1));
        emit(Opcode.jumpNumbers, Comparison.equal, 0, target.entry);
      }
    }
  }

  private void generateAccept(AcceptStatement statement) {
    const failure = newLabel, done = newLabel;
    if (statement.source == SystemValue.none) {
      const place = pushPlace(statement.target);
      emit(Opcode.accept, place.isPart ? -1 : place.field, 0, statement.handlers.hasFailure ? failure : -1);
    } else {
      emit(Opcode.acceptSystem, statement.source);
      storeText(statement.target);
    }
    generateAll(statement.handlers.success);
    if (statement.handlers.hasFailure) {
      jump(done);
      place(failure);
      generateAll(statement.handlers.failure);
      place(done);
    }
  }

  private void generateCall(CallStatement statement) {
    int target = -1;
    foreach (i, unit; _units) {
      if (unit.name == statement.name) {
        target = cast(int) i;
      }
    }
    if (target < 0) {
      foreach (i, ref external; _result.externals) {
        if (external.name == statement.name) {
          generateExternalCall(statement, cast(int) i);
          return;
        }
      }
      error(statement, "The program '" ~ statement.name ~ "' does not exist in this source text");
      return;
    }
    if (statement.returning !is null) {
      error(statement, "Only D functions have a RETURNING. Pass the item with USING");
      return;
    }
    const count = _result.programs[target].parameters.length;
    if (count != statement.arguments.length) {
      error(statement, "The program '" ~ statement.name ~ "' needs " ~ count.to!string ~ " arguments instead of "
          ~ statement.arguments.length.to!string);
      return;
    }
    foreach (argument; statement.arguments) {
      auto reference = cast(Reference) argument.value;
      if (reference is null || argument.isCopied) {
        reference = temporaryOf(argument.value);
        if (reference is null) {
          return;
        }
      }
      pushPlace(reference);
      emit(Opcode.passPlace);
    }
    emit(Opcode.call, target);
    // Programs of the same source text always exist
    generateAll(statement.handlers.success);
  }

  private void generateExternalCall(CallStatement statement, int index) {
    const external = _result.externals[index];
    if (external.parameters.length != statement.arguments.length) {
      error(statement, "The D function " ~ external.toString ~ " needs " ~ external.parameters.length.to!string
          ~ " arguments instead of " ~ statement.arguments.length.to!string);
      return;
    }
    if (statement.returning !is null && !external.hasResult) {
      error(statement, "The D function " ~ external.toString ~ " has no result");
      return;
    }
    foreach (i, argument; statement.arguments) {
      pushArgument(argument.value, external.parameters[i].isText);
    }
    const failure = newLabel, done = newLabel;
    emit(Opcode.callExternal, index, 0, statement.handlers.hasFailure ? failure : -1);

    // The last value is on top of the stack
    foreach_reverse (i, argument; statement.arguments) {
      if (external.parameters[i].isWritten) {
        storeExternal(external.parameters[i].isText, argument.isCopied ? null : cast(Reference) argument.value);
      }
    }
    if (external.hasResult) {
      storeExternal(external.givesText, statement.returning);
    }
    generateAll(statement.handlers.success);
    if (statement.handlers.hasFailure) {
      jump(done);
      place(failure);
      generateAll(statement.handlers.failure);
      place(done);
    }
  }

  /// Pop a value of a D function into an item, or drop it if there is none.
  private void storeExternal(bool isText, Reference target) {
    if (target is null) {
      if (isText) {
        emit(Opcode.storeTextSlot, _result.textSlotCount++);
      } else {
        emit(Opcode.storeSlot, newSlot);
      }
      return;
    }
    const category = categoryOf(target);
    if (category == Category.invalid) {
      return;
    }
    if (!isText) {
      if (category == Category.number || (target.start is null
          && fieldAt(target.field).kind == FieldKind.numericEdited)) {
        storeNumber(target, false, true);
        return;
      }
      emit(Opcode.numberToText);
    }
    storeText(target);
  }

  private Reference temporaryOf(Expression value) {
    if (auto reference = cast(Reference) value) {
      if (resolve(reference) < 0) {
        return null;
      }
      return copyOf(reference, reference.start is null ? _layout.addCopy(reference.field)
        : _layout.addText(fieldAt(reference.field).length));
    }
    if (auto literal = cast(NumberLiteral) value) {
      auto result = new Reference;
      result.position = value.position;
      const digits = max(1, digitCount(literal.value.value), literal.value.scale);
      if (digits > 31) {
        error(value, "The number has too many digits");
        return null;
      }
      result.field = _layout.addNumber(digits, literal.value.scale,
        literal.value.isNegative ? SignKind.trailing : SignKind.none);
      pushNumber(value);
      storeNumber(result, false, true);
      return result;
    }
    if (auto literal = cast(TextLiteral) value) {
      return copyOf(literal, _layout.addText(max(1, cast(int) literal.text.toUTF32.length)));
    }
    error(value, "An argument has to be a data item or a literal");
    return null;
  }

  private void generateInspect(InspectStatement statement) {
    int markOf(InspectLimit limit) {
      if (limit.mark is null) {
        return 0;
      }
      pushText(limit.mark);
      return limit.isAfter ? 2 : 1;
    }

    void pushPhrases(InspectPhrase[] phrases) {
      foreach (phrase; phrases) {
        if (phrase.pattern !is null) {
          pushText(phrase.pattern);
        }
        if (phrase.replacement !is null) {
          pushText(phrase.replacement);
        }
        const mark = markOf(phrase.limit);
        emit(Opcode.inspectPhrase, phrase.kind, mark, phrase.replacement !is null);
      }
    }

    if (statement.from !is null) {
      pushText(statement.from);
      pushText(statement.to);
      const mark = markOf(statement.limit);
      pushPlace(statement.target);
      emit(Opcode.inspectConvert, 0, mark);
      return;
    }
    if (statement.tallying.length) {
      pushPhrases(statement.tallying);
      pushPlace(statement.target);
      emit(Opcode.inspectTally, cast(int) statement.tallying.length);
      foreach (phrase; statement.tallying) {
        pushNumber(phrase.counter);
        emit(Opcode.add);
        storeNumber(phrase.counter, false);
      }
    }
    if (statement.replacing.length) {
      pushPhrases(statement.replacing);
      pushPlace(statement.target);
      emit(Opcode.inspectReplace, cast(int) statement.replacing.length);
    }
  }

  private void generateSearch(SearchStatement statement) {
    const table = resolve(statement.table);
    if (table < 0) {
      return;
    }
    auto indexes = _scope.indexes.get(table, null);
    if (indexes.length == 0) {
      error(statement.table, "SEARCH needs a table with INDEXED BY");
      return;
    }
    auto index = withField(statement.table, indexes[0]);
    index.subscripts = null;
    Reference other;
    if (statement.varying !is null) {
      const field = resolve(statement.varying);
      if (indexes.canFind(field)) {
        index.field = field;
      } else {
        other = statement.varying;
      }
    }
    if (statement.isBinary) {
      generateBinarySearch(statement, table, index);
      return;
    }

    const loop = newLabel, atEnd = newLabel, done = newLabel;
    place(loop);
    pushNumber(index);
    emit(Opcode.tableSize, table);
    emit(Opcode.jumpNumbers, Comparison.greater, 0, atEnd);
    foreach (item; statement.branches) {
      const next = newLabel;
      branch(item.condition, next, false);
      generateAll(item.statements);
      jump(done);
      place(next);
    }
    auto one = literalOf(1, statement.position);
    assign(index, '+', one);
    if (other !is null) {
      assign(other, '+', one);
    }
    jump(loop);
    place(atEnd);
    generateAll(statement.atEnd);
    place(done);
  }

  private bool isInside(int field, int table) {
    while (field >= 0 && field != table) {
      field = fieldAt(field).parent;
    }
    return field >= 0;
  }

  private TableKey[] resolveKeys(KeyName[] names, int table) {
    TableKey[] keys;
    foreach (name; names) {
      const field = resolve(name.name);
      if (field < 0) {
        continue;
      }
      if (!isInside(field, table) || dimensionsOf(field).length != dimensionsOf(table).length) {
        error(name.name, "The key '" ~ name.name.name ~ "' has to be a single item of the table");
        continue;
      }
      keys ~= TableKey(field, fieldAt(field).offset - fieldAt(table).offset, name.isDescending);
    }
    return keys;
  }

  private static bool collectRelations(Condition condition, ref Relation[] relations) {
    if (auto junction = cast(Junction) condition) {
      return junction.isAnd && collectRelations(junction.left, relations)
        && collectRelations(junction.right, relations);
    }
    auto relation = cast(Relation) condition;
    relations ~= relation;
    return relation !is null && relation.comparison == Comparison.equal;
  }

  private void generateBinarySearch(SearchStatement statement, int table, Reference index) {
    const keys = resolveKeys(_scope.keys.get(table, null), table);
    Relation[] relations;
    if (keys.length == 0) {
      error(statement.table, "SEARCH ALL needs a table with ASCENDING or DESCENDING KEY");
      return;
    }
    if (!collectRelations(statement.branches[0].condition, relations)) {
      error(statement, "SEARCH ALL needs conditions such as KEY(INDEX) = VALUE, combined with AND");
      return;
    }

    const loop = newLabel, higher = newLabel, lower = newLabel, atEnd = newLabel, done = newLabel;
    const first = newSlot, last = newSlot;
    pushConstant(Decimal(1));
    emit(Opcode.storeSlot, first);
    emit(Opcode.tableSize, table);
    emit(Opcode.storeSlot, last);
    place(loop);
    emit(Opcode.loadSlot, first);
    emit(Opcode.loadSlot, last);
    emit(Opcode.jumpNumbers, Comparison.greater, 0, atEnd);
    emit(Opcode.loadSlot, first);
    emit(Opcode.loadSlot, last);
    emit(Opcode.add);
    pushConstant(Decimal(2));
    emit(Opcode.divide);
    emit(Opcode.truncate);
    storeNumber(index, false);

    // The order of the keys decides, not the order of the conditions
    size_t used;
    foreach (key; keys) {
      foreach (relation; relations) {
        auto left = cast(Reference) relation.left, right = cast(Reference) relation.right;
        const isLeft = left !is null && resolve(left) == key.field;
        if (!isLeft && (right is null || resolve(right) != key.field)) {
          continue;
        }
        used++;
        const next = newLabel;
        auto item = isLeft ? relation.left : relation.right;
        auto value = isLeft ? relation.right : relation.left;
        compare(Comparison.equal, item, value, next, true);
        compare(key.isDescending ? Comparison.greater : Comparison.less, item, value, higher, true);
        jump(lower);
        place(next);
        break;
      }
    }
    if (used != relations.length) {
      error(statement, "SEARCH ALL can only compare the keys of the table");
    }
    generateAll(statement.branches[0].statements);
    jump(done);

    void narrow(int label, int slot, Opcode opcode) {
      place(label);
      pushNumber(index);
      pushConstant(Decimal(1));
      emit(opcode);
      emit(Opcode.storeSlot, slot);
      jump(loop);
    }

    narrow(higher, first, Opcode.add);
    narrow(lower, last, Opcode.subtract);
    place(atEnd);
    generateAll(statement.atEnd);
    place(done);
  }

  private void generateSetCondition(SetConditionStatement statement) {
    foreach (target; statement.targets) {
      ConditionName condition;
      if (!findCondition(target, condition)) {
        error(target, "'" ~ target.name ~ "' is not a condition-name");
        continue;
      }
      if (!statement.value && condition.falseValue is null) {
        error(target, "'" ~ target.name ~ "' has no WHEN SET TO FALSE");
        continue;
      }
      auto item = withField(target, condition.field);
      item.name = fieldAt(condition.field).name;
      move(statement.value ? condition.values[0].first : condition.falseValue, item);
    }
  }

  private void generateSort(SortStatement statement) {
    const table = resolve(statement.table);
    if (table < 0) {
      return;
    }
    if (!fieldAt(table).occurs) {
      error(statement.table, "SORT needs a table");
      return;
    }
    const keys = resolveKeys(statement.keys.length ? statement.keys : _scope.keys.get(table, null), table);
    if (keys.length == 0) {
      error(statement, "SORT needs a key");
      return;
    }
    pushPlace(statement.table, true);
    _result.sorts ~= SortInfo(table, keys.dup);
    emit(Opcode.sort, cast(int) _result.sorts.length - 1);
  }

  private void pushPointer(Reference pointer) {
    if (pointer is null) {
      pushConstant(Decimal(1));
    } else {
      pushNumber(pointer);
    }
  }

  private void generateString(StringStatement statement) {
    pushPointer(statement.pointer);
    pushPlace(statement.target);
    emit(Opcode.stringStart);
    foreach (part; statement.parts) {
      pushText(part.value);
      if (part.delimiter !is null) {
        pushText(part.delimiter);
      }
      emit(Opcode.stringAppend, part.delimiter !is null);
    }
    emit(Opcode.stringEnd, statement.pointer !is null);
    if (statement.pointer !is null) {
      storeNumber(statement.pointer, false, true);
    }
    generateHandlers(statement.handlers);
  }

  private void generateUnstring(UnstringStatement statement) {
    pushText(statement.source);
    pushPointer(statement.pointer);
    emit(Opcode.unstringStart);
    foreach (delimiter; statement.delimiters) {
      pushText(delimiter.text);
      emit(Opcode.unstringDelimiter, delimiter.isAll);
    }
    const done = newLabel;
    foreach (target; statement.targets) {
      const field = resolve(target.target);
      if (field < 0) {
        continue;
      }
      emit(Opcode.unstringNext, fieldAt(field).digits ? fieldAt(field).digits : fieldAt(field).length, 0, done);
      storeText(target.target);
      if (target.delimiter !is null) {
        emit(Opcode.unstringDelimited);
        storeText(target.delimiter);
      }
      if (target.count !is null) {
        emit(Opcode.unstringCount);
        storeNumber(target.count, false, true);
      }
    }
    place(done);
    if (statement.tally !is null) {
      pushNumber(statement.tally);
      emit(Opcode.unstringTally);
      emit(Opcode.add);
      storeNumber(statement.tally, false, true);
    }
    emit(Opcode.unstringEnd, statement.pointer !is null);
    if (statement.pointer !is null) {
      storeNumber(statement.pointer, false, true);
    }
    generateHandlers(statement.handlers);
  }
}
