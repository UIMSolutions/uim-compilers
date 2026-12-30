module uim.compilers.fortran.domain.services.parser;

import std.algorithm : among, canFind;
import std.conv : to;
import std.string : toUpper;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types;

@safe:

private class SyntaxError : Exception {
  this() pure nothrow {
    super(null);
  }
}

/**
 * Recursive descent parser.
 *
 * Fortran has no reserved words, so a statement is only taken as a keyword
 * statement after an assignment has been ruled out.
 */
struct Parser {
  private enum maxExpressionDepth = 100;
  private enum maxBlockDepth = 100;

  private Token[] _tokens;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private int _expressionDepth;
  private int _blockDepth;
  private Unit _unit;
  private Unit[] _procedures;
  private Unit[] _modules;
  private string _finishedLabel; /// Label that has just ended a labelled DO loop

  /// Params: tokens = result of the lexer, ends with `eof`
  this(Token[] tokens, DiagnosticBag diagnostics) {
    _tokens = tokens;
    _diagnostics = diagnostics;
  }

  ProgramTree parse() {
    auto tree = new ProgramTree;
    Unit main;
    while (current.kind != TokenKind.eof && !_diagnostics.isFull) {
      const position = current.position;
      if (atProcedure) {
        parseProcedure(null);
      } else if (current.isName("module") && peek.kind == TokenKind.name) {
        parseModule();
      } else {
        auto unit = parseProgram();
        if (main !is null) {
          _diagnostics.error(position, "There can only be one main program");
        }
        main = unit;
      }
    }
    if (main is null) {
      main = new Unit;
      main.position = Position(1, 1);
      main.name = "main";
      if (_procedures.length || _modules.length) {
        _diagnostics.error(main.position, "The main program is missing");
      }
    }
    tree.units = main ~ _procedures;
    tree.modules = _modules;
    return tree;
  }

  // Tokens

  private ref const(Token) current() const {
    return _tokens[_index];
  }

  private ref const(Token) peek(size_t offset = 1) const {
    const index = _index + offset;
    return _tokens[index < _tokens.length ? index : $ - 1];
  }

  private void advance() {
    if (_index + 1 < _tokens.length) {
      _index++;
    }
  }

  private bool acceptSymbol(string symbol) {
    if (!current.isSymbol(symbol)) {
      return false;
    }
    advance();
    return true;
  }

  private bool acceptName(string name) {
    if (!current.isName(name)) {
      return false;
    }
    advance();
    return true;
  }

  private void expectSymbol(string symbol) {
    if (!acceptSymbol(symbol)) {
      fail("Expected '" ~ symbol ~ "' but found " ~ describe(current));
    }
  }

  private string expectName(string what = "a name") {
    if (current.kind != TokenKind.name) {
      fail("Expected " ~ what ~ " but found " ~ describe(current));
    }
    const name = current.text;
    advance();
    return name;
  }

  private void expectEnd() {
    if (current.kind == TokenKind.eof) {
      return;
    }
    if (current.kind != TokenKind.eol) {
      fail("Expected the end of the statement but found " ~ describe(current));
    }
    advance();
  }

  private static string describe(const Token token) {
    switch (token.kind) {
      case TokenKind.eof: return "the end of the program";
      case TokenKind.eol: return "the end of the line";
      case TokenKind.text: return "a string";
      default: return "'" ~ token.text ~ "'";
    }
  }

  private noreturn fail(string message) {
    fail(current.position, message);
  }

  private noreturn fail(Position position, string message) {
    _diagnostics.error(position, message);
    throw new SyntaxError;
  }

  private void skipStatement() {
    while (!current.kind.among(TokenKind.eol, TokenKind.eof)) {
      advance();
    }
    advance();
  }

  /// Report errors in a part of a statement and continue after its line.
  private void guarded(scope void delegate() @safe action) {
    try {
      action();
    } catch (SyntaxError) {
      skipStatement();
    }
  }

  /// Offset behind the parentheses that open at an offset.
  private size_t skipParentheses(size_t offset) const {
    int level;
    while (true) {
      const token = peek(offset);
      if (token.kind.among(TokenKind.eol, TokenKind.eof)) {
        return offset;
      }
      if (token.isSymbol("(") || token.isSymbol("(/")) {
        level++;
      } else if (token.isSymbol(")") || token.isSymbol("/)")) {
        level--;
      }
      offset++;
      if (level == 0) {
        return offset;
      }
    }
  }

  private bool atAssignment() const {
    if (current.kind != TokenKind.name) {
      return false;
    }
    size_t offset = 1;
    while (peek(offset).isSymbol("(")) {
      offset = skipParentheses(offset);
    }
    return peek(offset).isSymbol("=");
  }

  // Program units

  private bool atProcedure() const {
    size_t offset;
    while (peek(offset).kind == TokenKind.name) {
      switch (peek(offset).text) {
        case "subroutine", "function":
          return peek(offset + 1).kind == TokenKind.name;
        case "recursive", "pure", "elemental", "impure", "integer", "real", "double", "precision", "logical",
          "character", "doubleprecision", "complex":
          offset++;
          if (peek(offset).isSymbol("(")) {
            offset = skipParentheses(offset);
          } else if (peek(offset).isSymbol("*")) {
            offset += 2;
          }
          break;
        default:
          return false;
      }
    }
    return false;
  }

