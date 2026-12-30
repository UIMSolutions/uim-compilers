module uim.compilers.fortran.domain.services.analyzer;

import std.algorithm : among, canFind, startsWith;
import std.conv : text, to;
import std.string : toUpper;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services.arithmetic;
import uim.compilers.fortran.domain.services.intrinsics;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types;

@safe:

/// Facts about the whole program that the code generator needs.
struct Analysis {
  int globalCount;
  ArrayLayout[] globalArrays;
}

private class SemanticError : Exception {
  this() pure nothrow {
    super(null);
  }
}

private struct LabelInfo {
  Position position;
  int[] path;
}

private struct PendingJump {
  Position position;
  string target;
  int[] path;
}

/// Resolves names, checks types, inserts conversions and folds constants.
struct Analyzer {
  private enum maxFoldedText = 10_000;

  private ProgramTree _tree;
  private DiagnosticBag _diagnostics;
  private int[string] _external; /// Procedures outside of the program and of modules
  private Analysis _analysis;
  private Unit _unit;
  private bool _inSpecification;
  private Do[] _loops;
  private Symbol[] _loopVariables;
  // Blocks around the current statement, to check the targets of GOTO
  private int[] _path;
  private int _blockCount;
  private LabelInfo[string] _labels;
  private PendingJump[] _jumps;

  this(ProgramTree tree, DiagnosticBag diagnostics) {
    _tree = tree;
    _diagnostics = diagnostics;
  }

  Analysis analyze() {
    foreach (i, unit; _tree.units[1 .. $]) {
      auto siblings = unit.host is null ? &_external : &unit.host.procedures;
      if (unit.name in *siblings) {
        _diagnostics.error(unit.position, "There are several procedures named '" ~ unit.name ~ "'");
      }
      (*siblings)[unit.name] = cast(int) i + 1;
    }
    Unit[string] modules;
    foreach (unit; _tree.modules) {
      if (unit.name in modules) {
        _diagnostics.error(unit.position, "There are several modules named '" ~ unit.name ~ "'");
      }
      resolveUses(unit, modules);
      declare(unit);
      modules[unit.name] = unit;
    }
    foreach (unit; _tree.units) {
      resolveUses(unit, modules);
    }
    // All declarations come first, because calls need the types of the parameters
    foreach (unit; _tree.units) {
      declare(unit);
    }
    foreach (unit; _tree.units) {
      analyzeBody(unit);
    }
    foreach (unit; _tree.modules ~ _tree.units) {
      foreach (symbol; unit.ordered) {
        if (symbol.isUsed && !symbol.isAssigned && !symbol.isDummy && !symbol.isParameter && symbol.initial is null) {
          _diagnostics.warning(symbol.firstUse, "Variable '" ~ symbol.name ~ "' is used but never assigned");
        }
      }
    }
    return _analysis;
  }

  private noreturn fail(Position position, string message) {
    _diagnostics.error(position, message);
    throw new SemanticError;
  }

  private void guarded(scope void delegate() @safe action) {
    try {
      action();
    } catch (SemanticError) {
      // Already reported
    }
  }

  private bool isMain() const {
    return _unit is _tree.units[0];
  }

  /// Variables of the program and of modules exist only once.
  private bool isStatic() const {
    return isMain || _unit.kind == UnitKind.module_;
  }

  // Modules

  /// Params: modules = the modules in front of the unit, so there are no cycles
  private void resolveUses(Unit unit, Unit[string] modules) {
    Use[] uses;
    foreach (use; unit.uses) {
      auto found = use.name in modules;
      if (found is null) {
        _diagnostics.error(use.position, "The module '" ~ use.name ~ "' has to be defined before its use");
        continue;
      }
      use.unit = *found;
      foreach (original; use.names) {
        if (!findExport(use.unit, original).exists) {
          _diagnostics.error(use.position, "The module '" ~ use.name ~ "' has no public name '" ~ original ~ "'");
        }
      }
      uses ~= use;
    }
    unit.uses = uses;
    unit.imports = null;
  }

  private static Entity findExport(Unit unit, string name) {
    const isPublic = name in unit.visibility;
    if (isPublic is null ? unit.isPrivate : !*isPublic) {
      return Entity.init;
    }
    const own = findOwn(unit, name);
    return own.exists ? findOwn(unit, name) : findImport(unit, name);
  }

  private static Entity findOwn(Unit unit, string name) {
    if (auto symbol = name in unit.symbols) {
      return Entity(*symbol);
    }
    if (auto index = name in unit.procedures) {
      return Entity(null, *index);
    }
    return Entity.init;
  }

  /// Results are remembered, otherwise modules that use each other several times need exponential time.
  private static Entity findImport(Unit unit, string name) {
    if (auto known = name in unit.imports) {
      return *known;
    }
    Entity result;
    foreach (use; unit.uses) {
      string original = name;
      if (auto listed = name in use.names) {
        original = *listed;
      } else if (use.hasOnly || name in use.renamed) {
        continue;
      }
      auto found = findExport(use.unit, original);
      if (!found.exists) {
        continue;
      }
      if (result.exists && (result.symbol !is found.symbol || result.procedure != found.procedure)) {
        result.isAmbiguous = true;
      } else {
        result = found;
      }
    }
    unit.imports[name] = result;
    return result;
  }

  private Entity checkedImport(Unit unit, string name, Position position) {
    auto result = findImport(unit, name);
    if (result.isAmbiguous) {
      fail(position, "'" ~ name ~ "' comes from several modules, use ONLY or a new name");
    }
    return result;
  }

  // Declarations

