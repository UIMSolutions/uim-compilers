module uim.compilers.java.domain.services.codegenerator;

import std.algorithm : max;
import std.conv : to;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.analyzer;
import arithmetic = uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.arithmetic;
import uim.compilers.java.domain.services.classtable;
import uim.compilers.java.domain.services.typesystem;
import uim.compilers.java.domain.types;

@safe:

/// Jump target that may be placed after the jumps to it.
private final class Label {
  int address = -1;
  int[] references;
}

/// Statement that code can leave with a jump, or a finally block that runs when it does.
private struct Region {
  Object key;           /// Statement or switch expression, null for finally blocks
  Label exit;
  Label repeat;
  FinallyBlock finally_;
}

/// The code of a finally block exists once. A selector tells it where to continue.
private final class FinallyBlock {
  enum completed = 0;
  enum failed = -1;

  Label start;
  int selector;
  int exception;
  size_t[] targets;                 /// Region below which the jump continues
  void delegate() @safe[] actions;  /// Remaining part of the jump
}

/// Translates an analyzed program into bytecode.
struct CodeGenerator {
  private AnalyzedProgram _program;
  private ClassTable _table;
  private TypeSystem _types;
  private Bytecode _result;
  private MethodSymbol[] _methods;     /// Symbol of every method number, null for generated ones
  private int[ClassSymbol] _instanceInitializers;
  private int[wstring] _textNumbers;
  private int[string] _arrayClasses;
  private int[LambdaHolder] _lambdaClasses;
  private byte[MethodSymbol] _emptyConstructors;
  private int _nameField, _ordinalField;

  // Current method
  private Code _code;
  private Holder _holder;
  private int _depth;
  private int _localCount;
  private uint _line;
  private Region[] _regions;
  private int _returnSlot;
  private Type _returnType;
  private Value[] _constants;

  this(AnalyzedProgram program, ClassTable table) {
    _program = program;
    _table = table;
    _types = table.types;
  }

  Bytecode generate() {
    foreach (symbol; _program.classes) {
      classNumber(symbol);
    }
    foreach (lambda; _program.lambdas) {
      addLambdaClass(lambda);
    }
    auto enumClass = _table.library("Enum");
    _table.completeMembers(enumClass);
    layOut(enumClass);
    _nameField = enumClass.fields["name"].slot;
    _ordinalField = enumClass.fields["ordinal"].slot;

    foreach (method; _program.methods) {
      methodNumber(method);
    }
    foreach (symbol; _program.classes) {
      declareInitializers(symbol);
    }
    foreach (symbol; _program.classes) {
      generateInitializers(symbol);
    }
    foreach (method; _program.methods) {
      generateMethod(method);
    }
    foreach (lambda; _program.lambdas) {
      generateLambda(lambda);
    }
    foreach (code; _result.methods) {
      assert(code.instructions.length || code.native.length, "No code for " ~ code.name);
    }
    fillDispatchTables();
    foreach (name; machineClasses) {
      _result.classNumbers[name] = classNumber(_table.library(name));
    }
    foreach (symbol; _program.classes) {
      if (symbol.isLibrary && symbol.name == "DException") {
        _result.classNumbers[symbol.name] = classNumber(symbol);
      }
    }
    foreach (method; _program.virtualCalls) {
      _result.selectors ~= method.owner.name ~ "." ~ method.signature;
    }
    // Native methods create these arrays
    classNumber(Type.arrayOf(charType));
    classNumber(Type.arrayOf(Type.of(_table.library("String"))));
    _result.main = methodNumber(_program.main);
    _result.describe = _program.describe.selector;
    return _result;
  }

  // Classes

  private int classNumber(ClassSymbol symbol) {
    if (symbol.index >= 0) {
      return symbol.index;
    }
    _table.completeHeader(symbol);
    int[] bases;
    if (symbol.superclass !is null) {
      bases ~= classNumber(symbol.superclass.symbol);
    } else if (symbol.isInterface) {
      bases ~= classNumber(_table.library("Object"));
    }
    foreach (base; symbol.interfaces) {
      bases ~= classNumber(base.symbol);
    }
    auto result = addClass(symbol.name, symbol.qualifiedName, bases);
    symbol.index = result.index;
    result.isInterface = symbol.isInterface;
    result.isLibrary = symbol.isLibrary;
    result.isTextBuilder = symbol.isLibrary && symbol.name == "StringBuilder";
    result.isForeign = symbol.isLibrary && symbol.superclass !is null && symbol.superclass.symbol.isLibrary
      && symbol.superclass.symbol.name == "DObject";
    result.isThrowable = symbol.isSubclassOf(_table.library("Throwable"));
    if (symbol.isUsed) {
      result.fieldCount = layOut(symbol);
    }
    return symbol.index;
  }

  private RuntimeClass addClass(string name, string qualifiedName, int[] bases) {
    auto result = new RuntimeClass;
    result.index = cast(int) _result.classes.length;
    result.name = name;
    result.qualifiedName = qualifiedName;
    result.superclass = bases.length ? bases[0] : -1;
    result.ancestors.length = result.index / (size_t.sizeof * 8) + 1;
    foreach (base; bases) {
      foreach (i, word; _result.classes[base].ancestors) {
        result.ancestors[i] |= word;
      }
    }
    result.ancestors[$ - 1] |= cast(size_t) 1 << (result.index % (size_t.sizeof * 8));
    _result.classes ~= result;
    return result;
  }

  /// Assign field numbers. Returns the number of fields including the inherited ones.
  private int layOut(ClassSymbol symbol) {
    if (symbol.fieldCount >= 0) {
      return symbol.fieldCount;
    }
    int count = symbol.superclass is null ? 0 : layOut(symbol.superclass.symbol);
    foreach (field; symbol.fieldList) {
      field.slot = field.isStatic ? _result.staticCount++ : count++;
    }
    symbol.fieldCount = addHiddenFields(symbol, count);
    return symbol.fieldCount;
  }

  private static int addHiddenFields(Holder holder, int count) {
    if (holder.outer !is null) {
      holder.outerField = count++;
    }
    foreach (_; holder.captures) {
      holder.captureFields ~= count++;
    }
    return count;
  }

  private void addLambdaClass(LambdaExpression lambda) {
    auto symbol = lambda.type.symbol;
    auto result = addClass("$Lambda", lambda.context.owner.qualifiedName ~ "$$Lambda",
      [classNumber(_table.library("Object")), classNumber(symbol)]);
    result.fieldCount = addHiddenFields(lambda.holder, 0);
    _lambdaClasses[lambda.holder] = result.index;
  }

  /// Number of the runtime class for a type.
  private int classNumber(Type type) {
    type = _types.erasure(type);
    if (type.isClass) {
      return classNumber(type.symbol);
    }
    assert(type.isArray);
    const element = type.element.isPrimitive ? -1 : classNumber(type.element);
    const kind = type.element.isPrimitive ? type.element.kind : type.element.isArray ? TypeKind.array : TypeKind.class_;
    const key = kind.to!string ~ element.to!string;
    if (auto known = key in _arrayClasses) {
      return *known;
    }
    const prefix = type.element.isPrimitive ? null : _result.classes[element].qualifiedName;
    string name;
    switch (kind) with (TypeKind) {
      case boolean: name = "[Z"; break;
      case byte_: name = "[B"; break;
      case short_: name = "[S"; break;
      case char_: name = "[C"; break;
      case int_: name = "[I"; break;
      case long_: name = "[J"; break;
      case float_: name = "[F"; break;
      case double_: name = "[D"; break;
      case array: name = "[" ~ prefix; break;
      default: name = "[L" ~ prefix ~ ";";
    }
    auto result = addClass(type.toString, name, [classNumber(_table.library("Object"))]);
    result.elementKind = kind;
    result.element = element;
    result.isLibrary = true;
    return _arrayClasses[key] = result.index;
  }