  private Unit parseProgram() {
    auto unit = new Unit;
    unit.position = current.position;
    unit.name = "main";
    guarded({
      if (current.isName("program") && peek.kind == TokenKind.name) {
        advance();
        unit.name = expectName();
        expectEnd();
      }
    });
    parseUnitBody(unit, "end program");
    return unit;
  }

  private void parseModule() {
    auto unit = new Unit;
    unit.position = current.position;
    unit.kind = UnitKind.module_;
    _modules ~= unit;
    guarded({
      advance();
      unit.name = expectName();
      expectEnd();
    });
    parseUnitBody(unit, "end module");
    if (unit.statements.length) {
      _diagnostics.error(unit.statements[0].position, "Modules can only contain declarations and procedures");
    }
  }

  private void parseProcedure(Unit host) {
    auto unit = new Unit;
    unit.position = current.position;
    unit.host = host;
    _procedures ~= unit;
    guarded({
      while (!current.isName("subroutine") && !current.isName("function")) {
        if (!acceptName("recursive") && !acceptName("pure") && !acceptName("impure")) {
          if (current.isName("elemental")) {
            fail("ELEMENTAL procedures are not supported");
          }
          unit.resultType = parseTypeSpec();
          unit.hasResultType = true;
        }
      }
      unit.kind = current.isName("function") ? UnitKind.function_ : UnitKind.subroutine;
      advance();
      unit.name = expectName();
      if (acceptSymbol("(") && !acceptSymbol(")")) {
        do {
          const position = current.position;
          unit.parameters ~= Parameter(position, expectName("a parameter name"));
        } while (acceptSymbol(","));
        expectSymbol(")");
      }
      unit.resultName = unit.name;
      if (unit.kind == UnitKind.function_ && acceptName("result")) {
        expectSymbol("(");
        unit.resultName = expectName();
        expectSymbol(")");
      }
      expectEnd();
    });
    parseUnitBody(unit, unit.kind == UnitKind.function_ ? "end function" : "end subroutine");
  }

  private void parseUnitBody(Unit unit, string expected) {
    auto outer = _unit;
    _unit = unit;
    scope (exit) _unit = outer;

    parseSpecification();
    while (true) {
      unit.statements ~= parseBlock();
      const end = terminator();
      if (end == "end" || end == expected) {
        finishEnd(end, unit.name);
        return;
      }
      if (end == "contains") {
        skipStatement();
        if (unit.host !is null) {
          _diagnostics.error(unit.position, "Internal procedures cannot contain other procedures");
        } else if (!unit.kind.among(UnitKind.program, UnitKind.module_)) {
          _diagnostics.error(unit.position, "CONTAINS is only supported in the main program and in modules");
        }
        while (atProcedure && !_diagnostics.isFull) {
          parseProcedure(unit);
        }
        if (terminator() is null && current.kind != TokenKind.eof) {
          _diagnostics.error(current.position, "Expected a procedure or " ~ expected.toUpper ~ " after CONTAINS");
          skipStatement();
        }
        continue;
      }
      if (end is null) {
        _diagnostics.error(current.position, "Expected " ~ expected.toUpper ~ " but found " ~ describe(current)
            ~ " (unit starts on line " ~ unit.position.line.to!string ~ ")");
        return;
      }
      _diagnostics.error(current.position, end.toUpper ~ " without matching start");
      skipStatement();
      if (_diagnostics.isFull) {
        return;
      }
    }
  }

  /// Words that end a statement list, null for other statements.
  private string terminator() const {
    if (current.kind != TokenKind.name || atAssignment) {
      return null;
    }
    const next = peek;
    switch (current.text) {
      case "endif": return "end if";
      case "enddo": return "end do";
      case "endselect": return "end select";
      case "endmodule": return "end module";
      case "endprogram": return "end program";
      case "endsubroutine": return "end subroutine";
      case "endfunction": return "end function";
      case "elseif", "else": return "else";
      case "contains": return "contains";
      case "case": return "case";
      case "end":
        if (next.kind == TokenKind.name && next.text.among("if", "do", "select", "program", "module", "subroutine", "function")) {
          return "end " ~ next.text;
        }
        return next.kind == TokenKind.name ? null : "end";
      default: return null;
    }
  }

  /// Consume an END statement with an optional matching name.
  private void finishEnd(string end, string name) {
    guarded({
      if (current.text == "end" && end != "end") {
        advance();
      }
      advance();
      if (current.kind == TokenKind.name) {
        if (current.text != name) {
          fail("Expected the name '" ~ name ~ "' but found " ~ describe(current));
        }
        advance();
      }
      expectEnd();
    });
  }

  // Declarations

  private void parseSpecification() {
    while (!_diagnostics.isFull) {
      bool isSpecification = true;
      guarded({ isSpecification = parseSpecificationStatement(); });
      if (!isSpecification) {
        return;
      }
    }
  }