  private void declare(Unit unit) {
    _unit = unit;
    _inSpecification = true;
    scope (exit) _inSpecification = false;

    foreach (parameter; unit.parameters) {
      if (parameter.name in unit.symbols) {
        _diagnostics.error(parameter.position, "Duplicate parameter '" ~ parameter.name ~ "'");
      }
      auto symbol = addSymbol(parameter.name, parameter.position);
      symbol.isDummy = true;
      unit.dummies ~= symbol;
    }
    if (unit.kind == UnitKind.function_) {
      if (unit.resultName in unit.symbols) {
        _diagnostics.error(unit.position, "The result has the same name as a parameter");
      }
      unit.result = addSymbol(unit.resultName, unit.position);
      if (unit.hasResultType) {
        guarded({ setType(unit.result, unit.resultType); });
      }
    }

    foreach (declaration; unit.declarations) {
      guarded({ declareSymbol(declaration); });
    }

    foreach (symbol; unit.dummies) {
      checkImplicit(symbol);
      if (symbol.rank > 0) {
        unit.arrayParameterCount++;
      } else {
        unit.parameterCount++;
      }
    }
    if (unit.result !is null) {
      checkImplicit(unit.result);
      if (unit.result.rank > 0) {
        _diagnostics.error(unit.result.position, "Functions cannot return arrays, use a SUBROUTINE instead");
      }
      if (unit.result.type == DataType.text && unit.result.textLength == Symbol.assumedLength) {
        _diagnostics.error(unit.result.position, "The length of a function result cannot be '*'");
      }
      // Functions without an assignment are reported like other variables
      unit.result.isUsed = true;
      unit.result.firstUse = unit.position;
    }
    foreach (symbol; unit.ordered) {
      allocateSlot(symbol);
    }
  }

  private Symbol addSymbol(string name, Position position) {
    auto symbol = new Symbol(name, position);
    symbol.type = implicitType(name);
    _unit.symbols[name] = symbol;
    _unit.ordered ~= symbol;
    return symbol;
  }

  private static DataType implicitType(string name) {
    return name[0] >= 'i' && name[0] <= 'n' ? DataType.integer : DataType.real_;
  }

  private bool isImplicitNone() const {
    return _unit.isImplicitNone || (_unit.host !is null && _unit.host.isImplicitNone);
  }

  private void checkImplicit(Symbol symbol) {
    if (!symbol.isTyped && isImplicitNone) {
      _diagnostics.error(symbol.position, "'" ~ symbol.name ~ "' has no declaration");
      symbol.isTyped = true;
    }
  }

  private void setType(Symbol symbol, TypeSpec type) {
    if (symbol.isTyped) {
      fail(symbol.position, "'" ~ symbol.name ~ "' is already declared");
    }
    symbol.isTyped = true;
    symbol.type = type.type;
    if (type.type != DataType.text) {
      return;
    }
    final switch (type.length.kind) {
      case LengthKind.unspecified: symbol.textLength = 1; break;
      case LengthKind.assumed: symbol.textLength = Symbol.assumedLength; break;
      case LengthKind.deferred: symbol.textLength = Symbol.deferredLength; break;
      case LengthKind.expression:
        const length = cast(Literal) analyzeScalar(type.length.value, DataType.integer, "The length");
        if (length is null) {
          fail(type.length.value.position, "The length has to be constant, '*' or ':'");
        }
        if (length.value.integer < 0 || length.value.integer > 65_535) {
          fail(type.length.value.position, "The length has to be between 0 and 65535");
        }
        symbol.textLength = cast(int) length.value.integer;
    }
  }

  private void declareSymbol(Declaration declaration) {
    if (declaration.name !in _unit.symbols && findImport(_unit, declaration.name).exists) {
      fail(declaration.position, "'" ~ declaration.name ~ "' already comes from a module");
    }
    auto existing = declaration.name in _unit.symbols;
    auto symbol = existing ? *existing : addSymbol(declaration.name, declaration.position);
    if (declaration.hasType) {
      if (symbol.isTyped) {
        fail(declaration.position, "'" ~ symbol.name ~ "' is already declared");
      }
      symbol.position = declaration.position;
      setType(symbol, declaration.type);
    } else {
      checkImplicit(symbol);
      if (symbol.isDummy || symbol.isParameter || symbol.initial !is null) {
        fail(declaration.position, "'" ~ symbol.name ~ "' cannot be a PARAMETER");
      }
    }

    if (declaration.hasType) {
      symbol.isAllocatable = declaration.isAllocatable;
      symbol.intent = declaration.intent;
      symbol.bounds = declaration.bounds;
    }
    symbol.isParameter = declaration.isParameter;
    symbol.isSaved = declaration.isSaved || _unit.savesAll || declaration.initial !is null || declaration.isParameter;
    checkAttributes(symbol, declaration);
    checkBounds(symbol);

    if (declaration.isParameter && declaration.initial is null) {
      fail(declaration.position, "The PARAMETER '" ~ symbol.name ~ "' needs a value");
    }
    if (declaration.initial !is null) {
      setInitial(symbol, declaration.initial);
    }
  }

  private void checkAttributes(Symbol symbol, Declaration declaration) {
    const position = declaration.position;
    const isResult = symbol is _unit.result;
    if (symbol.isDummy && (declaration.isParameter || declaration.isSaved || declaration.initial !is null)) {
      fail(position, "The parameter '" ~ symbol.name ~ "' cannot be constant, saved or initialized");
    }
    if (isResult && (declaration.isParameter || declaration.initial !is null)) {
      fail(position, "The result '" ~ symbol.name ~ "' cannot be constant or initialized");
    }
    if (isResult || symbol.isDummy) {
      symbol.isSaved = false;
    }
    if (symbol.intent != Intent.unspecified && !symbol.isDummy) {
      fail(position, "INTENT is only allowed for parameters of the procedure");
    }
    if (symbol.isAllocatable && symbol.rank == 0 && symbol.textLength != Symbol.deferredLength) {
      fail(position, "Only arrays and CHARACTER(LEN=:) can be ALLOCATABLE");
    }
    if (symbol.type == DataType.text) {
      if (symbol.textLength == Symbol.assumedLength && !symbol.isDummy && !symbol.isParameter) {
        fail(position, "LEN=* is only allowed for parameters");
      }
      if (symbol.textLength == Symbol.deferredLength && (!symbol.isAllocatable || symbol.rank > 0)) {
        fail(position, "LEN=: is only allowed for a single ALLOCATABLE variable");
      }
    }
  }