  private void fillDispatchTables() {
    const object = classNumber(_table.library("Object"));
    foreach (symbol; _program.classes) {
      if (symbol.isInterface) {
        continue;
      }
      auto target = _result.classes[symbol.index];
      foreach (method; _program.virtualCalls) {
        if (!symbol.isSubclassOf(method.owner)) {
          continue;
        }
        if (auto found = Analyzer.implementation(_table, symbol, method)) {
          target.implementations[method.selector] = methodNumber(found);
        }
      }
    }
    foreach (item; _result.classes) {
      if (item.isArray) {
        item.implementations = _result.classes[object].implementations;
      }
    }

    int[int][ClassSymbol] shared_;
    foreach (lambda; _program.lambdas) {
      auto symbol = lambda.type.symbol;
      if (symbol !in shared_) {
        int[int] found;
        foreach (method; _program.virtualCalls) {
          if (!symbol.isSubclassOf(method.owner) && !(method.owner.isLibrary && method.owner.name == "Object")) {
            continue;
          }
          auto implementation = method.isAbstract && !TypeSystem.isObjectMethod(method)
            ? _table.implementationOf(symbol, method) : Analyzer.implementation(_table, symbol, method);
          found[method.selector] = implementation is null ? -1 : methodNumber(implementation);
        }
        shared_[symbol] = found;
      }
      auto target = _result.classes[_lambdaClasses[lambda.holder]];
      foreach (selector, number; shared_[symbol]) {
        target.implementations[selector] = number < 0 ? target.initializer : number;
      }
      target.initializer = -1;
    }
  }

  // Methods

  private int methodNumber(MethodSymbol method) {
    if (method.codeIndex < 0) {
      method.codeIndex = addMethod(method.owner.name ~ "." ~ (method.isConstructor ? "<init>" : method.name),
        cast(int) method.parameterTypes.length + (method.isStatic ? 0 : 1), !method.returnType.isVoid,
        method.owner.isLibrary, method.owner);
    }
    return method.codeIndex;
  }

  private int addMethod(string name, int parameterCount, bool returnsValue, bool isLibrary, ClassSymbol owner) {
    auto code = new Code;
    code.name = name;
    code.parameterCount = parameterCount;
    code.returnsValue = returnsValue;
    code.isLibrary = isLibrary;
    code.classIndex = classNumber(owner);
    _result.methods ~= code;
    return cast(int) _result.methods.length - 1;
  }

  private void begin(int number, Holder holder, Type returnType) {
    _code = _result.methods[number];
    _holder = holder;
    _depth = 0;
    _localCount = _code.parameterCount;
    _code.localCount = _localCount;
    _regions = null;
    _returnSlot = -1;
    _returnType = returnType;
    _constants = null;
  }

  private void end() {
    // Also ends methods whose last statement is an endless loop
    if (_returnType.isVoid) {
      emit(Opcode.return_);
    } else {
      emit(Opcode.pushInteger, 0);
      emit(Opcode.throw_);
    }
    _code.constants = _constants;
  }

  private void generateMethod(MethodSymbol method) {
    auto declaration = method.declaration;
    if (method.modifiers & Modifier.native_) {
      _result.methods[method.codeIndex].native = method.owner.name ~ "." ~ method.name;
      return;
    }
    begin(method.codeIndex, method.isStatic ? null : method.owner, method.returnType);
    _line = declaration is null ? method.owner.declaration.position.line : declaration.position.line;
    if (declaration is null) {
      emitImplicitConstructor(method.owner);
      end();
      return;
    }
    const first = method.isStatic ? 0 : 1;
    foreach (i, local; declaration.locals) {
      local.slot = first + cast(int) i;
      emitParameterCheck(method, i, local);
    }
    auto statements = declaration.body_.statements;
    if (method.isConstructor) {
      auto call = Analyzer.startsWithConstructorCall(declaration.body_)
        ? cast(CallExpression) (cast(ExpressionStatement) statements[0]).expression : null;
      if (call is null) {
        emitImplicitConstructor(method.owner);
      } else {
        at(call.position);
        emitCall(call, true);
        if (call.name == "super") {
          emitInstanceInitializer(method.owner);
        }
        statements = statements[1 .. $];
      }
    }
    foreach (statement; statements) {
      emitStatement(statement);
    }
    at(declaration.body_.end);
    end();
  }

  /// A method that overrides a generic one can be called with arguments of a wrong type.
  private void emitParameterCheck(MethodSymbol method, size_t index, LocalSymbol local) {
    auto type = _types.erasure(method.parameterTypes[index]);
    if (type.isPrimitive || type.isObject || method.isDirect || !hasGenericBase(method.owner, method, index, type)) {
      return;
    }
    emit(Opcode.loadLocal, local.slot);
    emit(Opcode.checkCast, classNumber(type));
    emit(Opcode.pop);
  }

  private bool hasGenericBase(ClassSymbol symbol, MethodSymbol method, size_t index, Type type) {
    bool check(ClassSymbol base) {
      foreach (other; base.methods.get(method.name, null)) {
        if (other.parameterTypes.length == method.parameterTypes.length
            && !_types.isSame(_types.erasure(other.parameterTypes[index]), type) && _table.overrides(method, other)) {
          return true;
        }
      }
      return hasGenericBase(base, method, index, type);
    }

    if (symbol.superclass !is null && check(symbol.superclass.symbol)) {
      return true;
    }
    foreach (base; symbol.interfaces) {
      if (check(base.symbol)) {
        return true;
      }
    }
    return false;
  }

  private void emitImplicitConstructor(ClassSymbol symbol) {
    if (symbol.superclass !is null) {
      foreach (constructor; symbol.superclass.symbol.constructors) {
        if (constructor.parameterTypes.length == 0 && !isEmptyConstructor(constructor)) {
          emit(Opcode.loadLocal, 0);
          emitInvoke(Opcode.invokeSpecial, methodNumber(constructor), 0, 1, false);
        }
      }
    }
    emitInstanceInitializer(symbol);
  }

  private void emitInstanceInitializer(ClassSymbol symbol) {
    if (auto number = symbol in _instanceInitializers) {
      emit(Opcode.loadLocal, 0);
      emitInvoke(Opcode.invokeSpecial, *number, 0, 1, false);
    }
  }

  /// Calls of constructors without any effect are left out.
  private bool isEmptyConstructor(MethodSymbol constructor) {
    if (auto known = constructor in _emptyConstructors) {
      return *known != 0;
    }
    auto owner = constructor.owner;
    bool result = (constructor.declaration is null || constructor.declaration.body_.statements.length == 0)
      && !hasInitializer(owner, false);
    if (result && owner.superclass !is null) {
      bool hasEmptyBase;
      foreach (base; owner.superclass.symbol.constructors) {
        hasEmptyBase |= base.parameterTypes.length == 0 && isEmptyConstructor(base);
      }
      result = hasEmptyBase;
    }
    _emptyConstructors[constructor] = result;
    return result;
  }

  private static bool hasInitializer(ClassSymbol symbol, bool isStatic) {
    foreach (member; symbol.declaration.members) {
      if (isInitializer(symbol, member, isStatic)) {
        return true;
      }
    }
    return false;
  }

  private static bool isInitializer(ClassSymbol symbol, Member member, bool isStatic) {
    const matches = isStatic == ((member.modifiers & Modifier.static_) != 0 || symbol.isInterface);
    if (!matches) {
      return false;
    }
    if (auto field = cast(FieldDeclaration) member) {
      // Constants are part of the code that uses them
      return field.initializer !is null && field.symbol !is null && !(isStatic && field.symbol.constant.isDefined);
    }
    return cast(InitializerDeclaration) member !is null;
  }

  private void declareInitializers(ClassSymbol symbol) {
    foreach (isStatic; [true, false]) {
      if (!hasInitializer(symbol, isStatic)) {
        continue;
      }
      const number = addMethod(symbol.name ~ (isStatic ? ".<static>" : ".<fields>"), isStatic ? 0 : 1, false,
        symbol.isLibrary, symbol);
      if (isStatic) {
        _result.classes[symbol.index].initializer = number;
      } else {
        _instanceInitializers[symbol] = number;
      }
    }
  }

  private void generateInitializers(ClassSymbol symbol) {
    foreach (isStatic; [true, false]) {
      if (!hasInitializer(symbol, isStatic)) {
        continue;
      }
      begin(isStatic ? _result.classes[symbol.index].initializer : _instanceInitializers[symbol], isStatic ? null : symbol,
        voidType);
      foreach (member; symbol.declaration.members) {
        if (!isInitializer(symbol, member, isStatic)) {
          continue;
        }
        at(member.position);
        if (auto field = cast(FieldDeclaration) member) {
          if (!isStatic) {
            emit(Opcode.loadLocal, 0);
          }
          emitAs(field.initializer, field.symbol.type);
          emitStoreField(field.symbol);
        } else {
          emitStatement((cast(InitializerDeclaration) member).body_);
        }
      }
      end();
    }
  }