  private bool atTypeDeclaration() const {
    return current.kind == TokenKind.name && !atAssignment && !atProcedure
      && current.text.among("integer", "real", "double", "doubleprecision", "logical", "character", "complex", "type", "class") > 0;
  }

  private bool parseSpecificationStatement() {
    if (current.kind != TokenKind.name || atAssignment) {
      return false;
    }
    if (atTypeDeclaration) {
      parseDeclaration();
      return true;
    }
    switch (current.text) {
      case "implicit":
        advance();
        if (!acceptName("none")) {
          fail("Only IMPLICIT NONE is supported");
        }
        if (current.isSymbol("(")) {
          _index += skipParentheses(0);
        }
        _unit.isImplicitNone = true;
        break;
      case "use":
        parseUse();
        break;
      case "private", "public":
        const isPublic = current.text == "public";
        if (_unit.kind != UnitKind.module_) {
          fail(current.text.toUpper ~ " is only allowed in modules");
        }
        advance();
        if (current.kind == TokenKind.eol) {
          _unit.isPrivate = !isPublic;
        } else {
          acceptSymbol("::");
          do {
            _unit.visibility[expectName()] = isPublic;
          } while (acceptSymbol(","));
        }
        break;
      case "save":
        advance();
        if (current.kind == TokenKind.eol) {
          _unit.savesAll = true;
        } else {
          fail("Use the attribute SAVE in the declaration instead");
        }
        break;
      case "external", "intrinsic":
        advance();
        acceptSymbol("::");
        do {
          expectName();
        } while (acceptSymbol(","));
        break;
      case "parameter":
        advance();
        expectSymbol("(");
        do {
          Declaration item;
          item.position = current.position;
          item.name = expectName();
          item.isParameter = true;
          expectSymbol("=");
          item.initial = parseExpression();
          _unit.declarations ~= item;
        } while (acceptSymbol(","));
        expectSymbol(")");
        break;
      case "module":
        fail("Modules have to be defined outside of other units");
      case "dimension", "common", "data", "equivalence", "interface", "allocatable", "pointer", "namelist", "format":
        fail(current.text.toUpper ~ " statements are not supported");
      default:
        return false;
    }
    expectEnd();
    return true;
  }

  private void parseUse() {
    auto use = new Use;
    advance();
    if (acceptSymbol(",")) {
      expectName();
    }
    acceptSymbol("::");
    use.position = current.position;
    use.name = expectName("the name of a module");
    if (acceptSymbol(",")) {
      if (current.isName("only") && peek.isSymbol(":")) {
        _index += 2;
        use.hasOnly = true;
      }
      if (current.kind != TokenKind.eol) {
        do {
          const position = current.position;
          const name = expectName();
          if (acceptSymbol("=>")) {
            const original = expectName();
            use.names[name] = original;
            use.renamed[original] = true;
          } else if (use.hasOnly) {
            use.names[name] = name;
          } else {
            fail(position, "Expected ONLY or a new name such as 'a => b'");
          }
        } while (acceptSymbol(","));
      }
    }
    // The kind names of this standard module are accepted everywhere, because kinds have no effect
    if (use.name != "iso_fortran_env") {
      _unit.uses ~= use;
    }
  }

  private TypeSpec parseTypeSpec() {
    TypeSpec result;
    const position = current.position;
    switch (expectName("a type")) {
      case "integer": result.type = DataType.integer; break;
      case "real", "doubleprecision": result.type = DataType.real_; break;
      case "logical": result.type = DataType.logical; break;
      case "double":
        if (!acceptName("precision")) {
          fail("Expected PRECISION but found " ~ describe(current));
        }
        result.type = DataType.real_;
        break;
      case "character":
        result.type = DataType.text;
        result.length = parseTextLength();
        return result;
      case "complex": fail(position, "COMPLEX numbers are not supported");
      case "type", "class": fail(position, "Derived types are not supported");
      default: fail(position, "Expected a type");
    }
    // Kinds have no effect, all numbers use 64 bits
    if (acceptSymbol("*")) {
      if (current.kind != TokenKind.integer) {
        fail("Expected a size but found " ~ describe(current));
      }
      advance();
    } else if (current.isSymbol("(")) {
      _index += skipParentheses(0);
    }
    return result;
  }

  private TextLength parseTextLength() {
    TextLength result;
    if (acceptSymbol("*")) {
      if (acceptSymbol("(")) {
        result = parseLengthValue();
        expectSymbol(")");
      } else {
        result = TextLength(LengthKind.expression, parsePrimary());
      }
    } else if (acceptSymbol("(")) {
      do {
        if (current.isName("kind") && peek.isSymbol("=")) {
          _index += 2;
          parseExpression();
        } else {
          if (current.isName("len") && peek.isSymbol("=")) {
            _index += 2;
          }
          result = parseLengthValue();
        }
      } while (acceptSymbol(","));
      expectSymbol(")");
    }
    return result;
  }

  private TextLength parseLengthValue() {
    if (acceptSymbol("*")) {
      return TextLength(LengthKind.assumed);
    }
    if (acceptSymbol(":")) {
      return TextLength(LengthKind.deferred);
    }
    return TextLength(LengthKind.expression, parseExpression());
  }

