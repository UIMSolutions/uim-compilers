module uim.compilers.basic.domain.services.analyzer;

import std.algorithm : canFind;
import std.conv : to;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.services.builtins;
import uim.compilers.basic.domain.services.constantfolder;
import uim.compilers.basic.domain.services.parser : typeOfName;
import uim.compilers.basic.domain.types;

@safe:

/// Checks a program, resolves its names to slots and folds constants.
struct Analyzer {
  private static final class Symbol {
    DataType type;
    int slot;
    bool isLocal;
    bool isShared;
    bool isDeclared;
    bool isWritten;
    size_t rank; /// Array dimensions, 0 while unknown
    Position firstUse;
  }

  private static final class Scope {
    ProcedureDefinition definition; /// null for the main program
    Symbol[string] scalars;
    Symbol[string] arrays;
    Expression[string] constants;
    bool[string] labels;
    string[] loops; /// Enclosing FOR, DO and WHILE loops
    int scalarCount;
    int arrayCount;
    int resultSlot = -1;

    bool isMain() const {
      return definition is null;
    }
  }

  private DiagnosticBag _diagnostics;
  private ProgramTree _tree;
  private Scope _main;
  private Scope _scope;
  private int[string] _procedureIndexes; /// Position in `_tree.procedures`

  this(ProgramTree tree, DiagnosticBag diagnostics) {
    _tree = tree;
    _diagnostics = diagnostics;
  }

  /// Annotate the tree. Returns the frame layouts, starting with the main program.
  Procedure[] analyze() {
    foreach (i, procedure; _tree.procedures) {
      if (procedure.name in _procedureIndexes || findBuiltin(procedure.name) >= 0) {
        error(procedure.position, "The name " ~ procedure.name ~ " is already in use");
      } else {
        _procedureIndexes[procedure.name] = cast(int) i;
      }
    }

    // The main program comes first, because it declares the shared names.
    _main = _scope = new Scope;
    analyzeBody(_tree.statements);
    Scope[] scopes = [_main];
    foreach (procedure; _tree.procedures) {
      _scope = new Scope;
      _scope.definition = procedure;
      declareParameters(procedure);
      analyzeBody(procedure.statements);
      scopes ~= _scope;
    }

    Procedure[] layouts;
    foreach (scope_; scopes) {
      warnAboutUnassigned(scope_);
      Procedure layout;
      layout.localCount = scope_.scalarCount;
      layout.arrayCount = scope_.arrayCount;
      if (!scope_.isMain) {
        layout.name = scope_.definition.name;
        layout.resultSlot = scope_.resultSlot;
        foreach (parameter; scope_.definition.parameters) {
          (parameter.isArray ? layout.arrayParameterCount : layout.parameterCount)++;
        }
      }
      layouts ~= layout;
    }
    return layouts;
  }

  private void error(Position position, string message) {
    _diagnostics.error(position, message);
  }

  private void warnAboutUnassigned(Scope scope_) {
    foreach (name, symbol; scope_.scalars) {
      if (!symbol.isWritten && !symbol.isDeclared && symbol.isLocal != scope_.isMain) {
        symbol.isDeclared = true;
        _diagnostics.warning(symbol.firstUse, "Variable " ~ name ~ " is never assigned");
      }
    }
  }

  // Declarations

  private Symbol addSymbol(ref Symbol[string] symbols, ref int count, string name, DataType type, Position position) {
    auto symbol = new Symbol;
    symbol.type = type;
    symbol.slot = count++;
    symbol.isLocal = !_scope.isMain;
    symbol.firstUse = position;
    symbols[name] = symbol;
    return symbol;
  }

  private Symbol addScalar(string name, DataType type, Position position) {
    return addSymbol(_scope.scalars, _scope.scalarCount, name, type, position);
  }

  private Symbol addArray(string name, DataType type, Position position) {
    return addSymbol(_scope.arrays, _scope.arrayCount, name, type, position);
  }