  private void checkBounds(Symbol symbol) {
    foreach (i, ref bounds; symbol.bounds) {
      if (symbol.isAllocatable) {
        if (!bounds.isOpen || bounds.lower !is null) {
          fail(symbol.position, "ALLOCATABLE arrays are declared with ':' for every dimension");
        }
        continue;
      }
      if (bounds.isOpen && (!symbol.isDummy || !symbol.bounds[0].isOpen)) {
        fail(symbol.position, "The array '" ~ symbol.name ~ "' needs a size or ALLOCATABLE");
      }
      if (!bounds.isOpen && symbol.bounds[0].isOpen) {
        fail(symbol.position, "Either all or no dimensions can be ':'");
      }
      if (bounds.isAssumedSize && (!symbol.isDummy || i + 1 != symbol.bounds.length)
        && !(symbol.isParameter && symbol.bounds.length == 1)) {
        fail(symbol.position, "'*' is only allowed for the last dimension of a parameter");
      }
      foreach (bound; [&bounds.lower, &bounds.upper]) {
        if (*bound !is null) {
          *bound = analyzeScalar(*bound, DataType.integer, "The bound");
          if ((isStatic || symbol.isSaved) && cast(Literal)*bound is null) {
            fail((*bound).position, "The bounds of '" ~ symbol.name ~ "' have to be constant");
          }
        }
      }
    }
  }

  private void setInitial(Symbol symbol, Expression initial) {
    if (symbol.isAllocatable) {
      fail(initial.position, "ALLOCATABLE variables cannot be initialized");
    }
    auto value = analyzeExpression(initial);
    value = convert(value, symbol.type, "The initial value");
    if (!isConstant(value)) {
      fail(value.position, "The initial value has to be constant");
    }
    if (value.rank > 0 && symbol.rank == 0) {
      fail(value.position, "The initial value cannot be an array");
    }
    if (symbol.rank > 0) {
      if (symbol.bounds[0].isAssumedSize) {
        auto constructor = cast(ArrayConstructor) value;
        if (constructor is null) {
          fail(value.position, "'*' needs an array constructor as the value");
        }
        symbol.bounds[0].isAssumedSize = false;
        symbol.bounds[0].upper = new Literal(value.position, DataType.integer,
          Value.of(cast(long) constructor.items.length));
      }
      if (symbol.textLength == Symbol.assumedLength) {
        fail(symbol.position, "Arrays need a constant length");
      }
      symbol.initial = value;
      return;
    }
    if (symbol.type == DataType.text) {
      auto literal = cast(Literal) value;
      if (symbol.textLength == Symbol.assumedLength) {
        symbol.textLength = cast(int) characterCount(literal.value.text);
      } else {
        literal.value.text = fit(literal.value.text, symbol.textLength);
      }
    }
    symbol.initial = value;
    if (symbol.isParameter) {
      symbol.constant = cast(Literal) value;
    }
  }

  private static bool isConstant(Expression expression) {
    if (auto constructor = cast(ArrayConstructor) expression) {
      foreach (item; constructor.items) {
        if (cast(Literal) item is null) {
          return false;
        }
      }
      return true;
    }
    return cast(Literal) expression !is null;
  }

  private void allocateSlot(Symbol symbol) {
    if (symbol.slot >= 0 || symbol.constant !is null) {
      return;
    }
    symbol.isGlobal = isStatic || symbol.isSaved;
    if (symbol.rank > 0) {
      const layout = ArrayLayout(symbol.type, symbol.type == DataType.text ? symbol.textLength : -1);
      if (symbol.isGlobal) {
        symbol.slot = cast(int) _analysis.globalArrays.length;
        _analysis.globalArrays ~= layout;
      } else {
        symbol.slot = cast(int) _unit.arrays.length;
        _unit.arrays ~= layout;
      }
    } else if (symbol.isGlobal) {
      symbol.slot = _analysis.globalCount++;
    } else {
      symbol.slot = _unit.localCount++;
    }
  }

  // Statements

  private void analyzeBody(Unit unit) {
    _unit = unit;
    _path = null;
    _labels = null;
    _jumps = null;
    analyzeBlock(unit.statements);
    foreach (jump; _jumps) {
      const label = jump.target in _labels;
      if (label is null) {
        _diagnostics.error(jump.position, "The label " ~ jump.target ~ " does not exist");
      } else if (!jump.path.startsWith(label.path)) {
        _diagnostics.error(jump.position, "GOTO cannot jump into a block");
      }
    }
  }

  private void analyzeBlock(Statement[] statements) {
    _path ~= ++_blockCount;
    foreach (statement; statements) {
      if (_diagnostics.isFull) {
        break;
      }
      guarded({ analyzeStatement(statement); });
    }
    _path = _path[0 .. $ - 1].dup;
  }

  private void analyzeStatement(Statement statement) {
    if (auto item = cast(Assignment) statement) {
      analyzeAssignment(item);
    } else if (auto item = cast(Print) statement) {
      analyzePrint(item);
    } else if (auto item = cast(Read) statement) {
      analyzeRead(item);
    } else if (auto item = cast(If) statement) {
      foreach (ref branch; item.branches) {
        guarded({ branch.condition = analyzeScalar(branch.condition, DataType.logical, "The condition"); });
        analyzeBlock(branch.statements);
      }
      analyzeBlock(item.otherwise);
    } else if (auto item = cast(Do) statement) {
      analyzeDo(item);
    } else if (auto item = cast(Select) statement) {
      analyzeSelect(item);
    } else if (auto item = cast(Call) statement) {
      analyzeCall(item);
    } else if (auto item = cast(Label) statement) {
      if (item.name in _labels) {
        fail(item.position, "The label " ~ item.name ~ " already exists");
      }
      _labels[item.name] = LabelInfo(item.position, _path.dup);
    } else if (auto item = cast(Goto) statement) {
      _jumps ~= PendingJump(item.position, item.target, _path.dup);
    } else if (auto item = cast(LoopJump) statement) {
      analyzeLoopJump(item);
    } else if (auto item = cast(Allocate) statement) {
      analyzeAllocate(item);
    } else if (auto item = cast(Stop) statement) {
      if (item.code !is null) {
        item.code = analyzeExpression(item.code);
        if (item.code.rank > 0 || !item.code.type.among(DataType.integer, DataType.text)) {
          fail(item.position, "STOP needs an INTEGER or CHARACTER value");
        }
      }
    } else if (cast(Return) statement) {
      if (isMain) {
        fail(statement.position, "RETURN is only allowed in procedures");
      }
    } else {
      assert(false, "Unknown statement");
    }
  }

  private void analyzeAssignment(Assignment statement) {
    auto target = analyzeTarget(cast(Reference) statement.target);
    statement.target = target;
    auto value = convert(analyzeExpression(statement.value), target.type, "The value");
    if (value.rank > 0 && value.rank != target.rank) {
      fail(value.position, target.rank == 0 ? "An array cannot be assigned to a single value"
        : text("The value has ", value.rank, " dimension(s), not ", target.rank));
    }
    statement.value = value;
  }