  private void parseDeclaration() {
    Declaration common;
    common.hasType = true;
    common.type = parseTypeSpec();
    string visibility;
    while (acceptSymbol(",")) {
      const position = current.position;
      const attribute = expectName("an attribute");
      switch (attribute) {
        case "parameter": common.isParameter = true; break;
        case "allocatable": common.isAllocatable = true; break;
        case "save": common.isSaved = true; break;
        case "dimension": common.bounds = parseBounds(); break;
        case "private", "public":
          if (_unit.kind != UnitKind.module_) {
            fail(position, attribute.toUpper ~ " is only allowed in modules");
          }
          visibility = attribute;
          break;
        case "intent":
          expectSymbol("(");
          const word = expectName("IN, OUT or INOUT");
          if (word == "inout" || (word == "in" && acceptName("out"))) {
            common.intent = Intent.inout_;
          } else if (word == "in") {
            common.intent = Intent.in_;
          } else if (word == "out") {
            common.intent = Intent.out_;
          } else {
            fail(position, "Expected INTENT(IN), INTENT(OUT) or INTENT(INOUT)");
          }
          expectSymbol(")");
          break;
        case "external", "intrinsic", "target", "value", "volatile":
        default:
          fail(position, "The attribute " ~ attribute.toUpper ~ " is not supported");
      }
    }
    const hasColons = acceptSymbol("::");
    do {
      auto item = common;
      item.position = current.position;
      item.name = expectName();
      if (current.isSymbol("(")) {
        item.bounds = parseBounds();
      }
      if (common.type.type == DataType.text && current.isSymbol("*")) {
        item.type.length = parseTextLength();
      }
      if (current.isSymbol("=")) {
        if (!hasColons) {
          fail("An initial value needs '::' in the declaration");
        }
        advance();
        item.initial = parseExpression();
      }
      _unit.declarations ~= item;
      if (visibility.length) {
        _unit.visibility[item.name] = visibility == "public";
      }
    } while (acceptSymbol(","));
    expectEnd();
  }

  private Bounds[] parseBounds() {
    Bounds[] result;
    const position = current.position;
    expectSymbol("(");
    do {
      Bounds bounds;
      if (acceptSymbol("*")) {
        bounds.isAssumedSize = true;
      } else if (acceptSymbol(":")) {
        bounds.isOpen = true;
      } else {
        bounds.upper = parseExpression();
        if (acceptSymbol(":")) {
          bounds.lower = bounds.upper;
          bounds.upper = null;
          if (acceptSymbol("*")) {
            bounds.isAssumedSize = true;
          } else if (current.isSymbol(",") || current.isSymbol(")")) {
            bounds.isOpen = true;
          } else {
            bounds.upper = parseExpression();
          }
        }
      }
      result ~= bounds;
    } while (acceptSymbol(","));
    expectSymbol(")");
    if (result.length > 7) {
      fail(position, "Arrays can have at most 7 dimensions");
    }
    return result;
  }

  // Statements

  /// Parse until a word that ends the list. `untilLabel` ends it as well, including its statement.
  private Statement[] parseBlock(string untilLabel = null) {
    Statement[] result;
    if (++_blockDepth > maxBlockDepth) {
      _diagnostics.error(current.position, "The statements are nested too deeply");
      // Nothing useful can follow, so skip the rest of the program
      _index = _tokens.length - 1;
    }
    scope (exit) _blockDepth--;

    while (current.kind != TokenKind.eof && !_diagnostics.isFull) {
      string label;
      guarded({
        if (current.kind == TokenKind.integer) {
          auto item = make!Label;
          item.name = current.integer.to!string;
          label = item.name;
          result ~= item;
          advance();
        }
      });
      if (terminator() !is null) {
        if (label.length && label == untilLabel && terminator() == "end do") {
          finishEnd("end do", null);
          _finishedLabel = label;
        }
        break;
      }
      if (atProcedure) {
        if (_blockDepth > 1 || _unit.kind != UnitKind.program) {
          break;
        }
        _diagnostics.warning(current.position, "Internal procedures belong after CONTAINS");
        parseProcedure(_unit);
        continue;
      }
      _finishedLabel = null;
      guarded({
        if (auto statement = parseStatement()) {
          result ~= statement;
        }
      });
      if (untilLabel.length) {
        if (label == untilLabel) {
          _finishedLabel = label;
          break;
        }
        if (_finishedLabel == untilLabel) {
          _diagnostics.error(current.position, "Every DO loop needs its own label");
          break;
        }
      }
    }
    return result;
  }

  private T make(T)() {
    auto statement = new T;
    statement.position = current.position;
    return statement;
  }