  private void declareParameters(ProcedureDefinition procedure) {
    foreach (parameter; procedure.parameters) {
      const exists = parameter.isArray ? (parameter.name in _scope.arrays) !is null
        : (parameter.name in _scope.scalars) !is null;
      if (exists) {
        error(parameter.position, "Duplicate parameter " ~ parameter.name);
      }
      if (!checkName(parameter.name, parameter.position)) {
        continue;
      }
      auto symbol = parameter.isArray ? addArray(parameter.name, parameter.type, parameter.position)
        : addScalar(parameter.name, parameter.type, parameter.position);
      symbol.isDeclared = symbol.isWritten = true;
    }
    if (procedure.isFunction) {
      auto result = addScalar(procedure.name, procedure.type, procedure.position);
      result.isDeclared = true;
      _scope.resultSlot = result.slot;
    }
  }

  /// Built-in functions and procedures cannot be redefined as variables.
  private bool checkName(string name, Position position) {
    if (findBuiltin(name) >= 0 || name in _procedureIndexes) {
      error(position, name ~ " is a function or procedure and cannot be used as a variable");
      return false;
    }
    if (findConstant(name) !is null) {
      error(position, name ~ " is a constant");
      return false;
    }
    return true;
  }

  private Expression findConstant(string name) {
    if (auto constant = name in _scope.constants) {
      return *constant;
    }
    if (auto constant = name in _main.constants) {
      return *constant;
    }
    return null;
  }

  private Symbol findScalar(string name) {
    if (auto symbol = name in _scope.scalars) {
      return *symbol;
    }
    if (auto symbol = name in _main.scalars) {
      return symbol.isShared ? *symbol : null;
    }
    return null;
  }

  private Symbol findArray(string name) {
    if (auto symbol = name in _scope.arrays) {
      return *symbol;
    }
    if (auto symbol = name in _main.arrays) {
      return symbol.isShared ? *symbol : null;
    }
    return null;
  }

  private Symbol arrayFor(Reference reference, size_t rank) {
    auto symbol = findArray(reference.name);
    if (symbol is null) {
      symbol = addArray(reference.name, typeOfName(reference.name), reference.position);
      _diagnostics.warning(reference.position,
        "Array " ~ reference.name ~ " is used without DIM and gets the bounds 0 TO 10");
    }
    checkRank(symbol, rank, reference.name, reference.position);
    reference.type = symbol.type;
    reference.index = symbol.slot;
    reference.isLocal = symbol.isLocal;
    return symbol;
  }

  private void checkRank(Symbol symbol, size_t rank, string name, Position position) {
    if (rank == 0) {
      return;
    }
    if (symbol.rank == 0) {
      symbol.rank = rank;
    } else if (symbol.rank != rank) {
      error(position, "Array " ~ name ~ " has " ~ symbol.rank.to!string ~ " dimension(s), not " ~ rank.to!string);
    }
  }

  // Statements

  private void analyzeBody(Statement[] statements) {
    collectLabels(statements);
    analyzeAll(statements);
  }

  private void collectLabels(Statement[] statements) {
    foreach (statement; statements) {
      if (auto label = cast(Label) statement) {
        if (label.name in _scope.labels) {
          error(label.position, "Duplicate label " ~ label.name);
        }
        _scope.labels[label.name] = true;
      }
      foreach (block; statement.blocks) {
        collectLabels(block);
      }
    }
  }

  private void analyzeAll(Statement[] statements) {
    foreach (statement; statements) {
      analyze(statement);
    }
  }

  private void analyzeLoopBody(string kind, Statement[] statements) {
    _scope.loops ~= kind;
    analyzeAll(statements);
    _scope.loops = _scope.loops[0 .. $ - 1];
  }