  private void generateLambda(LambdaExpression lambda) {
    const number = addMethod(lambda.context.owner.name ~ ".<lambda>", cast(int) lambda.parameters.length + 1,
      !lambda.returnType.isVoid, lambda.context.owner.isLibrary, lambda.context.owner);
    // Kept there until the dispatch tables are filled
    _result.classes[_lambdaClasses[lambda.holder]].initializer = number;
    begin(number, lambda.holder, lambda.returnType);
    at(lambda.position);
    foreach (i, local; lambda.locals) {
      local.slot = cast(int) i + 1;
      auto type = _types.erasure(local.type);
      if (type.isReference && !type.isObject && !_types.isSame(type, _types.erasure(lambda.implemented.parameterTypes[i]))) {
        emit(Opcode.loadLocal, local.slot);
        emit(Opcode.checkCast, classNumber(type));
        emit(Opcode.pop);
      }
    }
    if (lambda.expression !is null) {
      if (lambda.returnType.isVoid) {
        emitDiscarded(lambda.expression);
        emit(Opcode.return_);
      } else {
        emitAs(lambda.expression, lambda.returnType);
        emit(Opcode.returnValue);
      }
      _code.constants = _constants;
    } else {
      emitStatement(lambda.block);
      end();
    }
  }

  // Instructions

  private void at(Position position) {
    _line = position.line;
  }

  private void emit(Opcode opcode, int a = 0, int b = 0) {
    assert(a >= 0 || (opcode != Opcode.loadField && opcode != Opcode.storeField && opcode != Opcode.loadLocal), "Missing slot");
    _code.instructions ~= Instruction(opcode, a, b);
    _code.lines ~= _line;
    changeDepth(effectOf(opcode, a, b));
  }

  private void changeDepth(int change) {
    _depth += change;
    assert(_depth >= 0, "The operand stack is empty");
    _code.stackSize = max(_code.stackSize, _depth);
  }

  /// Change of the stack size by an instruction. Calls are handled separately.
  private static int effectOf(Opcode opcode, int a, int b) {
    final switch (opcode) with (Opcode) {
      case pushConstant, pushInteger, pushText, duplicate, duplicateBelow, duplicateBelowTwo, loadLocal, loadStatic,
          newObject, classLiteral:
        return 1;
      case duplicatePair: return 2;
      case swap, incrementLocal, loadField, arrayLength, cloneArray, negateInt, negateLong, negateDouble, not, toByte,
          toShort, toChar, toInt, longToFloat, longToDouble, doubleToFloat, doubleToInt, doubleToLong, toText, jump, box,
          unbox, checkCast, instanceOf, return_, checkNull, invokeStatic, invokeSpecial, invokeVirtual:
        return 0;
      case pop, storeLocal, storeStatic, loadElement, addInt, subtractInt, multiplyInt, divideInt, remainderInt,
          shiftLeftInt, shiftRightInt, shiftRightUnsignedInt, addLong, subtractLong, multiplyLong, divideLong,
          remainderLong, shiftLeftLong, shiftRightLong, shiftRightUnsignedLong, and, or, xor, addDouble,
          subtractDouble, multiplyDouble, divideDouble, remainderDouble, compareInteger, compareDouble,
          compareReference, jumpIfFalse, jumpIfTrue, switchInteger, switchText, returnValue, throw_:
        return -1;
      case storeField, jumpInteger, jumpIntegerIf, jumpDouble, jumpDoubleIf, jumpReference, jumpReferenceIf:
        return -2;
      case storeElement, storeReference: return -3;
      case newArray, buildArray: return 1 - b;
      case concatenate: return 1 - a;
    }
  }

  private void emitInvoke(Opcode opcode, int a, int b, int popped, bool returnsValue) {
    emit(opcode, a, b);
    changeDepth((returnsValue ? 1 : 0) - popped);
  }

  private void emitJump(Opcode opcode, Label label, int b = 0) {
    if (label.address < 0) {
      label.references ~= cast(int) _code.instructions.length;
    }
    emit(opcode, label.address, b);
  }

  private void place(Label label) {
    label.address = cast(int) _code.instructions.length;
    foreach (reference; label.references) {
      _code.instructions[reference].a = label.address;
    }
    label.references = null;
  }

  private int addLocal() {
    const slot = _localCount++;
    _code.localCount = max(_code.localCount, _localCount);
    return slot;
  }

  private void declare(LocalSymbol local) {
    local.slot = addLocal();
  }

  private int textNumber(wstring text) {
    if (auto known = text in _textNumbers) {
      return *known;
    }
    const number = cast(int) _result.texts.length;
    _result.texts ~= text;
    return _textNumbers[text] = number;
  }

  private void emitConstant(Constant constant) {
    if (constant.isText) {
      emit(Opcode.pushText, textNumber(constant.text));
    } else if (constant.isFloating) {
      addConstant(Value.of(constant.floating));
    } else if (constant.integer == cast(int) constant.integer) {
      emit(Opcode.pushInteger, cast(int) constant.integer);
    } else {
      addConstant(Value.of(constant.integer));
    }
  }

  private void addConstant(Value value) {
    foreach (i, known; _constants) {
      if (known.integer == value.integer) {
        emit(Opcode.pushConstant, cast(int) i);
        return;
      }
      if (i == 50) {
        break; // Searching long lists takes more time than it saves memory
      }
    }
    _constants ~= value;
    emit(Opcode.pushConstant, cast(int) _constants.length - 1);
  }

  // Statements

  private void emitStatement(Statement statement) {
    at(statement.position);
    if (auto expression = cast(ExpressionStatement) statement) {
      emitDiscarded(expression.expression);
    } else if (auto block = cast(BlockStatement) statement) {
      const count = _localCount;
      foreach (item; block.statements) {
        emitStatement(item);
      }
      _localCount = count;
    } else if (auto variable = cast(VariableStatement) statement) {
      declare(variable.local);
      if (variable.initializer !is null) {
        emitAs(variable.initializer, variable.local.type);
        emit(Opcode.storeLocal, variable.local.slot);
      }
    } else if (auto conditional = cast(IfStatement) statement) {
      auto otherwise = new Label;
      emitCondition(conditional.condition, otherwise, false);
      emitScoped(conditional.whenTrue);
      if (conditional.whenFalse is null) {
        place(otherwise);
      } else {
        auto end = new Label;
        emitJump(Opcode.jump, end);
        place(otherwise);
        emitScoped(conditional.whenFalse);
        place(end);
      }
    } else if (auto loop = cast(WhileStatement) statement) {
      auto start = new Label;
      auto region = enterRegion(loop);
      if (!loop.isDoWhile && !loop.condition.constant.isTrue) {
        emitJump(Opcode.jump, region.repeat);
      }
      place(start);
      emitScoped(loop.body_);
      // The condition at the end saves one jump per iteration
      place(region.repeat);
      at(loop.condition.position);
      emitCondition(loop.condition, start, true);
      leaveRegion(region);
    } else if (auto loop = cast(ForStatement) statement) {
      emitFor(loop);
    } else if (auto loop = cast(ForEachStatement) statement) {
      emitForEach(loop);
    } else if (auto result = cast(ReturnStatement) statement) {
      emitReturn(result);
    } else if (auto jump = cast(JumpStatement) statement) {
      foreach_reverse (i, region; _regions) {
        if (region.key is jump.target) {
          auto label = jump.isContinue ? region.repeat : region.exit;
          leave(i, () { emitJump(Opcode.jump, label); });
          break;
        }
      }
    } else if (auto result = cast(YieldStatement) statement) {
      emitAs(result.value, result.target.type);
      emitYield(result.target);
    } else if (auto labeled = cast(LabeledStatement) statement) {
      auto region = enterRegion(labeled);
      emitStatement(labeled.body_);
      leaveRegion(region);
    } else if (auto raise = cast(ThrowStatement) statement) {
      emitExpression(raise.value);
      at(raise.position);
      emit(Opcode.throw_);
    } else if (auto guarded = cast(TryStatement) statement) {
      emitTry(guarded);
    } else if (auto choice = cast(SwitchStatement) statement) {
      emitSwitch(choice.body_, choice);
    } else if (auto guarded = cast(SynchronizedStatement) statement) {
      emitExpression(guarded.lock);
      emit(Opcode.checkNull);
      emit(Opcode.pop);
      emitStatement(guarded.body_);
    }
    // Local classes are generated on their own, and assertions are disabled like in Java by default
  }