  /// Analyze a variable that is going to be changed.
  private Reference analyzeTarget(Reference reference) {
    auto result = cast(Reference) analyzeExpression(reference, true);
    if (result is null || result.symbol is null) {
      fail(reference.position, "'" ~ reference.name ~ "' cannot be changed");
    }
    markAssigned(result.symbol, reference.position);
    return result;
  }

  private void markAssigned(Symbol symbol, Position position) {
    if (symbol.isParameter) {
      fail(position, "'" ~ symbol.name ~ "' is a constant");
    }
    if (symbol.intent == Intent.in_) {
      fail(position, "'" ~ symbol.name ~ "' cannot be changed because of INTENT(IN)");
    }
    if (_loopVariables.canFind!((a, b) => a is b)(symbol)) {
      fail(position, "'" ~ symbol.name ~ "' cannot be changed inside of its DO loop");
    }
    symbol.isAssigned = true;
  }

  private void analyzeLoopVariable(ref Reference variable, ref Expression from, ref Expression to, ref Expression step) {
    variable = analyzeTarget(variable);
    if (variable.kind != ReferenceKind.scalar || variable.type != DataType.integer) {
      fail(variable.position, "The loop variable has to be a single INTEGER");
    }
    from = analyzeScalar(from, DataType.integer, "The loop bound");
    to = analyzeScalar(to, DataType.integer, "The loop bound");
    if (step !is null) {
      step = analyzeScalar(step, DataType.integer, "The step");
      const literal = cast(Literal) step;
      if (literal !is null && literal.value.integer == 0) {
        fail(step.position, "The step cannot be 0");
      }
    }
  }

  private void analyzeDo(Do statement) {
    const loopVariables = _loopVariables.length;
    guarded({
      if (statement.variable !is null) {
        analyzeLoopVariable(statement.variable, statement.from, statement.to, statement.step);
        _loopVariables ~= statement.variable.symbol;
      } else if (statement.condition !is null) {
        statement.condition = analyzeScalar(statement.condition, DataType.logical, "The condition");
      }
    });
    _loops ~= statement;
    analyzeBlock(statement.statements);
    _loops = _loops[0 .. $ - 1];
    _loopVariables = _loopVariables[0 .. loopVariables];
  }

  private void analyzeLoopJump(LoopJump statement) {
    const word = statement.isCycle ? "CYCLE" : "EXIT";
    if (_loops.length == 0) {
      fail(statement.position, word ~ " outside of a DO loop");
    }
    foreach_reverse (loop; _loops) {
      if (statement.name.length == 0 || loop.name == statement.name) {
        statement.loop = loop;
        return;
      }
    }
    fail(statement.position, "There is no surrounding DO loop named '" ~ statement.name ~ "'");
  }

  private void analyzeSelect(Select statement) {
    bool isKnown;
    guarded({
      statement.subject = analyzeExpression(statement.subject);
      if (statement.subject.rank > 0 || statement.subject.type == DataType.real_) {
        fail(statement.subject.position, "SELECT CASE needs a single INTEGER, CHARACTER or LOGICAL value");
      }
      isKnown = true;
    });
    foreach (ref branch; statement.branches) {
      if (isKnown) {
        guarded({
          foreach (ref test; branch.tests) {
            foreach (value; [&test.first, &test.last]) {
              if (*value !is null) {
                *value = analyzeScalar(*value, statement.subject.type, "The CASE value");
                if (cast(Literal)*value is null) {
                  fail((*value).position, "The CASE value has to be constant");
                }
              }
            }
            if (test.isRange && statement.subject.type == DataType.logical) {
              fail(statement.position, "LOGICAL cases cannot be ranges");
            }
          }
        });
      }
      analyzeBlock(branch.statements);
    }
  }

  private void analyzeCall(Call statement) {
    auto reference = statement.procedure;
    const index = findProcedure(reference.name, reference.position);
    if (index >= 0) {
      auto unit = _tree.units[index];
      if (unit.kind != UnitKind.subroutine) {
        fail(reference.position, "'" ~ reference.name ~ "' is a FUNCTION and cannot be called with CALL");
      }
      reference.kind = ReferenceKind.procedure;
      reference.index = index;
      analyzeArguments(reference, unit);
      return;
    }

    void expect(size_t minimum, size_t maximum) {
      if (reference.arguments.length < minimum || reference.arguments.length > maximum) {
        fail(reference.position, "Wrong number of arguments for " ~ reference.name.toUpper);
      }
    }

    reference.kind = ReferenceKind.intrinsic;
    switch (reference.name) {
      case "random_seed":
        expect(0, 0);
        return;
      case "random_number", "cpu_time", "system_clock":
        const isCount = reference.name == "system_clock";
        expect(1, isCount ? 2 : 1);
        foreach (ref argument; reference.arguments) {
          auto variable = cast(Reference) argument;
          if (variable is null) {
            fail(argument.position, "Expected a variable");
          }
          variable = analyzeTarget(variable);
          if (variable.type != (isCount ? DataType.integer : DataType.real_)
            || (variable.rank > 0 && reference.name != "random_number")) {
            fail(argument.position, "The argument of " ~ reference.name.toUpper ~ " has the wrong type");
          }
          argument = variable;
        }
        return;
      default:
        fail(reference.position, "There is no SUBROUTINE named '" ~ reference.name ~ "'");
    }
  }

  private void analyzeAllocate(Allocate statement) {
    statement.symbols = null;
    foreach (i, name; statement.names) {
      auto symbol = findSymbol(name, statement.positions[i]);
      if (symbol is null || symbol.rank == 0 || !symbol.isAllocatable) {
        fail(statement.positions[i], "'" ~ name ~ "' is not an ALLOCATABLE array");
      }
      markAssigned(symbol, statement.positions[i]);
      if (!statement.isDeallocate) {
        if (statement.bounds[i].length != symbol.rank) {
          fail(statement.positions[i], text("'", name, "' has ", symbol.rank, " dimension(s), not ",
              statement.bounds[i].length));
        }
        foreach (ref bounds; statement.bounds[i]) {
          if (bounds.lower !is null) {
            bounds.lower = analyzeScalar(bounds.lower, DataType.integer, "The bound");
          }
          bounds.upper = analyzeScalar(bounds.upper, DataType.integer, "The bound");
        }
      }
      statement.symbols ~= symbol;
    }
  }