  private void analyze(Statement statement) {
    if (auto s = cast(Assignment) statement) {
      s.value = expression(s.value);
      target(s.target);
      requireSameKind(s.target.type, s.value);
    } else if (auto s = cast(Print) statement) {
      foreach (ref item; s.items) {
        if (item.expression !is null) {
          item.expression = item.kind == PrintItemKind.expression
            ? expression(item.expression) : number(item.expression);
        }
      }
    } else if (auto s = cast(If) statement) {
      foreach (ref branch; s.branches) {
        branch.condition = number(branch.condition);
        analyzeAll(branch.statements);
      }
      analyzeAll(s.otherwise);
    } else if (auto s = cast(For) statement) {
      s.from = number(s.from);
      s.to = number(s.to);
      if (s.step !is null) {
        s.step = number(s.step);
      }
      target(s.variable);
      if (s.variable.type == DataType.text) {
        error(s.variable.position, "FOR needs a numeric variable");
      }
      analyzeLoopBody("FOR", s.statements);
    } else if (auto s = cast(Loop) statement) {
      if (s.condition !is null && s.before != LoopTest.none) {
        s.condition = number(s.condition);
      }
      analyzeLoopBody(s.isWhile ? "WHILE" : "DO", s.statements);
      if (s.condition !is null && s.before == LoopTest.none) {
        s.condition = number(s.condition);
      }
    } else if (auto s = cast(Select) statement) {
      s.subject = expression(s.subject);
      foreach (ref branch; s.branches) {
        foreach (ref test; branch.tests) {
          test.first = expression(test.first);
          requireSameKind(s.subject.type, test.first);
          if (test.isRange) {
            test.last = expression(test.last);
            requireSameKind(s.subject.type, test.last);
          }
        }
        analyzeAll(branch.statements);
      }
    } else if (auto s = cast(Jump) statement) {
      if (s.selector !is null) {
        s.selector = number(s.selector);
      }
      foreach (name; s.targets) {
        if (name !in _scope.labels) {
          error(s.position, "Undefined label " ~ name);
        }
      }
    } else if (auto s = cast(Exit) statement) {
      analyzeExit(s);
    } else if (auto s = cast(ProcedureCall) statement) {
      analyzeCall(s);
    } else if (auto s = cast(Dim) statement) {
      analyzeDim(s);
    } else if (auto s = cast(SharedNames) statement) {
      analyzeShared(s);
    } else if (auto s = cast(ConstantDefinition) statement) {
      analyzeConstant(s);
    } else if (auto s = cast(Input) statement) {
      foreach (reference; s.targets) {
        target(reference);
        if (s.isLineInput && reference.type != DataType.text) {
          error(reference.position, "LINE INPUT needs a string variable");
        }
      }
    } else if (auto s = cast(Read) statement) {
      foreach (reference; s.targets) {
        target(reference);
      }
    } else if (auto s = cast(Data) statement) {
      if (!_scope.isMain) {
        error(s.position, "DATA is only allowed in the main program");
      }
    } else if (auto s = cast(Restore) statement) {
      if (s.target !is null && s.target !in _main.labels) {
        error(s.position, "Undefined label " ~ s.target);
      }
    } else if (auto s = cast(Swap) statement) {
      target(s.left);
      target(s.right);
      if (s.left.type != s.right.type) {
        error(s.position, "SWAP needs two variables of the same type");
      }
    } else if (auto s = cast(Randomize) statement) {
      if (s.seed !is null) {
        s.seed = number(s.seed);
      }
    }
    // Label, GosubReturn, Stop and End need no checks
  }

  private void analyzeExit(Exit statement) {
    if (statement.what == "SUB" || statement.what == "FUNCTION") {
      if (_scope.isMain || _scope.definition.isFunction != (statement.what == "FUNCTION")) {
        error(statement.position, "EXIT " ~ statement.what ~ " outside of a " ~ statement.what);
      }
    } else if (!_scope.loops.canFind(statement.what)) {
      error(statement.position, "EXIT " ~ statement.what ~ " outside of a " ~ statement.what ~ " loop");
    }
  }

  private void analyzeCall(ProcedureCall statement) {
    auto reference = statement.procedure;
    auto index = reference.name in _procedureIndexes;
    if (index is null) {
      error(reference.position, "Unknown statement or SUB " ~ reference.name);
      return;
    }
    if (_tree.procedures[*index].isFunction) {
      error(reference.position, reference.name ~ " is a FUNCTION, its result has to be used");
      return;
    }
    call(reference, *index);
  }