  /// Statement whose variables end with it.
  private void emitScoped(Statement statement) {
    const count = _localCount;
    emitStatement(statement);
    _localCount = count;
  }

  private Region enterRegion(Object key) {
    auto region = Region(key, new Label, new Label);
    _regions ~= region;
    return region;
  }

  private void leaveRegion(Region region) {
    _regions.length--;
    place(region.exit);
  }

  /// Run the finally blocks above a region, then the action.
  private void leave(size_t target, void delegate() @safe action) {
    foreach_reverse (i; target .. _regions.length) {
      if (auto block = _regions[i].finally_) {
        block.targets ~= target;
        block.actions ~= action;
        emit(Opcode.pushInteger, cast(int) block.actions.length);
        emit(Opcode.storeLocal, block.selector);
        emitJump(Opcode.jump, block.start);
        return;
      }
    }
    action();
  }

  private void emitFor(ForStatement loop) {
    const count = _localCount;
    foreach (item; loop.initializers) {
      emitStatement(item);
    }
    auto start = new Label;
    auto test = new Label;
    auto region = enterRegion(loop);
    const isEndless = loop.condition is null || loop.condition.constant.isTrue;
    if (!isEndless) {
      emitJump(Opcode.jump, test);
    }
    place(start);
    emitScoped(loop.body_);
    place(region.repeat);
    foreach (update; loop.updates) {
      at(update.position);
      emitDiscarded(update);
    }
    place(test);
    if (isEndless) {
      emitJump(Opcode.jump, start);
    } else {
      at(loop.condition.position);
      emitCondition(loop.condition, start, true);
    }
    leaveRegion(region);
    _localCount = count;
  }

  private void emitForEach(ForEachStatement loop) {
    const count = _localCount;
    const source = addLocal();
    const index = loop.iterator is null ? addLocal() : -1;
    declare(loop.local);
    emitExpression(loop.iterable);
    at(loop.position);
    if (loop.iterator !is null) {
      emitInvoke(Opcode.invokeVirtual, loop.iterator.selector, 0, 1, true);
    } else {
      emit(Opcode.checkNull);
      emit(Opcode.pushInteger, 0);
      emit(Opcode.storeLocal, index);
    }
    emit(Opcode.storeLocal, source);

    auto start = new Label;
    auto region = enterRegion(loop);
    emitJump(Opcode.jump, region.repeat);
    place(start);
    emit(Opcode.loadLocal, source);
    if (loop.iterator !is null) {
      emitInvoke(Opcode.invokeVirtual, loop.next.selector, 0, 1, true);
      emitCheckedCast(_types.object, loop.elementType);
    } else {
      emit(Opcode.loadLocal, index);
      emit(Opcode.loadElement);
      emit(Opcode.incrementLocal, index, 1);
    }
    coerce(loop.elementType, loop.local.type);
    emit(Opcode.storeLocal, loop.local.slot);
    emitScoped(loop.body_);
    place(region.repeat);
    at(loop.position);
    if (loop.iterator !is null) {
      emit(Opcode.loadLocal, source);
      emitInvoke(Opcode.invokeVirtual, loop.hasNext.selector, 0, 1, true);
      emitJump(Opcode.jumpIfTrue, start);
    } else {
      emit(Opcode.loadLocal, index);
      emit(Opcode.loadLocal, source);
      emit(Opcode.arrayLength);
      emitJump(Opcode.jumpIntegerIf, start, Comparison.less);
    }
    leaveRegion(region);
    _localCount = count;
  }

  private void emitReturn(ReturnStatement statement) {
    if (statement.value is null || _returnType.isVoid) {
      leave(0, () { emit(Opcode.return_); });
      return;
    }
    emitAs(statement.value, _returnType);
    bool hasFinally;
    foreach (region; _regions) {
      hasFinally |= region.finally_ !is null;
    }
    if (!hasFinally) {
      emit(Opcode.returnValue);
      return;
    }
    if (_returnSlot < 0) {
      // Never reused, because finally blocks of any depth need it
      _returnSlot = _code.localCount++;
      _localCount = max(_localCount, _returnSlot + 1);
    }
    emit(Opcode.storeLocal, _returnSlot);
    leave(0, () {
      emit(Opcode.loadLocal, _returnSlot);
      emit(Opcode.returnValue);
    });
  }

  private void addHandler(int start, int end, int type, int depth) {
    if (end > start) {
      _code.handlers ~= Handler(start, end, cast(int) _code.instructions.length, type, depth);
    }
  }

  private int address() const {
    return cast(int) _code.instructions.length;
  }

  private void emitTry(TryStatement statement) {
    if (statement.finally_ is null) {
      emitCatches(statement);
    } else {
      emitGuarded({ emitCatches(statement); }, (FinallyBlock block) { emitStatement(statement.finally_); });
    }
  }

  private void emitCatches(TryStatement statement) {
    const count = _localCount;
    const start = address;
    emitResources(statement, 0);
    if (statement.catches.length == 0) {
      _localCount = count;
      return;
    }
    const stop = address;
    auto end = new Label;
    emitJump(Opcode.jump, end);
    const depth = _depth;
    foreach (clause; statement.catches) {
      _localCount = count;
      foreach (type; clause.types) {
        addHandler(start, stop, classNumber(type), depth);
      }
      _depth = depth;
      changeDepth(1);
      at(clause.position);
      declare(clause.local);
      emit(Opcode.storeLocal, clause.local.slot);
      emitStatement(clause.body_);
      emitJump(Opcode.jump, end);
    }
    place(end);
    _localCount = count;
  }

  /// Every resource is closed like by a finally block around the remaining ones.
  private void emitResources(TryStatement statement, size_t index) {
    if (index == statement.resources.length) {
      emitStatement(statement.body_);
      return;
    }
    auto resource = statement.resources[index];
    int slot;
    at(resource.position);
    if (auto variable = cast(VariableStatement) resource) {
      emitStatement(variable);
      slot = variable.local.slot;
    } else {
      emitExpression((cast(ExpressionStatement) resource).expression);
      slot = addLocal();
      emit(Opcode.storeLocal, slot);
    }
    emitGuarded({ emitResources(statement, index + 1); }, (FinallyBlock block) {
      void close() {
        emit(Opcode.loadLocal, slot);
        emitInvoke(Opcode.invokeVirtual, statement.close.selector, 0, 1, false);
      }

      auto end = new Label;
      auto normal = new Label;
      at(resource.position);
      emit(Opcode.loadLocal, slot);
      emit(Opcode.pushInteger, 0);
      emitJump(Opcode.jumpReferenceIf, end, Comparison.equal);
      emit(Opcode.loadLocal, block.selector);
      emit(Opcode.pushInteger, FinallyBlock.failed);
      emitJump(Opcode.jumpInteger, normal, Comparison.equal);
      // The first exception is more important than one from close()
      const start = address;
      close();
      const stop = address;
      emitJump(Opcode.jump, end);
      addHandler(start, stop, -1, _depth);
      changeDepth(1);
      emit(Opcode.pop);
      emitJump(Opcode.jump, end);
      place(normal);
      close();
      place(end);
    });
  }

  /// Emit code whose every exit passes through a finalizer.
  private void emitGuarded(scope void delegate() @safe body_, scope void delegate(FinallyBlock) @safe finalizer) {
    auto block = new FinallyBlock;
    block.start = new Label;
    block.selector = addLocal();
    block.exception = addLocal();
    const count = _localCount;
    const depth = _depth;
    Region region;
    region.finally_ = block;
    _regions ~= region;
    const start = address;
    body_();
    emit(Opcode.pushInteger, FinallyBlock.completed);
    emit(Opcode.storeLocal, block.selector);
    emitJump(Opcode.jump, block.start);
    const stop = address;
    _regions.length--;
    _localCount = max(count, _returnSlot + 1);

    addHandler(start, stop, -1, depth);
    _depth = depth;
    changeDepth(1);
    emit(Opcode.storeLocal, block.exception);
    emit(Opcode.pushInteger, FinallyBlock.failed);
    emit(Opcode.storeLocal, block.selector);
    place(block.start);
    finalizer(block);

    // Continue with whatever has led to the finalizer
    auto end = new Label;
    auto failure = new Label;
    auto table = new SwitchTable;
    const number = cast(int) _result.tables.length;
    _result.tables ~= table;
    emit(Opcode.loadLocal, block.selector);
    emit(Opcode.switchInteger, number);
    table.integers[FinallyBlock.failed] = address;
    emit(Opcode.loadLocal, block.exception);
    emit(Opcode.throw_);
    foreach (i, action; block.actions) {
      table.integers[i + 1] = address;
      _depth = depth;
      leave(block.targets[i], action);
    }
    _depth = depth;
    table.otherwise = address;
  }