  private void analyzePrint(Print statement) {
    if (statement.format !is null) {
      statement.format = analyzeScalar(statement.format, DataType.text, "The format");
    }
    if (statement.target !is null) {
      auto target = analyzeTarget(cast(Reference) statement.target);
      if (target.rank > 0 || target.type != DataType.text) {
        fail(target.position, "WRITE needs * or a CHARACTER variable as its unit");
      }
      statement.target = target;
    }
    foreach (ref item; statement.items) {
      item = analyzeItem(item, false);
    }
  }

  private void analyzeRead(Read statement) {
    if (statement.source !is null) {
      statement.source = analyzeScalar(statement.source, DataType.text, "The unit");
    }
    if (statement.status !is null) {
      auto status = analyzeTarget(cast(Reference) statement.status);
      if (status.rank > 0 || status.type != DataType.integer) {
        fail(status.position, "IOSTAT needs an INTEGER variable");
      }
      statement.status = status;
    }
    foreach (ref item; statement.items) {
      item = analyzeItem(item, true);
      if (statement.readsLines && (item.type != DataType.text || item.rank > 0)) {
        fail(item.position, "The format '(A)' needs CHARACTER variables");
      }
    }
  }

  private Expression analyzeItem(Expression item, bool isTarget) {
    if (auto loop = cast(ImpliedDo) item) {
      analyzeLoopVariable(loop.variable, loop.from, loop.to, loop.step);
      _loopVariables ~= loop.variable.symbol;
      scope (exit) _loopVariables = _loopVariables[0 .. $ - 1];
      foreach (ref inner; loop.items) {
        inner = analyzeItem(inner, isTarget);
      }
      loop.type = loop.items.length ? loop.items[0].type : DataType.integer;
      return loop;
    }
    if (!isTarget) {
      return analyzeExpression(item);
    }
    auto reference = cast(Reference) item;
    if (reference is null) {
      fail(item.position, "READ needs variables");
    }
    return analyzeTarget(reference);
  }

  // Expressions

  /// Analyze an expression that has to be a single value of a type.
  private Expression analyzeScalar(Expression expression, DataType type, string what) {
    auto result = analyzeExpression(expression);
    if (result.rank > 0) {
      fail(result.position, what ~ " cannot be an array");
    }
    if (type == DataType.integer && result.type == DataType.real_) {
      fail(result.position, what ~ " has to be INTEGER but is REAL");
    }
    return convert(result, type, what);
  }

  private Expression convert(Expression expression, DataType type, string what) {
    if (expression.type == type) {
      return expression;
    }
    if (!expression.type.isNumeric || !type.isNumeric) {
      fail(expression.position, what ~ " has to be " ~ type.displayName ~ " but is " ~ expression.type.displayName);
    }
    if (auto constructor = cast(ArrayConstructor) expression) {
      convertItems(constructor.items, type, what);
      constructor.type = type;
      return constructor;
    }
    if (auto literal = cast(Literal) expression) {
      return fold(literal.position, type, () => type == DataType.real_
          ? Value.of(cast(double) literal.value.integer) : Value.of(truncate(literal.value.real_)));
    }
    return new Conversion(expression, type);
  }

  private void convertItems(Expression[] items, DataType type, string what) {
    foreach (ref item; items) {
      if (auto loop = cast(ImpliedDo) item) {
        convertItems(loop.items, type, what);
        loop.type = type;
      } else {
        item = convert(item, type, what);
      }
    }
  }

  /// Evaluate at compile time and report failures as errors.
  private Literal fold(Position position, DataType type, scope Value delegate() @safe calculate) {
    try {
      return new Literal(position, type, calculate());
    } catch (FortranRuntimeException error) {
      fail(position, error.msg);
    }
  }

  private Expression analyzeExpression(Expression expression, bool isTarget = false) {
    if (auto item = cast(Reference) expression) {
      return analyzeReference(item, isTarget);
    }
    if (auto item = cast(Unary) expression) {
      return analyzeUnary(item);
    }
    if (auto item = cast(Binary) expression) {
      return analyzeBinary(item);
    }
    if (auto item = cast(ArrayConstructor) expression) {
      return analyzeConstructor(item);
    }
    if (cast(Range) expression) {
      fail(expression.position, "A range is only allowed for arrays and strings");
    }
    if (cast(ImpliedDo) expression) {
      fail(expression.position, "An implied DO loop is not allowed here");
    }
    return expression;
  }

  private Expression analyzeConstructor(ArrayConstructor constructor) {
    foreach (ref item; constructor.items) {
      item = analyzeItem(item, false);
    }
    bool hasReal;
    void visit(Expression[] items) {
      foreach (item; items) {
        if (auto loop = cast(ImpliedDo) item) {
          visit(loop.items);
        } else {
          hasReal |= item.type == DataType.real_;
        }
      }
    }

    visit(constructor.items);
    auto type = constructor.items[0].type;
    if (hasReal && type == DataType.integer) {
      type = DataType.real_;
    }
    convertItems(constructor.items, type, "The array element");
    constructor.type = type;
    constructor.rank = 1;
    return constructor;
  }

  private Expression analyzeUnary(Unary unary) {
    auto operand = analyzeExpression(unary.operand);
    unary.operand = operand;
    unary.type = operand.type;
    unary.rank = operand.rank;
    const literal = cast(Literal) operand;
    if (unary.operator == "-") {
      if (!operand.type.isNumeric) {
        fail(unary.position, "'-' needs a number, not " ~ operand.type.displayName);
      }
      if (literal !is null) {
        return fold(unary.position, operand.type, () => operand.type == DataType.real_
            ? Value.of(-literal.value.real_) : Value.of(subtract(0, literal.value.integer)));
      }
    } else {
      if (operand.type != DataType.logical) {
        fail(unary.position, "'.not.' needs a LOGICAL value, not " ~ operand.type.displayName);
      }
      if (literal !is null) {
        return new Literal(unary.position, DataType.logical, Value.of(!literal.value.integer));
      }
    }
    return unary;
  }