  private void analyzeDim(Dim statement) {
    if (statement.isShared && !_scope.isMain) {
      error(statement.position, "SHARED declarations belong into the main program");
      return;
    }
    foreach (ref declaration; statement.declarations) {
      foreach (ref bounds; declaration.bounds) {
        if (bounds.lower !is null) {
          bounds.lower = number(bounds.lower);
        }
        bounds.upper = number(bounds.upper);
      }
      if (!checkName(declaration.name, declaration.position)) {
        continue;
      }
      if (statement.isRedim && !declaration.isArray) {
        error(declaration.position, "REDIM needs an array");
        continue;
      }
      if (declaration.bounds.length > 8) {
        error(declaration.position, "Arrays can have at most 8 dimensions");
        continue;
      }

      auto found = declaration.name in (declaration.isArray ? _scope.arrays : _scope.scalars);
      auto symbol = found is null ? null : *found;
      if (symbol is null && statement.isRedim) {
        symbol = findArray(declaration.name);
      }
      if (symbol is null) {
        symbol = declaration.isArray ? addArray(declaration.name, declaration.type, declaration.position)
          : addScalar(declaration.name, declaration.type, declaration.position);
      } else if (symbol.isDeclared && !statement.isRedim) {
        error(declaration.position, declaration.name ~ " is already declared");
      } else if (symbol.type != declaration.type && (declaration.hasType || !statement.isRedim)) {
        error(declaration.position, declaration.name ~ " is already in use with another type");
      }
      symbol.isDeclared = true;
      symbol.isShared |= statement.isShared;
      checkRank(symbol, declaration.bounds.length, declaration.name, declaration.position);
      declaration.slot = symbol.slot;
      declaration.isLocal = symbol.isLocal;
    }
  }

  private void analyzeShared(SharedNames statement) {
    if (_scope.isMain) {
      error(statement.position, "SHARED is only allowed in a SUB or FUNCTION");
      return;
    }
    foreach (declaration; statement.declarations) {
      auto own = declaration.isArray ? _scope.arrays : _scope.scalars;
      auto shared_ = declaration.isArray ? _main.arrays : _main.scalars;
      auto symbol = declaration.name in shared_;
      if (declaration.name in own) {
        error(declaration.position, declaration.name ~ " is already in use in this procedure");
      } else if (symbol is null) {
        error(declaration.position, "The main program has no variable " ~ declaration.name);
      } else {
        symbol.isWritten = true;
        if (declaration.isArray) {
          _scope.arrays[declaration.name] = *symbol;
        } else {
          _scope.scalars[declaration.name] = *symbol;
        }
      }
    }
  }

  private void analyzeConstant(ConstantDefinition statement) {
    auto value = expression(statement.value);
    const isNumber = cast(NumberLiteral) value !is null;
    if (!isNumber && cast(TextLiteral) value is null) {
      error(statement.position, "The value of " ~ statement.name ~ " is not constant");
      return;
    }
    if (!checkName(statement.name, statement.position)) {
      return;
    }
    if (statement.name in _scope.scalars) {
      error(statement.position, statement.name ~ " is already in use as a variable");
      return;
    }
    if (requireSameKind(typeOfName(statement.name), value)) {
      _scope.constants[statement.name] = value;
    }
  }

  // Expressions

  private static bool isText(DataType type) {
    return type == DataType.text;
  }

  private bool requireSameKind(DataType expected, Expression value) {
    if (isText(expected) == isText(value.type)) {
      return true;
    }
    error(value.position, isText(expected) ? "Expected a string but found a number"
        : "Expected a number but found a string");
    return false;
  }

  private Expression number(Expression value) {
    value = expression(value);
    requireSameKind(DataType.number, value);
    return value;
  }

  private Expression expression(Expression value) {
    if (auto literal = cast(NumberLiteral) value) {
      return numberLiteral(literal.position, literal.value);
    }
    if (auto reference = cast(Reference) value) {
      return resolve(reference);
    }
    if (auto unary = cast(Unary) value) {
      unary.operand = number(unary.operand);
      unary.type = unary.operator == "NOT" ? DataType.integer : DataType.number;
      return fold(unary);
    }
    if (auto binary = cast(Binary) value) {
      binary.left = expression(binary.left);
      binary.right = expression(binary.right);
      return typeBinary(binary) ? fold(binary) : binary;
    }
    return value; // TextLiteral
  }

  private bool typeBinary(Binary binary) {
    binary.type = DataType.number;
    const bothText = isText(binary.left.type) && isText(binary.right.type);
    switch (binary.operator) {
      case "+":
        if (bothText) {
          binary.type = DataType.text;
          return true;
        }
        break;
      case "=", "<>", "<", "<=", ">", ">=":
        binary.type = DataType.integer;
        if (bothText) {
          return true;
        }
        break;
      case "AND", "OR", "XOR", "MOD":
        binary.type = DataType.integer;
        break;
      default:
    }
    if (isText(binary.left.type) != isText(binary.right.type)) {
      error(binary.position, "Type mismatch: '" ~ binary.operator ~ "' combines a string and a number");
      return false;
    }
    if (bothText) {
      error(binary.position, "'" ~ binary.operator ~ "' cannot be used with strings");
      return false;
    }
    return true;
  }