  // Switch

  private void emitSwitch(SwitchBody body_, Object key) {
    const count = _localCount;
    auto type = body_.subject.type;
    if (body_.isExpression) {
      _resultSlots[body_] = addLocal();
    }
    auto region = enterRegion(key);
    auto labels = new Label[body_.cases.length];
    foreach (ref label; labels) {
      label = new Label;
    }
    auto otherwise = region.exit;
    auto impossible = new Label;
    foreach (i, item; body_.cases) {
      if (item.hasDefault) {
        otherwise = labels[i];
      }
    }
    if (otherwise is region.exit && body_.isExpression) {
      otherwise = impossible;
    }

    if (body_.hasPatterns) {
      emitTests(body_, labels, otherwise);
    } else {
      const isEnum = type.isClass && type.symbol.kind == ClassKind.enum_;
      if (isEnum) {
        emitExpression(body_.subject);
        at(body_.position);
        emit(Opcode.loadField, _ordinalField);
      } else if (type.isString) {
        emitExpression(body_.subject);
      } else {
        emitAs(body_.subject, intType);
      }
      at(body_.position);
      auto table = emitTable(!isEnum && type.isString);
      _patches ~= Patch(table, null, otherwise);
      foreach (i, item; body_.cases) {
        addLabels(table, item, labels[i], isEnum);
      }
    }

    const depth = _depth;
    foreach (i, item; body_.cases) {
      _depth = depth;
      if (item.local !is null && item.local.slot < 0) {
        declare(item.local);
      }
      place(labels[i]);
      if (item.result !is null) {
        at(item.result.position);
        if (body_.isExpression) {
          emitAs(item.result, body_.type);
          emitYield(body_);
        } else {
          emitDiscarded(item.result);
          emitJump(Opcode.jump, region.exit);
        }
        continue;
      }
      foreach (statement; item.statements) {
        emitStatement(statement);
      }
      if (body_.isArrow) {
        emitJump(Opcode.jump, region.exit);
      }
    }
    _depth = depth;
    if (otherwise is impossible) {
      emitJump(Opcode.jump, region.exit);
      place(impossible);
      emit(Opcode.pushInteger, 0);
      emit(Opcode.throw_);
      _depth = depth;
    }
    leaveRegion(region);
    resolvePatches();
    if (body_.isExpression) {
      emit(Opcode.loadLocal, _resultSlots[body_]);
    }
    _localCount = max(count, _returnSlot + 1);
  }

  private int[SwitchBody] _resultSlots;

  /// Entry of a switch table whose address is not known yet
  private struct Patch {
    SwitchTable table;
    Label label;
    Label otherwise;
    bool isText;
    long integer;
    wstring text;
  }

  private Patch[] _patches;

  private SwitchTable emitTable(bool isText) {
    auto table = new SwitchTable;
    _result.tables ~= table;
    emit(isText ? Opcode.switchText : Opcode.switchInteger, cast(int) _result.tables.length - 1);
    return table;
  }

  private void addLabels(SwitchTable table, SwitchCase item, Label label, bool isEnum) {
    foreach (constant; item.constants) {
      _patches ~= Patch(table, label, null, false, (cast(NewExpression) constant.declaration.initializer).enumOrdinal);
    }
    if (isEnum) {
      return;
    }
    foreach (expression; item.labels) {
      const constant = expression.constant;
      _patches ~= Patch(table, label, null, constant.isText, constant.integer, constant.text);
    }
  }

  private void resolvePatches() {
    Patch[] open;
    foreach (patch; _patches) {
      auto label = patch.label is null ? patch.otherwise : patch.label;
      if (label.address < 0) {
        open ~= patch;
      } else if (patch.label is null) {
        patch.table.otherwise = label.address;
      } else if (patch.isText) {
        patch.table.texts[patch.text] = label.address;
      } else {
        patch.table.integers[patch.integer] = label.address;
      }
    }
    _patches = open;
  }

  /// Test the cases one after the other.
  private void emitTests(SwitchBody body_, Label[] labels, Label otherwise) {
    auto type = body_.subject.type;
    const isEnum = type.isClass && type.symbol.kind == ClassKind.enum_;
    const subject = addLocal();
    emitExpression(body_.subject);
    at(body_.position);
    emit(Opcode.storeLocal, subject);

    Label whenNull;
    foreach (i, item; body_.cases) {
      if (item.hasNull) {
        whenNull = labels[i];
      }
    }
    emit(Opcode.loadLocal, subject);
    if (whenNull is null) {
      emit(Opcode.checkNull);
      emit(Opcode.pop);
    } else {
      emit(Opcode.pushInteger, 0);
      emitJump(Opcode.jumpReferenceIf, whenNull, Comparison.equal);
    }
    foreach (i, item; body_.cases) {
      if (item.patternNode !is null) {
        auto next = new Label;
        declare(item.local);
        emit(Opcode.loadLocal, subject);
        emit(Opcode.instanceOf, classNumber(item.patternType));
        emitJump(Opcode.jumpIfFalse, next);
        emit(Opcode.loadLocal, subject);
        emit(Opcode.storeLocal, item.local.slot);
        if (item.guard !is null) {
          at(item.guard.position);
          emitCondition(item.guard, next, false);
        }
        emitJump(Opcode.jump, labels[i]);
        place(next);
      } else if (item.labels.length) {
        auto next = new Label;
        emit(Opcode.loadLocal, subject);
        if (isEnum) {
          emit(Opcode.loadField, _ordinalField);
        } else if (!type.isString) {
          coerce(type, intType);
        }
        auto table = emitTable(!isEnum && type.isString);
        addLabels(table, item, labels[i], isEnum);
        _patches ~= Patch(table, null, next);
        place(next);
      }
    }
    emitJump(Opcode.jump, otherwise);
  }

  /// Leave a switch expression with the value on the stack.
  private void emitYield(SwitchBody body_) {
    emit(Opcode.storeLocal, _resultSlots[body_]);
    foreach_reverse (i, region; _regions) {
      if (region.key is body_) {
        auto label = region.exit;
        leave(i, () { emitJump(Opcode.jump, label); });
        return;
      }
    }
  }

  // Conversions

  private void emitAs(Expression expression, Type target) {
    if (expression.constant.isDefined && target.isPrimitive) {
      emitConstant(arithmetic.convert(expression.constant, target));
      return;
    }
    if (auto array = cast(ArrayExpression) expression) {
      emitArray(array);
      return;
    }
    emitExpression(expression);
    coerce(expression.type, target);
  }

  private void coerce(Type type, Type target) {
    if (type.isPrimitive && target.isPrimitive) {
      convertNumber(type.kind, target.kind);
    } else if (type.isPrimitive) {
      auto box = _types.unboxed(target);
      const kind = box.isPrimitive ? box.kind : type.kind;
      convertNumber(type.kind, kind);
      emit(Opcode.box, kind);
    } else if (target.isPrimitive) {
      auto value = _types.unboxed(type);
      if (!value.isPrimitive) {
        value = target;
        emit(Opcode.checkCast, classNumber(_types.boxed(target)));
      }
      emit(Opcode.unbox, value.kind);
      convertNumber(value.kind, target.kind);
    }
  }

  private void convertNumber(TypeKind from, TypeKind to) {
    if (from == to || from == TypeKind.boolean) {
      return;
    }
    with (TypeKind) {
      const isFloating = from >= float_;
      if (to == double_) {
        if (!isFloating) {
          emit(Opcode.longToDouble);
        }
        return;
      }
      if (to == float_) {
        emit(isFloating ? Opcode.doubleToFloat : Opcode.longToFloat);
        return;
      }
      if (isFloating) {
        emit(to == long_ ? Opcode.doubleToLong : Opcode.doubleToInt);
        from = to == long_ ? long_ : int_;
      }
      if (TypeSystem.isWidening(from, to)) {
        return;
      }
      switch (to) {
        case byte_: emit(Opcode.toByte); break;
        case short_: emit(Opcode.toShort); break;
        case char_: emit(Opcode.toChar); break;
        case int_: emit(Opcode.toInt); break;
        default:
      }
    }
  }