  private Expression analyzeBinary(Binary binary) {
    // Long sums are deep on the left side only
    auto left = analyzeExpression(binary.left);
    auto right = analyzeExpression(binary.right);
    const operator = binary.operator;
    if (left.rank > 0 && right.rank > 0 && left.rank != right.rank) {
      fail(binary.position, "'" ~ operator ~ "' combines arrays with different numbers of dimensions");
    }

    noreturn mismatch(string expected) {
      fail(binary.position, "'" ~ operator ~ "' needs " ~ expected ~ ", not " ~ left.type.displayName ~ " and "
          ~ right.type.displayName);
    }

    Comparison comparison;
    if (operator == "//") {
      if (left.type != DataType.text || right.type != DataType.text) {
        mismatch("two CHARACTER values");
      }
      binary.type = DataType.text;
    } else if (operator.among(".and.", ".or.", ".eqv.", ".neqv.")) {
      if (left.type != DataType.logical || right.type != DataType.logical) {
        mismatch("two LOGICAL values");
      }
      binary.type = DataType.logical;
    } else if (toComparison(operator, comparison)) {
      if (left.type == DataType.logical && right.type == DataType.logical) {
        fail(binary.position, "LOGICAL values are compared with .EQV. and .NEQV.");
      }
      if (left.type.isNumeric && right.type.isNumeric) {
        promote(left, right);
      } else if (left.type != DataType.text || right.type != DataType.text) {
        mismatch("two numbers or two CHARACTER values");
      }
      binary.type = DataType.logical;
    } else {
      if (!left.type.isNumeric || !right.type.isNumeric) {
        mismatch("two numbers");
      }
      // An INTEGER exponent is kept, because it also allows negative bases
      if (operator == "**" && left.type == DataType.real_) {
        binary.type = DataType.real_;
      } else {
        promote(left, right);
        binary.type = left.type;
      }
    }

    binary.left = left;
    binary.right = right;
    binary.rank = left.rank > right.rank ? left.rank : right.rank;
    const x = cast(Literal) left;
    const y = cast(Literal) right;
    if (x !is null && y !is null
      && (operator != "//" || x.value.text.length + y.value.text.length <= maxFoldedText)) {
      return fold(binary.position, binary.type, () => calculate(operator, x, y));
    }
    return binary;
  }

  private void promote(ref Expression left, ref Expression right) {
    if (left.type != right.type) {
      left = convert(left, DataType.real_, "The operand");
      right = convert(right, DataType.real_, "The operand");
    }
  }

  private static Value calculate(string operator, const Literal left, const Literal right) {
    const x = left.value;
    const y = right.value;
    Comparison comparison;
    if (toComparison(operator, comparison)) {
      return Value.of(compare(comparison, left.type, x, y));
    }
    const isReal = left.type == DataType.real_;
    switch (operator) {
      case "//": return Value.of(x.text ~ y.text);
      case ".and.": return Value.of(x.integer & y.integer);
      case ".or.": return Value.of(x.integer | y.integer);
      case ".eqv.": return Value.of(x.integer == y.integer);
      case ".neqv.": return Value.of(x.integer != y.integer);
      case "+": return isReal ? Value.of(add(x.real_, y.real_)) : Value.of(add(x.integer, y.integer));
      case "-": return isReal ? Value.of(subtract(x.real_, y.real_)) : Value.of(subtract(x.integer, y.integer));
      case "*": return isReal ? Value.of(multiply(x.real_, y.real_)) : Value.of(multiply(x.integer, y.integer));
      case "/": return isReal ? Value.of(divide(x.real_, y.real_)) : Value.of(divide(x.integer, y.integer));
      case "**":
        if (!isReal) {
          return Value.of(power(x.integer, y.integer));
        }
        return Value.of(right.type == DataType.real_ ? power(x.real_, y.real_) : power(x.real_, y.integer));
      default: assert(false, operator);
    }
  }

  // Names

  private Symbol findSymbol(string name, Position position) {
    for (auto unit = _unit; unit !is null; unit = unit.host) {
      if (auto symbol = name in unit.symbols) {
        return *symbol;
      }
      if (auto symbol = checkedImport(unit, name, position).symbol) {
        return symbol;
      }
    }
    return null;
  }

  /// Returns -1 if there is no such procedure.
  private int findProcedure(string name, Position position) {
    for (auto unit = _unit; unit !is null; unit = unit.host) {
      if (auto index = name in unit.procedures) {
        return *index;
      }
      const imported = checkedImport(unit, name, position);
      if (imported.procedure >= 0) {
        return imported.procedure;
      }
    }
    return _external.get(name, -1);
  }

  private Expression analyzeReference(Reference reference, bool isTarget) {
    auto symbol = findSymbol(reference.name, reference.position);
    if (reference.hasParentheses) {
      const isRange = reference.arguments.length == 1 && cast(Range) reference.arguments[0] !is null;
      if (symbol !is null && symbol.rank > 0) {
        return analyzeElement(reference, symbol, isTarget);
      }
      if (symbol !is null && symbol.type == DataType.text && isRange && reference.range is null) {
        reference.range = cast(Range) reference.arguments[0];
        if (reference.range.step !is null) {
          fail(reference.range.position, "Substrings cannot have a step");
        }
        reference.arguments = null;
        return analyzeScalarVariable(reference, symbol, isTarget);
      }
      if (reference.range !is null) {
        fail(reference.position, "'" ~ reference.name ~ "' is not a CHARACTER array");
      }
      if (!isTarget) {
        return analyzeFunction(reference);
      }
      fail(reference.position, "'" ~ reference.name ~ "' is not an array");
    }

    if (symbol is null) {
      if (findProcedure(reference.name, reference.position) >= 0) {
        fail(reference.position, "'" ~ reference.name ~ "' is a procedure"
            ~ (isTarget ? "" : ", a function call needs parentheses"));
      }
      if (_inSpecification) {
        fail(reference.position, "'" ~ reference.name ~ "' is not declared before its use");
      }
      symbol = addSymbol(reference.name, reference.position);
      if (isImplicitNone) {
        // Added first, so that every name is only reported once
        symbol.isTyped = true;
        symbol.isAssigned = true;
        allocateSlot(symbol);
        fail(reference.position, "'" ~ reference.name ~ "' has no declaration");
      }
      _diagnostics.warning(reference.position, "'" ~ reference.name ~ "' has no declaration and is implicitly "
          ~ symbol.type.displayName);
      allocateSlot(symbol);
    }
    if (symbol.rank > 0) {
      reference.kind = ReferenceKind.wholeArray;
      reference.symbol = symbol;
      reference.type = symbol.type;
      reference.rank = symbol.rank;
      if (!isTarget) {
        markUsed(symbol, reference.position);
      }
      return reference;
    }
    return analyzeScalarVariable(reference, symbol, isTarget);
  }