  /// Resolve a variable that gets a new value.
  private void target(Reference reference) {
    if (reference.hasParentheses) {
      if (checkName(reference.name, reference.position)) {
        element(reference);
      }
      return;
    }
    const isResult = !_scope.isMain && _scope.definition.isFunction && _scope.definition.name == reference.name;
    if (isResult || checkName(reference.name, reference.position)) {
      scalar(reference).isWritten = true;
    }
  }

  private Symbol scalar(Reference reference) {
    auto symbol = findScalar(reference.name);
    if (symbol is null) {
      symbol = addScalar(reference.name, typeOfName(reference.name), reference.position);
    }
    reference.kind = ReferenceKind.scalar;
    reference.type = symbol.type;
    reference.index = symbol.slot;
    reference.isLocal = symbol.isLocal;
    return symbol;
  }

  private void element(Reference reference) {
    reference.kind = ReferenceKind.element;
    if (reference.arguments.length == 0 || reference.arguments.length > 8) {
      error(reference.position, "Array " ~ reference.name ~ " needs 1 to 8 indexes");
    }
    foreach (ref argument; reference.arguments) {
      argument = number(argument);
    }
    arrayFor(reference, reference.arguments.length);
  }

  private Expression resolve(Reference reference) {
    const name = reference.name;
    if (!reference.hasParentheses) {
      if (auto constant = findConstant(name)) {
        if (auto literal = cast(NumberLiteral) constant) {
          return numberLiteral(reference.position, literal.value);
        }
        return new TextLiteral(reference.position, (cast(TextLiteral) constant).value);
      }
      if (findScalar(name) !is null) {
        scalar(reference);
        return reference;
      }
    }

    const builtin = findBuiltin(name);
    if (builtin >= 0) {
      callBuiltin(reference, builtin);
    } else if (auto index = name in _procedureIndexes) {
      if (_tree.procedures[*index].isFunction) {
        call(reference, *index);
      } else {
        error(reference.position, name ~ " is a SUB and has no result");
      }
    } else if (reference.hasParentheses) {
      element(reference);
    } else {
      scalar(reference);
    }
    return reference;
  }

  private void callBuiltin(Reference reference, int index) {
    const info = builtins[index];
    reference.kind = ReferenceKind.builtin;
    reference.index = index;
    reference.type = info.type;

    const count = reference.arguments.length;
    if (count < info.minArguments || count > info.parameters.length) {
      error(reference.position, info.name ~ " needs " ~ info.minArguments.to!string
          ~ (info.parameters.length != info.minArguments ? " to " ~ info.parameters.length.to!string : "")
          ~ " argument(s)");
      return;
    }
    // INSTR([start,] text, search)
    const parameters = index == Builtin.instr ? (count == 3 ? "NSS" : "SS") : info.parameters;
    foreach (i, ref argument; reference.arguments) {
      argument = expression(argument);
      if (parameters[i] != 'X') {
        requireSameKind(parameters[i] == 'S' ? DataType.text : DataType.number, argument);
      }
    }
  }

  private void call(Reference reference, int index) {
    auto procedure = _tree.procedures[index];
    reference.kind = ReferenceKind.procedure;
    reference.index = index;
    reference.type = procedure.type;
    if (reference.arguments.length != procedure.parameters.length) {
      error(reference.position, reference.name ~ " needs " ~ procedure.parameters.length.to!string
          ~ " argument(s), not " ~ reference.arguments.length.to!string);
      return;
    }
    foreach (i, ref argument; reference.arguments) {
      const parameter = procedure.parameters[i];
      if (!parameter.isArray) {
        argument = expression(argument);
        requireSameKind(parameter.type, argument);
        continue;
      }
      auto array = cast(Reference) argument;
      if (array is null || !array.hasParentheses || array.arguments.length) {
        error(argument.position, "Expected an array such as " ~ parameter.name ~ "()");
      } else if (checkName(array.name, array.position)) {
        array.kind = ReferenceKind.wholeArray;
        arrayFor(array, 0);
        if (array.type != parameter.type) {
          error(array.position, "The array " ~ array.name ~ " has another type than the parameter "
              ~ parameter.name);
        }
      }
    }
  }
}