  /// Generic code returns a more general type than the one that is known here.
  private void emitCheckedCast(Type declared, Type actual) {
    if (declared.isPrimitive || declared.isVoid || actual.isPrimitive || actual.isError || actual.isAny || actual.isNull) {
      return;
    }
    auto from = _types.erasure(declared);
    auto to = _types.erasure(actual);
    if (!to.isObject && !_types.isSubtype(from, to)) {
      emit(Opcode.checkCast, classNumber(to));
    }
  }

  // Expressions

  /// Emit an expression whose value is not needed.
  private void emitDiscarded(Expression expression) {
    if (auto call = cast(CallExpression) expression) {
      emitCall(call, true);
    } else if (auto assignment = cast(AssignExpression) expression) {
      emitAssign(assignment, true);
    } else if (auto unary = cast(UnaryExpression) expression) {
      if (unary.operator >= UnaryOperator.preIncrement) {
        emitIncrement(unary, true);
      } else {
        emitExpression(unary);
        emit(Opcode.pop);
      }
    } else {
      emitExpression(expression);
      if (!expression.type.isVoid) {
        emit(Opcode.pop);
      }
    }
  }

  /// Emit an expression with a value of its own type.
  private void emitExpression(Expression expression) {
    if (expression.constant.isDefined) {
      emitConstant(expression.constant);
      return;
    }
    if (auto node = cast(NameExpression) expression) {
      at(node.position);
      if (node.local !is null) {
        emitVariable(node.local);
      } else {
        if (!node.field.isStatic) {
          emitThis(node.site);
        }
        emitLoadField(node.field);
        emitCheckedCast(node.field.type, node.type);
      }
    } else if (auto node = cast(CallExpression) expression) {
      emitCall(node, false);
    } else if (cast(LiteralExpression) expression) {
      emit(Opcode.pushInteger, 0);
    } else if (auto node = cast(FieldExpression) expression) {
      if (node.target.type.isClass && isClassName(node.target)) {
        at(node.position);
        emitLoadField(node.field);
        return;
      }
      emitExpression(node.target);
      at(node.position);
      if (node.isLength) {
        emit(Opcode.arrayLength);
        return;
      }
      if (node.field.isStatic) {
        emit(Opcode.pop);
      }
      emitLoadField(node.field);
      emitCheckedCast(node.field.type, node.type);
    } else if (auto node = cast(BinaryExpression) expression) {
      emitBinary(node);
    } else if (auto node = cast(UnaryExpression) expression) {
      emitUnary(node);
    } else if (auto node = cast(AssignExpression) expression) {
      emitAssign(node, false);
    } else if (auto node = cast(IndexExpression) expression) {
      emitExpression(node.array);
      emitAs(node.index, intType);
      at(node.position);
      emit(Opcode.loadElement);
    } else if (auto node = cast(NewExpression) expression) {
      emitNew(node);
    } else if (auto node = cast(ConditionalExpression) expression) {
      auto otherwise = new Label;
      auto end = new Label;
      emitCondition(node.condition, otherwise, false);
      emitAs(node.whenTrue, node.type);
      emitJump(Opcode.jump, end);
      place(otherwise);
      changeDepth(-1);
      emitAs(node.whenFalse, node.type);
      place(end);
    } else if (auto node = cast(CastExpression) expression) {
      emitExpression(node.operand);
      at(node.position);
      coerce(node.operand.type, node.type);
      if (!node.type.isPrimitive && !node.operand.type.isPrimitive) {
        emitCheckedCast(node.operand.type, node.type);
        foreach (bound; node.type.isVariable ? node.type.variable.bounds : null) {
          emitCheckedCast(node.operand.type, bound);
        }
      }
    } else if (auto node = cast(InstanceOfExpression) expression) {
      emitInstanceOf(node);
    } else if (auto node = cast(ThisExpression) expression) {
      emitThis(node.site);
    } else if (auto node = cast(NewArrayExpression) expression) {
      if (node.initializer !is null) {
        emitArray(node.initializer);
        return;
      }
      foreach (size; node.sizes) {
        emitAs(size, intType);
      }
      at(node.position);
      emit(Opcode.newArray, classNumber(node.type), cast(int) node.sizes.length);
    } else if (auto node = cast(ArrayExpression) expression) {
      emitArray(node);
    } else if (auto node = cast(LambdaExpression) expression) {
      emitLambda(node);
    } else if (auto node = cast(ReferenceExpression) expression) {
      if (node.receiver !is null) {
        declare(node.receiver);
        emitExpression(node.target);
        at(node.position);
        emit(Opcode.checkNull);
        emit(Opcode.storeLocal, node.receiver.slot);
      }
      emitLambda(node.lambda);
    } else if (auto node = cast(SwitchExpression) expression) {
      emitSwitch(node.body_, node.body_);
    } else if (auto node = cast(ClassLiteralExpression) expression) {
      auto type = node.literalType;
      emit(Opcode.classLiteral, classNumber(_types.boxed(type)));
    } else {
      assert(false, "Unknown expression");
    }
  }

  private static bool isClassName(Expression expression) {
    if (auto name = cast(NameExpression) expression) {
      return name.classSymbol !is null;
    }
    auto field = cast(FieldExpression) expression;
    return field !is null && field.classSymbol !is null;
  }

  private void emitArray(ArrayExpression node) {
    auto element = node.type.element;
    foreach (item; node.elements) {
      emitAs(item, element);
    }
    at(node.position);
    emit(Opcode.buildArray, classNumber(node.type), cast(int) node.elements.length);
  }

  private void emitInstanceOf(InstanceOfExpression node) {
    emitExpression(node.operand);
    at(node.position);
    if (node.local is null) {
      emit(Opcode.instanceOf, classNumber(node.tested));
      return;
    }
    // The variable also gets a value if the test fails, but then nobody can see it
    declare(node.local);
    emit(Opcode.duplicate);
    emit(Opcode.storeLocal, node.local.slot);
    emit(Opcode.instanceOf, classNumber(node.tested));
  }

  // Surrounding objects

  /// Push the instance of a surrounding class.
  private void emitThis(ClassSymbol site) {
    emitHolder(holder => holder is site);
  }

  private Holder emitHolder(scope bool delegate(Holder) @safe matches) {
    emit(Opcode.loadLocal, 0);
    auto holder = _holder;
    while (!matches(holder)) {
      emit(Opcode.loadField, holder.outerField);
      holder = holder.outer;
      assert(holder !is null, "The surrounding object cannot be reached");
    }
    return holder;
  }

  private void emitVariable(LocalSymbol local) {
    for (auto holder = _holder; holder !is null; holder = holder.outer) {
      if (holder.origin is local.owner) {
        foreach (i, captured; holder.captures) {
          if (captured is local) {
            emitHolder(item => item is holder);
            emit(Opcode.loadField, holder.captureFields[i]);
            return;
          }
        }
        assert(false, "The variable is not captured");
      }
    }
    emit(Opcode.loadLocal, local.slot);
  }

  /// Copy the surrounding object and the captured variables into the new object on the stack.
  private void emitHiddenFields(Holder holder, int outerSlot = -1) {
    if (holder.outer !is null) {
      emit(Opcode.duplicate);
      if (outerSlot >= 0) {
        emit(Opcode.loadLocal, outerSlot);
      } else {
        emitHolder(item => Analyzer.fitsHolder(item, holder.outer));
      }
      emit(Opcode.storeField, holder.outerField);
    }
    foreach (i, local; holder.captures) {
      emit(Opcode.duplicate);
      emitVariable(local);
      emit(Opcode.storeField, holder.captureFields[i]);
    }
  }