  /// Returns null for statements without effect.
  private Statement parseStatement() {
    if (atAssignment) {
      return parseAssignment();
    }
    if (current.kind != TokenKind.name) {
      fail("Expected a statement but found " ~ describe(current));
    }
    string name;
    if (peek.isSymbol(":")) {
      name = current.text;
      _index += 2;
      if (!current.kind.among(TokenKind.name) || !current.text.among("do", "if", "select")) {
        fail("Expected DO, IF or SELECT CASE after the construct name");
      }
    }
    if (atTypeDeclaration) {
      fail("Declarations have to precede the executable statements");
    }
    switch (current.text) {
      case "if": return parseIf(name);
      case "do": return parseDo(name);
      case "select", "selectcase": return parseSelect(name);
      case "print": return parsePrint();
      case "write": return parseWrite();
      case "read": return parseRead();
      case "call": return parseCall();
      case "exit", "cycle": return parseLoopJump();
      case "goto", "go": return parseGoto();
      case "allocate", "deallocate": return parseAllocate();
      case "stop", "error": return parseStop();
      case "return":
        auto statement = make!Return;
        advance();
        expectEnd();
        return statement;
      case "continue":
        advance();
        expectEnd();
        return null;
      case "open", "close", "inquire", "rewind", "backspace", "endfile", "flush":
        fail(current.text.toUpper ~ ": files are not supported");
      case "where", "forall", "associate", "block", "nullify", "format", "entry", "include", "assign", "pause":
        fail(current.text.toUpper ~ " statements are not supported");
      case "implicit", "use", "save", "parameter", "external", "intrinsic", "dimension", "common", "data",
        "private", "public":
        fail("Declarations have to precede the executable statements");
      default:
        fail("Unknown statement '" ~ current.text ~ "'");
    }
  }

  private Assignment parseAssignment() {
    auto statement = make!Assignment;
    statement.target = parseVariable();
    expectSymbol("=");
    statement.value = parseExpression();
    expectEnd();
    return statement;
  }

  private Reference parseVariable() {
    if (current.kind != TokenKind.name) {
      fail("Expected a variable but found " ~ describe(current));
    }
    return parseReference();
  }

  /// Consume `end` if it is the current terminator, otherwise report it.
  private void expectTerminator(string end, string name, uint line) {
    if (terminator() != end) {
      _diagnostics.error(current.position, "Expected " ~ end.toUpper ~ " but found " ~ describe(current)
          ~ " (block starts on line " ~ line.to!string ~ ")");
      return;
    }
    finishEnd(end, name);
  }

  private Statement parseIf(string name) {
    auto statement = make!If;
    const line = current.position.line;
    advance();
    IfBranch branch;
    bool isBlock;
    bool failed;

    void parseCondition() {
      expectSymbol("(");
      branch.condition = parseExpression();
      expectSymbol(")");
    }

    try {
      parseCondition();
      if (acceptName("then")) {
        isBlock = true;
        expectEnd();
      }
    } catch (SyntaxError) {
      // Look for THEN, so that the block does not cause follow-up errors
      while (!current.kind.among(TokenKind.eol, TokenKind.eof)) {
        isBlock = current.isName("then");
        advance();
      }
      advance();
      failed = true;
    }
    if (!isBlock) {
      if (failed) {
        return null;
      }
      if (!atAssignment && current.kind == TokenKind.name && current.text.among("if", "do", "select", "end")) {
        fail("This statement is not allowed in a one-line IF");
      }
      if (auto action = parseStatement()) {
        branch.statements = [action];
      }
      statement.branches = [branch];
      return statement;
    }

    branch.statements = parseBlock();
    statement.branches = [branch];
    bool hasElse;
    while (terminator() == "else") {
      const position = current.position;
      const isElseIf = current.text == "elseif" || peek.isName("if");
      if (hasElse) {
        _diagnostics.error(position, "ELSE has to be the last branch");
      }
      branch = IfBranch.init;
      guarded({
        if (acceptName("else") && isElseIf) {
          advance();
        } else if (isElseIf) {
          advance();
        }
        if (isElseIf) {
          parseCondition();
          if (!acceptName("then")) {
            fail("Expected THEN but found " ~ describe(current));
          }
        }
        if (name.length) {
          acceptName(name);
        }
        expectEnd();
      });
      branch.statements = parseBlock();
      if (isElseIf) {
        statement.branches ~= branch;
      } else {
        hasElse = true;
        statement.otherwise = branch.statements;
      }
    }
    expectTerminator("end if", name, line);
    return statement;
  }

  private Statement parseDo(string name) {
    auto statement = make!Do;
    const line = current.position.line;
    statement.name = name;
    advance();
    string label;
    guarded({
      if (current.kind == TokenKind.integer) {
        label = current.integer.to!string;
        advance();
        acceptSymbol(",");
      }
      if (current.isName("while") && peek.isSymbol("(")) {
        advance();
        expectSymbol("(");
        statement.condition = parseExpression();
        expectSymbol(")");
      } else if (current.isName("concurrent")) {
        fail("DO CONCURRENT is not supported");
      } else if (current.kind != TokenKind.eol) {
        statement.variable = new Reference(current.position, expectName("a loop variable"));
        expectSymbol("=");
        parseLoopBounds(statement.from, statement.to, statement.step);
      }
      expectEnd();
    });
    statement.statements = parseBlock(label);
    if (label.length) {
      if (_finishedLabel != label) {
        _diagnostics.error(statement.position, "The label " ~ label ~ " that ends the DO loop is missing");
      }
    } else {
      expectTerminator("end do", name, line);
    }
    return statement;
  }