  private void markUsed(Symbol symbol, Position position) {
    if (!symbol.isUsed) {
      symbol.isUsed = true;
      symbol.firstUse = position;
    }
  }

  private Expression analyzeScalarVariable(Reference reference, Symbol symbol, bool isTarget) {
    reference.kind = ReferenceKind.scalar;
    reference.symbol = symbol;
    reference.type = symbol.type;
    if (!isTarget) {
      markUsed(symbol, reference.position);
    }
    analyzeRange(reference);
    if (symbol.constant !is null && !isTarget) {
      if (reference.range is null) {
        // Every use gets its own copy, because the analyzer changes literals in place
        return new Literal(reference.position, symbol.type, symbol.constant.value);
      }
      fail(reference.position, "Substrings of constants are not supported");
    }
    if (_inSpecification && isStatic) {
      fail(reference.position, "'" ~ reference.name ~ "' is not constant");
    }
    return reference;
  }

  private void analyzeRange(Reference reference) {
    if (reference.range is null) {
      return;
    }
    if (reference.type != DataType.text) {
      fail(reference.position, "'" ~ reference.name ~ "' is not a CHARACTER variable");
    }
    foreach (bound; [&reference.range.from, &reference.range.to]) {
      if (*bound !is null) {
        *bound = analyzeScalar(*bound, DataType.integer, "The substring bound");
      }
    }
  }

  private Expression analyzeElement(Reference reference, Symbol symbol, bool isTarget) {
    if (reference.arguments.length != symbol.rank) {
      fail(reference.position, text("'", symbol.name, "' has ", symbol.rank, " dimension(s), not ",
          reference.arguments.length));
    }
    foreach (i, ref argument; reference.arguments) {
      if (auto range = cast(Range) argument) {
        analyzeSubscriptRange(range, symbol, i);
        reference.rank++;
        continue;
      }
      argument = analyzeExpression(argument);
      if (argument.rank > 1) {
        fail(argument.position, "The subscript can have at most one dimension");
      }
      if (argument.type != DataType.integer) {
        fail(argument.position, "The subscript has to be INTEGER but is " ~ argument.type.displayName);
      }
      reference.rank += argument.rank;
      checkSubscript(argument, symbol, i);
    }
    reference.kind = reference.rank > 0 ? ReferenceKind.section : ReferenceKind.element;
    if (reference.rank > 0 && reference.range !is null) {
      fail(reference.position, "Substrings of array sections are not supported");
    }
    reference.symbol = symbol;
    reference.type = symbol.type;
    if (!isTarget) {
      markUsed(symbol, reference.position);
    }
    analyzeRange(reference);
    return reference;
  }

  private void analyzeSubscriptRange(Range range, Symbol symbol, size_t dimension) {
    if (range.from !is null) {
      range.from = analyzeScalar(range.from, DataType.integer, "The subscript");
    }
    if (range.to !is null) {
      range.to = analyzeScalar(range.to, DataType.integer, "The subscript");
    } else if (symbol.bounds[dimension].isAssumedSize) {
      fail(range.position, "The upper bound is necessary, because the size of '" ~ symbol.name ~ "' is unknown");
    }
    if (range.step !is null) {
      range.step = analyzeScalar(range.step, DataType.integer, "The step");
      const step = cast(Literal) range.step;
      if (step !is null && step.value.integer == 0) {
        fail(step.position, "The step cannot be 0");
      }
    }
  }

  /// Find constant subscripts outside of constant bounds while compiling.
  private void checkSubscript(Expression subscript, Symbol symbol, size_t dimension) {
    const value = cast(Literal) subscript;
    auto lower = symbol.bounds[dimension].lower;
    const upper = cast(Literal) symbol.bounds[dimension].upper;
    if (value is null || upper is null || (lower !is null && cast(Literal) lower is null)) {
      return;
    }
    const first = lower is null ? 1 : (cast(Literal) lower).value.integer;
    if (value.value.integer < first || value.value.integer > upper.value.integer) {
      fail(subscript.position, text("The subscript ", value.value.integer, " is outside of ", first, ":",
          upper.value.integer));
    }
  }

  // Functions

  private Expression analyzeFunction(Reference reference) {
    const procedure = findProcedure(reference.name, reference.position);
    if (procedure >= 0) {
      auto unit = _tree.units[procedure];
      if (_inSpecification) {
        fail(reference.position, "Function calls are not allowed in declarations");
      }
      if (unit.kind != UnitKind.function_) {
        fail(reference.position, "'" ~ reference.name ~ "' is a SUBROUTINE and needs CALL");
      }
      reference.kind = ReferenceKind.procedure;
      reference.index = procedure;
      reference.type = unit.result.type;
      analyzeArguments(reference, unit);
      return reference;
    }
    const index = findIntrinsic(reference.name);
    if (index < 0) {
      fail(reference.position, "'" ~ reference.name ~ "' is neither an array nor a function");
    }
    reference.kind = ReferenceKind.intrinsic;
    reference.index = index;
    return analyzeIntrinsic(reference, cast(Intrinsic) index);
  }

  private void analyzeArguments(Reference call, Unit unit) {
    if (call.arguments.length != unit.dummies.length) {
      fail(call.position, text("'", call.name, "' needs ", unit.dummies.length, " argument(s), not ",
          call.arguments.length));
    }
    foreach (i, ref argument; call.arguments) {
      auto dummy = unit.dummies[i];
      const position = argument.position;
      argument = analyzeExpression(argument);
      const what = text("Argument ", i + 1, " of '", call.name, "'");
      if (argument.type != dummy.type) {
        fail(position, what ~ " has to be " ~ dummy.type.displayName ~ " but is " ~ argument.type.displayName);
      }
      if ((argument.rank > 0) != (dummy.rank > 0)) {
        fail(position, what ~ (dummy.rank > 0 ? " has to be an array" : " cannot be an array"));
      }

      auto reference = cast(Reference) argument;
      const isVariable = reference !is null && reference.symbol !is null;
      if (dummy.rank > 0) {
        if (dummy.bounds[0].isOpen && dummy.rank != argument.rank) {
          fail(position, text(what, " needs ", dummy.rank, " dimension(s), not ", argument.rank));
        }
        if (dummy.isAllocatable && !(isVariable && reference.kind == ReferenceKind.wholeArray
          && reference.symbol.isAllocatable)) {
          fail(position, what ~ " has to be an ALLOCATABLE array");
        }
      }
      if (dummy.intent != Intent.in_) {
        if (isVariable && !reference.symbol.isParameter && reference.symbol.intent != Intent.in_) {
          if (dummy.intent == Intent.unspecified) {
            // Without INTENT nobody promises that the variable changes, so stay silent about loops
            reference.symbol.isAssigned = true;
          } else {
            markAssigned(reference.symbol, position);
          }
        } else if (dummy.intent != Intent.unspecified) {
          fail(position, what ~ " has to be a variable that can be changed");
        }
      }
    }
  }