  private void emitLambda(LambdaExpression lambda) {
    at(lambda.position);
    emit(Opcode.newObject, _lambdaClasses[lambda.holder]);
    auto holder = lambda.holder;
    if (holder.outer !is null) {
      emit(Opcode.duplicate);
      emit(Opcode.loadLocal, 0);
      emit(Opcode.storeField, holder.outerField);
    }
    foreach (i, local; holder.captures) {
      emit(Opcode.duplicate);
      emitVariable(local);
      emit(Opcode.storeField, holder.captureFields[i]);
    }
  }

  private void emitNew(NewExpression node) {
    auto symbol = node.classSymbol;
    int outerSlot = -1;
    if (node.outer !is null) {
      emitExpression(node.outer);
      at(node.position);
      emit(Opcode.checkNull);
      outerSlot = addLocal();
      emit(Opcode.storeLocal, outerSlot);
    }
    at(node.position);
    emit(Opcode.newObject, classNumber(symbol));
    for (auto item = symbol; item !is null; item = item.superclass is null ? null : item.superclass.symbol) {
      emitHiddenFields(item, item is symbol ? outerSlot : -1);
    }
    if (node.enumName.length) {
      emit(Opcode.duplicate);
      emit(Opcode.pushText, textNumber(node.enumName.to!wstring));
      emit(Opcode.storeField, _nameField);
      emit(Opcode.duplicate);
      emit(Opcode.pushInteger, node.enumOrdinal);
      emit(Opcode.storeField, _ordinalField);
    }
    if (node.constructor !is null && (node.arguments.length || !isEmptyConstructor(node.constructor))) {
      emit(Opcode.duplicate);
      emitArguments(node.constructor, node.arguments, node.isVariadicCall);
      at(node.position);
      emitInvoke(Opcode.invokeSpecial, methodNumber(node.constructor), 0,
        cast(int) node.constructor.parameterTypes.length + 1, false);
    }
    if (node.body_ !is null) {
      if (auto number = symbol in _instanceInitializers) {
        emit(Opcode.duplicate);
        emitInvoke(Opcode.invokeSpecial, *number, 0, 1, false);
      }
    }
  }

  // Calls

  private void emitArguments(MethodSymbol method, Expression[] arguments, bool isVariadic) {
    const count = method.parameterTypes.length;
    foreach (i, argument; arguments) {
      if (isVariadic && i + 1 >= count) {
        break;
      }
      emitAs(argument, method.parameterTypes[i]);
    }
    if (isVariadic) {
      auto type = method.parameterTypes[$ - 1];
      foreach (argument; arguments[count - 1 .. $]) {
        emitAs(argument, type.element);
      }
      emit(Opcode.buildArray, classNumber(type), cast(int)(arguments.length - count + 1));
    }
  }

  private void emitCall(CallExpression node, bool isDiscarded) {
    if (node.isArrayClone) {
      emitExpression(node.target);
      at(node.position);
      emit(Opcode.cloneArray);
      if (isDiscarded) {
        emit(Opcode.pop);
      }
      return;
    }
    auto method = node.method;
    const isConstructor = node.name == "this" || node.name == "super";
    if (isConstructor) {
      if (node.arguments.length == 0 && isEmptyConstructor(method)) {
        return;
      }
      emit(Opcode.loadLocal, 0);
    } else if (method.isStatic) {
      if (node.target !is null && !node.isSuperCall && !isClassName(node.target)) {
        emitDiscarded(node.target);
      }
    } else if (node.target is null || node.isSuperCall) {
      emitThis(node.site);
    } else {
      emitExpression(node.target);
    }
    emitArguments(method, node.arguments, node.isVariadicCall);
    at(node.position);

    const count = cast(int) method.parameterTypes.length;
    const returnsValue = !method.returnType.isVoid;
    if (method.isStatic) {
      emitInvoke(Opcode.invokeStatic, methodNumber(method), 0, count, returnsValue);
    } else if (method.isDirect || node.isSuperCall || (!method.isAbstract
        && (method.owner.isFinal || (method.modifiers & Modifier.final_)))) {
      emitInvoke(Opcode.invokeSpecial, methodNumber(method), 0, count + 1, returnsValue);
    } else {
      emitInvoke(Opcode.invokeVirtual, method.selector, count, count + 1, returnsValue);
    }
    if (returnsValue) {
      if (isDiscarded) {
        emit(Opcode.pop);
      } else {
        emitCheckedCast(method.returnType, node.type);
      }
    }
  }

  // Fields and assignments

  private void emitLoadField(FieldSymbol field) {
    if (field.isStatic) {
      if (field.constant.isDefined) {
        emitConstant(field.constant);
      } else {
        emit(Opcode.loadStatic, field.slot, classNumber(field.owner));
      }
    } else {
      emit(Opcode.loadField, field.slot);
    }
  }

  private void emitStoreField(FieldSymbol field) {
    if (field.isStatic) {
      emit(Opcode.storeStatic, field.slot, classNumber(field.owner));
    } else {
      emit(Opcode.storeField, field.slot);
    }
  }

  /// Variable, field or array element that is changed.
  private struct Place {
    Expression expression;
    LocalSymbol local;
    FieldSymbol field;
    int references; /// Values on the stack that belong to it
  }

  /// Push the references of a place.
  private Place emitPlace(Expression target) {
    Place result;
    result.expression = target;
    if (auto name = cast(NameExpression) target) {
      result.local = name.local;
      result.field = name.field;
      if (name.field !is null && !name.field.isStatic) {
        emitThis(name.site);
        result.references = 1;
      }
    } else if (auto access = cast(FieldExpression) target) {
      result.field = access.field;
      if (!isClassName(access.target)) {
        emitExpression(access.target);
        if (access.field.isStatic) {
          emit(Opcode.pop);
        } else {
          result.references = 1;
        }
      }
    } else {
      auto index = cast(IndexExpression) target;
      emitExpression(index.array);
      emitAs(index.index, intType);
      result.references = 2;
    }
    return result;
  }

  /// Push the current value and keep the references.
  private void emitLoad(Place place) {
    if (place.references == 1) {
      emit(Opcode.duplicate);
    } else if (place.references == 2) {
      emit(Opcode.duplicatePair);
    }
    at(place.expression.position);
    if (place.local !is null) {
      emit(Opcode.loadLocal, place.local.slot);
    } else if (place.field !is null) {
      emitLoadField(place.field);
      emitCheckedCast(place.field.type, place.expression.type);
    } else {
      emit(Opcode.loadElement);
    }
  }

  /// Copy the value below the references.
  private void emitKeep(Place place) {
    emit(place.references == 0 ? Opcode.duplicate : place.references == 1 ? Opcode.duplicateBelow
        : Opcode.duplicateBelowTwo);
  }

  private void emitStore(Place place) {
    at(place.expression.position);
    if (place.local !is null) {
      emit(Opcode.storeLocal, place.local.slot);
    } else if (place.field !is null) {
      emitStoreField(place.field);
    } else {
      emit(place.expression.type.isPrimitive ? Opcode.storeElement : Opcode.storeReference);
    }
  }

  private void emitAssign(AssignExpression node, bool isDiscarded) {
    auto type = node.target.type;
    auto name = cast(NameExpression) node.target;
    if (name !is null && name.local !is null && isDiscarded && type.kind == TypeKind.int_
        && node.value.constant.isDefined && !node.value.constant.isFloating && node.value.constant.kind != TypeKind.long_
        && (node.operator == BinaryOperator.add || node.operator == BinaryOperator.subtract)
        && node.value.constant.integer > int.min) {
      const value = cast(int) node.value.constant.integer;
      emit(Opcode.incrementLocal, name.local.slot, node.operator == BinaryOperator.add ? value : -value);
      return;
    }
    auto target = emitPlace(node.target);
    if (node.operator == BinaryOperator.none) {
      emitAs(node.value, type);
    } else if (node.operandType.isString) {
      emitLoad(target);
      emitText(node.target.type, null);
      const count = emitTexts(node.value);
      emit(Opcode.concatenate, count + 1);
    } else {
      emitLoad(target);
      coerce(type, node.operandType);
      emitOperand(node.operator, node.value, node.operandType);
      at(node.position);
      emitOperator(node.operator, node.operandType);
      auto primitive = _types.unboxed(type);
      convertNumber(node.operandType.kind, primitive.kind);
      coerce(primitive, type);
    }
    if (!isDiscarded) {
      emitKeep(target);
    }
    emitStore(target);
  }