  private void parseLoopBounds(out Expression from, out Expression to, out Expression step) {
    from = parseExpression();
    expectSymbol(",");
    to = parseExpression();
    if (acceptSymbol(",")) {
      step = parseExpression();
    }
  }

  private Statement parseSelect(string name) {
    auto statement = make!Select;
    const line = current.position.line;
    guarded({
      if (acceptName("select") && !acceptName("case")) {
        fail("Expected CASE but found " ~ describe(current));
      } else {
        acceptName("selectcase");
      }
      expectSymbol("(");
      statement.subject = parseExpression();
      expectSymbol(")");
      expectEnd();
    });
    if (parseBlock().length) {
      _diagnostics.error(statement.position, "Expected CASE after SELECT CASE");
    }
    bool hasDefault;
    while (terminator() == "case") {
      CaseBranch branch;
      guarded({
        advance();
        if (current.isName("default")) {
          if (hasDefault) {
            fail("There can only be one CASE DEFAULT");
          }
          advance();
          hasDefault = true;
          branch.isDefault = true;
        } else {
          expectSymbol("(");
          do {
            branch.tests ~= parseCaseTest();
          } while (acceptSymbol(","));
          expectSymbol(")");
        }
        if (name.length) {
          acceptName(name);
        }
        expectEnd();
      });
      branch.statements = parseBlock();
      statement.branches ~= branch;
    }
    expectTerminator("end select", name, line);
    return statement;
  }

  private CaseTest parseCaseTest() {
    CaseTest test;
    if (!current.isSymbol(":")) {
      test.first = parseExpression();
    }
    if (acceptSymbol(":")) {
      test.isRange = true;
      if (!current.isSymbol(",") && !current.isSymbol(")")) {
        test.last = parseExpression();
      }
    }
    return test;
  }

  private Statement parseCall() {
    auto statement = make!Call;
    advance();
    statement.procedure = parseVariable();
    expectEnd();
    return statement;
  }

  private Statement parseLoopJump() {
    auto statement = make!LoopJump;
    statement.isCycle = current.text == "cycle";
    advance();
    if (current.kind == TokenKind.name) {
      statement.name = expectName();
    }
    expectEnd();
    return statement;
  }

  private Statement parseGoto() {
    auto statement = make!Goto;
    if (current.text == "go" && !peek.isName("to")) {
      fail("Unknown statement 'go'");
    }
    _index += current.text == "go" ? 2 : 1;
    if (current.kind != TokenKind.integer) {
      fail("Expected a label but found " ~ describe(current));
    }
    statement.target = current.integer.to!string;
    advance();
    expectEnd();
    return statement;
  }

  private Statement parseAllocate() {
    auto statement = make!Allocate;
    statement.isDeallocate = current.text == "deallocate";
    advance();
    expectSymbol("(");
    do {
      if (peek.isSymbol("=")) {
        fail("The option " ~ current.text.toUpper ~ " is not supported");
      }
      statement.positions ~= current.position;
      statement.names ~= expectName();
      Bounds[] bounds;
      if (!statement.isDeallocate) {
        if (!current.isSymbol("(")) {
          fail("Expected the size of the array but found " ~ describe(current));
        }
        const position = current.position;
        bounds = parseBounds();
        foreach (item; bounds) {
          if (item.upper is null) {
            fail(position, "ALLOCATE needs the size of every dimension");
          }
        }
      }
      statement.bounds ~= bounds;
    } while (acceptSymbol(","));
    expectSymbol(")");
    expectEnd();
    return statement;
  }

  private Statement parseStop() {
    auto statement = make!Stop;
    if (acceptName("error")) {
      statement.isError = true;
    }
    if (!acceptName("stop")) {
      fail("Expected STOP but found " ~ describe(current));
    }
    if (current.kind != TokenKind.eol) {
      statement.code = parseExpression();
    }
    expectEnd();
    return statement;
  }

  // Input and output

  private Statement parsePrint() {
    auto statement = make!Print;
    advance();
    if (!acceptSymbol("*")) {
      statement.format = parseFormat();
    }
    if (acceptSymbol(",")) {
      statement.items = parseItems();
    }
    expectEnd();
    return statement;
  }

  private Expression parseFormat() {
    if (current.kind == TokenKind.integer) {
      fail("FORMAT statements are not supported, use a string as the format");
    }
    return parseExpression();
  }

  /// Control list of READ and WRITE
  private void parseControls(string statement, out Expression unit, out Expression format,
    scope bool delegate(string name) @safe parseOption) {
    size_t position;
    bool hasFormat;
    expectSymbol("(");
    do {
      if (current.kind == TokenKind.name && peek.isSymbol("=")) {
        const start = current.position;
        const name = current.text;
        _index += 2;
        if (name == "unit") {
          unit = parseUnit();
        } else if (name == "fmt") {
          format = acceptSymbol("*") ? null : parseFormat();
          hasFormat = true;
        } else if (!parseOption(name)) {
          fail(start, "The option " ~ name.toUpper ~ " is not supported");
        }
      } else if (position == 0) {
        unit = parseUnit();
      } else if (position == 1) {
        format = acceptSymbol("*") ? null : parseFormat();
        hasFormat = true;
      } else {
        fail("Expected an option but found " ~ describe(current));
      }
      position++;
    } while (acceptSymbol(","));
    expectSymbol(")");
    if (!hasFormat) {
      fail(statement ~ " needs a format, for example " ~ statement ~ "(*, *)");
    }
  }