  private Expression analyzeIntrinsic(Reference call, Intrinsic intrinsic) {
    const info = intrinsics[intrinsic];
    const name = info.name.toUpper;
    // Kinds have no effect, so their names do not even have to exist
    if (intrinsic.among(Intrinsic.int_, Intrinsic.real_, Intrinsic.nint, Intrinsic.floor, Intrinsic.ceiling)
      && call.arguments.length == 2) {
      call.arguments = call.arguments[0 .. 1];
    }
    if (call.arguments.length < info.minArguments || call.arguments.length > info.maxArguments) {
      fail(call.position, name ~ " needs " ~ (info.minArguments == info.maxArguments ? info.minArguments.to!string
          : info.minArguments.to!string ~ " to " ~ info.maxArguments.to!string) ~ " argument(s)");
    }

    bool hasReal;
    DataType common;
    bool hasCommon;
    foreach (i, ref argument; call.arguments) {
      argument = analyzeExpression(argument);
      const expected = info.parameters[i < $ ? i : $ - 1];
      if (expected == 'N' || expected == 'X') {
        if (expected == 'N' && !argument.type.isNumeric) {
          fail(argument.position, name ~ " needs a number, not " ~ argument.type.displayName);
        }
        if (hasCommon && argument.type != common && !(argument.type.isNumeric && common.isNumeric)) {
          fail(argument.position, "The arguments of " ~ name ~ " need the same type");
        }
        hasReal |= argument.type == DataType.real_;
        common = argument.type;
        hasCommon = true;
      }
    }
    if (hasReal) {
      common = DataType.real_;
    }
    foreach (i, ref argument; call.arguments) {
      const expected = info.parameters[i < $ ? i : $ - 1];
      const what = "The argument of " ~ name;
      switch (expected) {
        case 'R':
          if (argument.type == DataType.integer) {
            _diagnostics.warning(argument.position, name ~ " needs a REAL argument, the INTEGER is converted");
          }
          argument = convert(argument, DataType.real_, what);
          break;
        case 'I':
          if (argument.type != DataType.integer) {
            fail(argument.position, what ~ " has to be INTEGER but is " ~ argument.type.displayName);
          }
          break;
        case 'S': argument = convert(argument, DataType.text, what); break;
        case 'L': argument = convert(argument, DataType.logical, what); break;
        default: argument = convert(argument, common, what);
      }
    }
    call.type = info.rule == ResultRule.fixed ? info.type : common;

    if (intrinsic >= Intrinsic.all) {
      return analyzeArrayFunction(call, intrinsic, name);
    }
    if (intrinsic >= Intrinsic.epsilon) {
      return new Literal(call.position, call.type, typeProperty(intrinsic, call.type));
    }

    bool isConstant = true;
    foreach (argument; call.arguments) {
      if (argument.rank > 0) {
        if (call.rank > 0 && call.rank != argument.rank) {
          fail(argument.position, "The arguments of " ~ name ~ " have different numbers of dimensions");
        }
        call.rank = argument.rank;
      }
      isConstant &= cast(Literal) argument !is null;
    }
    if (isConstant && intrinsic != Intrinsic.repeat) {
      Value[] values;
      foreach (argument; call.arguments) {
        values ~= (cast(Literal) argument).value;
      }
      return fold(call.position, call.type, () => evaluate(intrinsic, call.arguments[0].type, values));
    }
    return call;
  }

  private static Value typeProperty(Intrinsic intrinsic, DataType type) {
    switch (intrinsic) {
      case Intrinsic.epsilon: return Value.of(double.epsilon);
      case Intrinsic.tiny: return Value.of(double.min_normal);
      case Intrinsic.huge: return type == DataType.real_ ? Value.of(double.max) : Value.of(long.max);
      default: return Value.of(8L); // Bytes of every number
    }
  }

  private Expression analyzeArrayFunction(Reference call, Intrinsic intrinsic, string name) {
    auto first = call.arguments[0];
    if (first.rank == 0) {
      fail(first.position, name ~ " needs an array");
    }
    const reference = cast(Reference) first;
    const isVariable = reference !is null && reference.kind == ReferenceKind.wholeArray;
    switch (intrinsic) {
      case Intrinsic.allocated:
        if (!isVariable || !reference.symbol.isAllocatable) {
          fail(first.position, "ALLOCATED needs an ALLOCATABLE array");
        }
        break;
      case Intrinsic.size, Intrinsic.lbound, Intrinsic.ubound:
        if (!isVariable && intrinsic != Intrinsic.size) {
          fail(first.position, name ~ " needs the name of an array");
        }
        if (call.arguments.length > 1) {
          if (call.arguments[1].rank > 0) {
            fail(call.arguments[1].position, "The dimension cannot be an array");
          }
          const dimension = cast(Literal) call.arguments[1];
          if (dimension !is null && (dimension.value.integer < 1 || dimension.value.integer > first.rank)) {
            fail(dimension.position, "The array does not have this dimension");
          }
        }
        break;
      case Intrinsic.dot_product:
        // The same as SUM(a * b)
        auto product = new Binary(call.position, "*", first, call.arguments[1]);
        if (first.rank != 1 || call.arguments[1].rank != 1) {
          fail(call.position, "DOT_PRODUCT needs two arrays with one dimension");
        }
        product.type = call.type;
        product.rank = 1;
        call.arguments = [product];
        call.index = Intrinsic.sum;
        break;
      default:
        break;
    }
    return call;
  }
}