  private void emitIncrement(UnaryExpression node, bool isDiscarded) {
    const isIncrement = node.operator == UnaryOperator.preIncrement || node.operator == UnaryOperator.postIncrement;
    const isPostfix = node.operator >= UnaryOperator.postIncrement;
    auto type = node.operand.type;
    auto name = cast(NameExpression) node.operand;
    if (name !is null && name.local !is null && type.kind == TypeKind.int_) {
      if (isPostfix && !isDiscarded) {
        emit(Opcode.loadLocal, name.local.slot);
      }
      emit(Opcode.incrementLocal, name.local.slot, isIncrement ? 1 : -1);
      if (!isPostfix && !isDiscarded) {
        emit(Opcode.loadLocal, name.local.slot);
      }
      return;
    }
    auto target = emitPlace(node.operand);
    emitLoad(target);
    if (isPostfix && !isDiscarded) {
      emitKeep(target);
    }
    auto primitive = _types.unboxed(type);
    auto operandType = TypeSystem.promoted(primitive);
    coerce(type, operandType);
    emitConstant(arithmetic.convert(Constant.of(TypeKind.int_, 1L), operandType));
    at(node.position);
    emitOperator(isIncrement ? BinaryOperator.add : BinaryOperator.subtract, operandType);
    convertNumber(operandType.kind, primitive.kind);
    coerce(primitive, type);
    if (!isPostfix && !isDiscarded) {
      emitKeep(target);
    }
    emitStore(target);
  }

  // Operators

  private void emitUnary(UnaryExpression node) {
    final switch (node.operator) with (UnaryOperator) {
      case plus:
        emitAs(node.operand, node.type);
        break;
      case negate:
        emitAs(node.operand, node.type);
        emit(node.type.isFloating ? Opcode.negateDouble : node.type.kind == TypeKind.long_ ? Opcode.negateLong : Opcode.negateInt);
        break;
      case not:
        emitAs(node.operand, booleanType);
        emit(Opcode.not);
        break;
      case complement:
        emitAs(node.operand, node.type);
        emit(Opcode.pushInteger, -1);
        emit(Opcode.xor);
        break;
      case preIncrement, preDecrement, postIncrement, postDecrement:
        emitIncrement(node, false);
    }
  }

  private void emitOperand(BinaryOperator operator, Expression operand, Type type) {
    const isShift = operator >= BinaryOperator.shiftLeft && operator <= BinaryOperator.shiftRightUnsigned;
    emitAs(operand, isShift ? TypeSystem.promoted(_types.unboxed(operand.type)) : type);
  }

  /// Emit an operator with a numeric or boolean result of the operand type.
  private void emitOperator(BinaryOperator operator, Type type) {
    if (type.isFloating) {
      switch (operator) with (BinaryOperator) {
        case add: emit(Opcode.addDouble); break;
        case subtract: emit(Opcode.subtractDouble); break;
        case multiply: emit(Opcode.multiplyDouble); break;
        case divide: emit(Opcode.divideDouble); break;
        default: emit(Opcode.remainderDouble);
      }
      if (type.kind == TypeKind.float_) {
        emit(Opcode.doubleToFloat);
      }
      return;
    }
    const isLong = type.kind == TypeKind.long_;
    switch (operator) with (BinaryOperator) {
      case add: emit(isLong ? Opcode.addLong : Opcode.addInt); break;
      case subtract: emit(isLong ? Opcode.subtractLong : Opcode.subtractInt); break;
      case multiply: emit(isLong ? Opcode.multiplyLong : Opcode.multiplyInt); break;
      case divide: emit(isLong ? Opcode.divideLong : Opcode.divideInt); break;
      case remainder: emit(isLong ? Opcode.remainderLong : Opcode.remainderInt); break;
      case shiftLeft: emit(isLong ? Opcode.shiftLeftLong : Opcode.shiftLeftInt); break;
      case shiftRight: emit(isLong ? Opcode.shiftRightLong : Opcode.shiftRightInt); break;
      case shiftRightUnsigned: emit(isLong ? Opcode.shiftRightUnsignedLong : Opcode.shiftRightUnsignedInt); break;
      case and: emit(Opcode.and); break;
      case or: emit(Opcode.or); break;
      case xor: emit(Opcode.xor); break;
      default: assert(false);
    }
  }

  private void emitBinary(BinaryExpression node) {
    if (node.operator == BinaryOperator.conditionalAnd || node.operator == BinaryOperator.conditionalOr) {
      auto whenFalse = new Label;
      auto end = new Label;
      emitCondition(node, whenFalse, false);
      emit(Opcode.pushInteger, 1);
      emitJump(Opcode.jump, end);
      place(whenFalse);
      changeDepth(-1);
      emit(Opcode.pushInteger, 0);
      place(end);
      return;
    }
    if (node.operator >= BinaryOperator.less) {
      emitComparisonOperands(node);
      const comparison = node.operator - BinaryOperator.less;
      emit(node.operandType.isFloating ? Opcode.compareDouble : node.operandType.isPrimitive ? Opcode.compareInteger
          : Opcode.compareReference, comparison);
      return;
    }
    if (node.operandType.isString) {
      const count = emitTexts(node);
      at(node.position);
      emit(Opcode.concatenate, count);
      return;
    }
    emitAs(node.left, node.operandType);
    emitOperand(node.operator, node.right, node.operandType);
    at(node.position);
    emitOperator(node.operator, node.operandType);
  }

  private void emitComparisonOperands(BinaryExpression node) {
    emitAs(node.left, node.operandType);
    emitAs(node.right, node.operandType);
    at(node.position);
  }

  /// Push the parts of a concatenation as texts. Returns their number.
  private int emitTexts(Expression expression) {
    auto node = cast(BinaryExpression) expression;
    if (node !is null && node.operator == BinaryOperator.add && node.operandType.isString && !node.constant.isDefined) {
      const count = emitTexts(node.left);
      return count + emitTexts(node.right);
    }
    if (expression.constant.isDefined) {
      emitConstant(foldBinary(BinaryOperator.add, Constant.of(""w), expression.constant, _types.text));
      return 1;
    }
    emitExpression(expression);
    emitText(expression.type, expression);
    return 1;
  }

  /// Convert the value on the stack into a text.
  private void emitText(Type type, Expression expression) {
    if (type.isPrimitive) {
      emit(Opcode.toText, type.kind);
    } else if (!type.isString) {
      if (expression !is null) {
        at(expression.position);
      }
      foreach (method; _table.library("String").methods["textOf"]) {
        emitInvoke(Opcode.invokeStatic, methodNumber(method), 0, 1, true);
      }
    }
  }

  /// Jump to the label if the condition has the given result, otherwise continue.
  private void emitCondition(Expression condition, Label label, bool result) {
    if (condition.constant.isDefined) {
      if (condition.constant.isTrue == result) {
        emitJump(Opcode.jump, label);
      }
      return;
    }
    if (auto unary = cast(UnaryExpression) condition) {
      if (unary.operator == UnaryOperator.not) {
        emitCondition(unary.operand, label, !result);
        return;
      }
    }
    if (auto binary = cast(BinaryExpression) condition) {
      if (binary.operator == BinaryOperator.conditionalAnd || binary.operator == BinaryOperator.conditionalOr) {
        const isAnd = binary.operator == BinaryOperator.conditionalAnd;
        if (isAnd == result) {
          // Both operands are needed to jump
          auto end = new Label;
          emitCondition(binary.left, end, !result);
          emitCondition(binary.right, label, result);
          place(end);
        } else {
          emitCondition(binary.left, label, result);
          emitCondition(binary.right, label, result);
        }
        return;
      }
      if (binary.operator >= BinaryOperator.less) {
        emitComparisonOperands(binary);
        const comparison = binary.operator - BinaryOperator.less;
        // NaN makes it impossible to use the opposite comparison
        if (binary.operandType.isFloating) {
          emitJump(result ? Opcode.jumpDoubleIf : Opcode.jumpDouble, label, comparison);
        } else if (binary.operandType.isPrimitive) {
          emitJump(result ? Opcode.jumpIntegerIf : Opcode.jumpInteger, label, comparison);
        } else {
          emitJump(result ? Opcode.jumpReferenceIf : Opcode.jumpReference, label, comparison);
        }
        return;
      }
    }
    emitAs(condition, booleanType);
    at(condition.position);
    emitJump(result ? Opcode.jumpIfTrue : Opcode.jumpIfFalse, label);
  }
}