  /// Returns null for the console and a variable for internal files.
  private Expression parseUnit() {
    if (acceptSymbol("*")) {
      return null;
    }
    if (current.kind == TokenKind.integer) {
      if (!current.integer.among(5, 6)) {
        fail("Files are not supported, use * as the unit");
      }
      advance();
      return null;
    }
    if (current.isName("output_unit") || current.isName("input_unit")) {
      advance();
      return null;
    }
    return parseVariable();
  }

  private Statement parseWrite() {
    auto statement = make!Print;
    advance();
    parseControls("WRITE", statement.target, statement.format, (string name) {
      if (name != "advance") {
        return false;
      }
      if (current.kind != TokenKind.text || !current.text.toUpper.among("NO", "YES")) {
        fail("Expected 'NO' or 'YES' but found " ~ describe(current));
      }
      statement.isUnfinished = current.text.toUpper == "NO";
      advance();
      return true;
    });
    if (!current.kind.among(TokenKind.eol, TokenKind.eof)) {
      acceptSymbol(",");
      statement.items = parseItems();
    }
    expectEnd();
    return statement;
  }

  private Statement parseRead() {
    auto statement = make!Read;
    advance();
    Expression format;
    const position = current.position;
    if (current.isSymbol("(")) {
      parseControls("READ", statement.source, format, (string name) {
        if (name != "iostat") {
          return false;
        }
        statement.status = parseVariable();
        return true;
      });
      if (!current.kind.among(TokenKind.eol, TokenKind.eof)) {
        acceptSymbol(",");
        statement.items = parseItems();
      }
    } else {
      if (!acceptSymbol("*")) {
        format = parseFormat();
      }
      if (acceptSymbol(",")) {
        statement.items = parseItems();
      }
    }
    if (format !is null) {
      const literal = cast(Literal) format;
      if (literal is null || literal.type != DataType.text || literal.value.text.toUpper != "(A)") {
        fail(position, "READ only supports the formats * and '(A)'");
      }
      statement.readsLines = true;
    }
    expectEnd();
    return statement;
  }

  private Expression[] parseItems() {
    Expression[] result;
    do {
      result ~= parseItem();
    } while (acceptSymbol(","));
    return result;
  }

  /// Expression or implied DO loop
  private Expression parseItem() {
    if (current.isSymbol("(") && isImpliedDo) {
      if (++_expressionDepth > maxExpressionDepth) {
        fail("The expression is too complex");
      }
      scope (exit) _expressionDepth--;
      auto loop = new ImpliedDo(current.position);
      advance();
      while (!(current.kind == TokenKind.name && peek.isSymbol("="))) {
        loop.items ~= parseItem();
        enclose(loop, loop.items[$ - 1]);
        expectSymbol(",");
      }
      loop.variable = new Reference(current.position, expectName());
      expectSymbol("=");
      parseLoopBounds(loop.from, loop.to, loop.step);
      expectSymbol(")");
      return loop;
    }
    return parseExpression();
  }

  /// Is there a `, name =` directly inside of the parentheses?
  private bool isImpliedDo() const {
    int level;
    for (size_t offset; ; offset++) {
      const token = peek(offset);
      if (token.kind.among(TokenKind.eol, TokenKind.eof)) {
        return false;
      }
      if (token.isSymbol("(") || token.isSymbol("(/") || token.isSymbol("[")) {
        level++;
      } else if (token.isSymbol(")") || token.isSymbol("/)") || token.isSymbol("]")) {
        if (--level == 0) {
          return false;
        }
      } else if (level == 1 && token.isSymbol(",") && peek(offset + 1).kind == TokenKind.name
        && peek(offset + 2).isSymbol("=")) {
        return true;
      }
    }
  }

  // Expressions, from the weakest to the strongest operator

  private Expression parseExpression() {
    if (++_expressionDepth > maxExpressionDepth) {
      fail("The expression is too complex");
    }
    scope (exit) _expressionDepth--;
    return parseBinary(0);
  }

  private static immutable string[][] levels = [
    [".eqv.", ".neqv."], [".or."], [".and."], [".not."], ["==", "/=", "<", "<=", ">", ">="], ["//"], ["+", "-"],
    ["*", "/"]
  ];

  private T checkDepth(T)(T expression) {
    if (expression.depth > maxExpressionDepth * 2) {
      fail(expression.position, "The expression is too complex");
    }
    return expression;
  }

  private Expression parseBinary(size_t level) {
    if (level == levels.length) {
      return parsePower();
    }
    const position = current.position;
    if (levels[level][0] == ".not.") {
      size_t count;
      while (acceptSymbol(".not.")) {
        count++;
      }
      auto operand = parseBinary(level + 1);
      foreach (i; 0 .. count) {
        operand = checkDepth(new Unary(position, ".not.", operand));
      }
      return operand;
    }

    Expression left;
    if (levels[level][0] == "+" && (current.isSymbol("+") || current.isSymbol("-"))) {
      // The sign is weaker than `*`: -a * b is -(a * b)
      left = parseSigned(() => parseBinary(level + 1));
    } else {
      left = parseBinary(level + 1);
    }
    while (current.kind == TokenKind.symbol && levels[level].canFind(current.text)) {
      const operator = current.text;
      const start = current.position;
      advance();
      left = checkDepth(new Binary(start, operator, left, parseBinary(level + 1)));
      if (operator.among("==", "/=", "<", "<=", ">", ">=")) {
        break;
      }
    }
    return left;
  }

  private Expression parseSigned(scope Expression delegate() @safe parseOperand) {
    const position = current.position;
    bool isNegative;
    while (current.isSymbol("+") || current.isSymbol("-")) {
      isNegative ^= current.text == "-";
      advance();
    }
    auto operand = parseOperand();
    return isNegative ? checkDepth(new Unary(position, "-", operand)) : operand;
  }

  private Expression parsePower() {
    if (current.isSymbol("+") || current.isSymbol("-")) {
      // a * -b is a common extension
      return parseSigned(&parsePower);
    }
    auto base = parsePrimary();
    if (!current.isSymbol("**")) {
      return base;
    }
    const position = current.position;
    advance();
    if (++_expressionDepth > maxExpressionDepth) {
      fail("The expression is too complex");
    }
    scope (exit) _expressionDepth--;
    return checkDepth(new Binary(position, "**", base, parsePower()));
  }

  private Expression parsePrimary() {
    const token = current;
    switch (token.kind) {
      case TokenKind.integer:
        advance();
        return new Literal(token.position, DataType.integer, Value.of(token.integer));
      case TokenKind.real_:
        advance();
        return new Literal(token.position, DataType.real_, Value.of(token.real_));
      case TokenKind.logical:
        advance();
        return new Literal(token.position, DataType.logical, Value.of(token.integer));
      case TokenKind.text:
        advance();
        return new Literal(token.position, DataType.text, Value.of(token.text));
      case TokenKind.name:
        return parseReference();
      default:
        break;
    }
    if (acceptSymbol("(")) {
      auto inner = parseExpression();
      if (current.isSymbol(",")) {
        fail("COMPLEX numbers are not supported");
      }
      expectSymbol(")");
      return inner;
    }
    if (token.isSymbol("[") || token.isSymbol("(/")) {
      const end = token.isSymbol("[") ? "]" : "/)";
      auto constructor = new ArrayConstructor(token.position);
      advance();
      if (current.isSymbol(end)) {
        fail("Empty array constructors are not supported");
      }
      constructor.items = parseItems();
      foreach (item; constructor.items) {
        enclose(constructor, item);
      }
      expectSymbol(end);
      return constructor;
    }
    fail("Expected an expression but found " ~ describe(current));
  }

  private Reference parseReference() {
    auto reference = new Reference(current.position, expectName());
    if (acceptSymbol("(")) {
      reference.hasParentheses = true;
      if (!acceptSymbol(")")) {
        do {
          if (current.kind == TokenKind.name && peek.isSymbol("=")) {
            if (!current.text.among("kind", "dim")) {
              fail("Keyword arguments are not supported");
            }
            const isKind = current.text == "kind";
            _index += 2;
            auto value = parseExpression();
            if (!isKind) {
              reference.arguments ~= value;
            }
          } else {
            reference.arguments ~= parseArgument();
          }
        } while (acceptSymbol(","));
        expectSymbol(")");
      }
      if (current.isSymbol("(")) {
        // Substring of an array element
        const position = current.position;
        advance();
        reference.range = cast(Range) parseArgument();
        if (reference.range is null || reference.range.step !is null) {
          fail(position, "Expected a substring range such as (1:3)");
        }
        expectSymbol(")");
      }
    }
    if (current.isSymbol("%")) {
      fail("Derived types are not supported");
    }
    foreach (argument; reference.arguments) {
      enclose(reference, argument);
    }
    if (reference.range !is null) {
      enclose(reference, reference.range);
    }
    return reference;
  }

  private void enclose(Expression outer, Expression inner) {
    if (inner.depth >= outer.depth) {
      outer.depth = inner.depth + 1;
      checkDepth(outer);
    }
  }

  /// Expression or range with an optional step
  private Expression parseArgument() {
    const position = current.position;
    Expression first;
    bool atColon() {
      return current.isSymbol(":") || current.isSymbol("::");
    }

    if (!atColon) {
      first = parseExpression();
      if (!atColon) {
        return first;
      }
    }
    auto range = new Range(position);
    range.from = first;
    // The lexer reads `::` as a single symbol
    bool hasStep = acceptSymbol("::");
    if (!hasStep) {
      advance();
      if (!current.isSymbol(")") && !current.isSymbol(",") && !current.isSymbol(":")) {
        range.to = parseExpression();
      }
      hasStep = acceptSymbol(":");
    }
    if (hasStep) {
      range.step = parseExpression();
      enclose(range, range.step);
    }
    if (range.from !is null) {
      enclose(range, range.from);
    }
    if (range.to !is null) {
      enclose(range, range.to);
    }
    return range;
  }
}
