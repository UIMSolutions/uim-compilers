module uim.compilers.basic.domain.services.parser;

import std.algorithm : canFind;
import std.conv : to;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.types;

@safe:

/// Type given by the suffix of a name.
DataType typeOfName(string name) pure nothrow @nogc {
  switch (name[$ - 1]) {
    case '$': return DataType.text;
    case '%', '&': return DataType.integer;
    default: return DataType.number;
  }
}

/// Recursive descent parser. Reports errors and continues with the next line.
struct Parser {
  // Later phases walk the tree recursively. The server runs them on small
  // fiber stacks, so the height of the tree has to be bounded.
  private enum maxExpressionDepth = 200;
  private enum maxBlockDepth = 50;

  private static final class SyntaxError : Exception {
    Position position;

    this(Position position, string message) {
      super(message);
      this.position = position;
    }
  }

  private Token[] _tokens;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private size_t _expressionDepth;
  private size_t _blockDepth;
  private ProgramTree _tree;
  private Token[] _pendingNext; /// Outer variables of NEXT J, I

  this(Token[] tokens, DiagnosticBag diagnostics) {
    _tokens = tokens;
    _diagnostics = diagnostics;
  }

  /// Parse the whole program. The tree is only usable if no errors were reported.
  ProgramTree parse() {
    _tree = new ProgramTree;
    while (current.kind != TokenKind.eof) {
      _tree.statements ~= parseBlock();
      if (current.kind != TokenKind.eof || _pendingNext.length) {
        _diagnostics.error(current.position, blockEnd() ~ " without matching start");
        _pendingNext = null;
        skipLine();
      }
    }
    return _tree;
  }

  // Token access

  private ref const(Token) current() const return {
    return _tokens[_index];
  }

  private ref const(Token) following() const return {
    return _tokens[_index + 1 < $ ? _index + 1 : $ - 1];
  }

  private Token advance() {
    auto token = _tokens[_index];
    if (_index + 1 < _tokens.length) {
      _index++;
    }
    return token;
  }

  private bool acceptKeyword(string word) {
    if (current.isKeyword(word)) {
      advance();
      return true;
    }
    return false;
  }

  private bool acceptSymbol(string symbol) {
    if (current.isSymbol(symbol)) {
      advance();
      return true;
    }
    return false;
  }

  private void expectKeyword(string word) {
    if (!acceptKeyword(word)) {
      fail("Expected " ~ word ~ " but found " ~ describe(current));
    }
  }

  private void expectSymbol(string symbol) {
    if (!acceptSymbol(symbol)) {
      fail("Expected '" ~ symbol ~ "' but found " ~ describe(current));
    }
  }

  private Token expectIdentifier() {
    if (current.kind != TokenKind.identifier) {
      fail("Expected a name but found " ~ describe(current));
    }
    return advance();
  }

  private noreturn fail(string message) {
    throw new SyntaxError(current.position, message);
  }

  private static string describe(const Token token) {
    final switch (token.kind) {
      case TokenKind.eof, TokenKind.eol: return "the end of the line";
      case TokenKind.text: return "a string";
      case TokenKind.number, TokenKind.dataItem, TokenKind.identifier, TokenKind.keyword, TokenKind.symbol:
        return "'" ~ token.text ~ "'";
    }
  }

  private bool atStatementEnd() const {
    return current.kind == TokenKind.eol || current.kind == TokenKind.eof || current.isSymbol(":")
      || current.isKeyword("ELSE");
  }

  private void skipLine() {
    while (current.kind != TokenKind.eol && current.kind != TokenKind.eof) {
      advance();
    }
  }

  // Blocks

  /// Name of the block terminator at the current position, null for other tokens.
  private string blockEnd() const {
    if (_pendingNext.length) {
      return "NEXT";
    }
    if (current.kind == TokenKind.eof) {
      return "the end of the program";
    }
    if (current.kind != TokenKind.keyword) {
      return null;
    }
    switch (current.text) {
      case "ENDIF":
        return "END IF";
      case "ELSE", "ELSEIF", "NEXT", "WEND", "LOOP", "CASE":
        return current.text;
      case "END":
        if (following.kind == TokenKind.keyword) {
          switch (following.text) {
            case "IF": return "END IF";
            case "SELECT": return "END SELECT";
            case "SUB": return "END SUB";
            case "FUNCTION": return "END FUNCTION";
            default:
          }
        }
        return null;
      default:
        return null;
    }
  }

  private Statement[] parseBlock() {
    if (++_blockDepth > maxBlockDepth) {
      _blockDepth--;
      fail("Blocks are nested too deeply");
    }
    scope (exit) _blockDepth--;

    Statement[] statements;
    bool atLineStart = _index == 0 || _tokens[_index - 1].kind == TokenKind.eol;
    while (true) {
      if (_pendingNext.length) {
        return statements;
      }
      if (current.kind == TokenKind.eol) {
        advance();
        atLineStart = true;
        continue;
      }
      if (acceptSymbol(":")) {
        continue;
      }
      if (atLineStart) {
        atLineStart = false;
        if (auto label = parseLabel()) {
          statements ~= label;
          continue;
        }
      }
      if (blockEnd() !is null) {
        return statements;
      }

      const blockDepth = _blockDepth;
      try {
        if (auto statement = parseStatement()) {
          statements ~= statement;
        }
        if (!atStatementEnd && !_pendingNext.length) {
          fail("Expected the end of the statement but found " ~ describe(current));
        }
        if (current.isKeyword("ELSE") && !_pendingNext.length) {
          fail("ELSE without IF");
        }
      } catch (SyntaxError error) {
        _blockDepth = blockDepth;
        _expressionDepth = 0;
        _diagnostics.error(error.position, error.msg);
        skipLine();
        if (_diagnostics.isFull) {
          _index = _tokens.length - 1;
        }
      }
    }
  }

  private Label parseLabel() {
    const token = current;
    if (token.kind == TokenKind.number) {
      advance();
    } else if (token.kind == TokenKind.identifier && following.isSymbol(":")) {
      advance();
      advance();
    } else {
      return null;
    }
    auto label = make!Label(token.position);
    label.name = token.text;
    return label;
  }

  private void closeBlock(string expected, Position start) {
    if (blockEnd() != expected) {
      fail("Expected " ~ expected ~ " but found " ~ (blockEnd() !is null ? blockEnd() : describe(current))
        ~ " (block starts on line " ~ start.line.to!string ~ ")");
    }
    if (expected.length > 4 && expected[0 .. 4] == "END " && current.text == "END") {
      advance();
    }
    advance();
  }

  private static T make(T)(Position position) {
    auto statement = new T;
    statement.position = position;
    return statement;
  }

  // Statements

  /// Returns null for procedure definitions, which are collected in the tree.
  private Statement parseStatement() {
    const start = current.position;
    if (current.kind == TokenKind.identifier) {
      return parseAssignmentOrCall();
    }
    if (current.kind != TokenKind.keyword) {
      fail("Expected a statement but found " ~ describe(current));
    }

    const word = advance().text;
    switch (word) {
      case "LET":
        return parseAssignment(parseVariable());
      case "PRINT":
        return parsePrint(start);
      case "INPUT":
        return parseInput(start, false);
      case "LINE":
        expectKeyword("INPUT");
        return parseInput(start, true);
      case "IF":
        return parseIf(start);
      case "FOR":
        return parseFor(start);
      case "WHILE":
        return parseWhile(start);
      case "DO":
        return parseDo(start);
      case "SELECT":
        return parseSelect(start);
      case "GOTO", "GOSUB":
        auto jump = make!Jump(start);
        jump.isGosub = word == "GOSUB";
        jump.targets = [parseTarget()];
        return jump;
      case "ON":
        return parseOn(start);
      case "RETURN":
        return make!GosubReturn(start);
      case "EXIT":
        auto statement = make!Exit(start);
        if (current.kind != TokenKind.keyword
          || !["FOR", "DO", "WHILE", "SUB", "FUNCTION"].canFind(current.text)) {
          fail("Expected FOR, DO, WHILE, SUB or FUNCTION but found " ~ describe(current));
        }
        statement.what = advance().text;
        return statement;
      case "DIM", "REDIM":
        auto dim = make!Dim(start);
        dim.isRedim = word == "REDIM";
        dim.isShared = acceptKeyword("SHARED");
        do {
          dim.declarations ~= parseDeclaration(true);
        } while (acceptSymbol(","));
        return dim;
      case "SHARED":
        auto shared_ = make!SharedNames(start);
        do {
          shared_.declarations ~= parseDeclaration(false);
        } while (acceptSymbol(","));
        return shared_;
      case "CONST":
        auto constant = make!ConstantDefinition(start);
        constant.name = expectIdentifier().text;
        expectSymbol("=");
        constant.value = parseExpression();
        return constant;
      case "CALL":
        auto call = make!ProcedureCall(start);
        call.procedure = parseReference();
        return call;
      case "DATA":
        return parseData(start);
      case "READ":
        auto read = make!Read(start);
        do {
          read.targets ~= parseVariable();
        } while (acceptSymbol(","));
        return read;
      case "RESTORE":
        auto restore = make!Restore(start);
        if (!atStatementEnd) {
          restore.target = parseTarget();
        }
        return restore;
      case "SWAP":
        auto swap = make!Swap(start);
        swap.left = parseVariable();
        expectSymbol(",");
        swap.right = parseVariable();
        return swap;
      case "RANDOMIZE":
        auto randomize = make!Randomize(start);
        if (!atStatementEnd) {
          randomize.seed = parseExpression();
        }
        return randomize;
      case "STOP":
        return make!Stop(start);
      case "END":
        return make!End(start);
      case "SUB", "FUNCTION":
        parseProcedure(start, word == "FUNCTION");
        return null;
      default:
        throw new SyntaxError(start, "Unexpected " ~ word);
    }
  }

  private Statement parseAssignmentOrCall() {
    const start = current.position;
    auto reference = parseReference();
    if (current.isSymbol("=")) {
      return parseAssignment(reference);
    }

    auto call = make!ProcedureCall(start);
    call.procedure = reference;
    if (!reference.hasParentheses && !atStatementEnd) {
      do {
        reference.arguments ~= parseExpression();
      } while (acceptSymbol(","));
      reference.hasParentheses = true;
    }
    return call;
  }

  private Statement parseAssignment(Reference target) {
    auto assignment = make!Assignment(target.position);
    assignment.target = target;
    expectSymbol("=");
    assignment.value = parseExpression();
    return assignment;
  }

  private Statement parsePrint(Position start) {
    auto print = make!Print(start);
    while (!atStatementEnd) {
      if (acceptSymbol(";")) {
        print.items ~= PrintItem(PrintItemKind.separator);
      } else if (acceptSymbol(",")) {
        print.items ~= PrintItem(PrintItemKind.zone);
      } else if (current.isKeyword("TAB") || current.isKeyword("SPC")) {
        const kind = advance().text == "TAB" ? PrintItemKind.tab : PrintItemKind.spaces;
        expectSymbol("(");
        print.items ~= PrintItem(kind, parseExpression());
        expectSymbol(")");
      } else {
        print.items ~= PrintItem(PrintItemKind.expression, parseExpression());
      }
    }
    return print;
  }

  private Statement parseInput(Position start, bool isLineInput) {
    auto input = make!Input(start);
    input.isLineInput = isLineInput;
    if (!isLineInput) {
      input.prompt = "? ";
    }
    if (current.kind == TokenKind.text) {
      const text = advance().text;
      if (acceptSymbol(",")) {
        input.prompt = text;
      } else {
        expectSymbol(";");
        input.prompt = text ~ input.prompt;
      }
    }
    do {
      input.targets ~= parseVariable();
    } while (!isLineInput && acceptSymbol(","));
    return input;
  }

  private Statement parseIf(Position start) {
    auto statement = make!If(start);
    auto condition = parseExpression();
    if (current.isKeyword("GOTO")) {
      statement.branches = [IfBranch(condition, parseInlineBlock())];
      if (acceptKeyword("ELSE")) {
        statement.otherwise = parseInlineBlock();
      }
      return statement;
    }

    expectKeyword("THEN");
    if (current.kind != TokenKind.eol) {
      statement.branches = [IfBranch(condition, parseInlineBlock())];
      if (acceptKeyword("ELSE")) {
        statement.otherwise = parseInlineBlock();
      }
      return statement;
    }

    statement.branches = [IfBranch(condition, parseBlock())];
    while (acceptKeyword("ELSEIF")) {
      condition = parseExpression();
      expectKeyword("THEN");
      statement.branches ~= IfBranch(condition, parseBlock());
    }
    if (acceptKeyword("ELSE")) {
      statement.otherwise = parseBlock();
    }
    closeBlock("END IF", start);
    return statement;
  }

  /// Statements after THEN or ELSE on the same line. A plain number is a GOTO.
  private Statement[] parseInlineBlock() {
    if (++_blockDepth > maxBlockDepth) {
      fail("Blocks are nested too deeply");
    }
    scope (exit) _blockDepth--;

    if (current.kind == TokenKind.number) {
      auto jump = make!Jump(current.position);
      jump.targets = [parseTarget()];
      return [jump];
    }
    Statement[] statements;
    while (true) {
      if (acceptSymbol(":")) {
        continue;
      }
      if (atStatementEnd) {
        return statements;
      }
      if (blockEnd() !is null) {
        fail(blockEnd() ~ " is not allowed in a single-line IF");
      }
      if (current.isKeyword("SUB") || current.isKeyword("FUNCTION")) {
        fail("Procedures can only be defined at the top level");
      }
      statements ~= parseStatement();
      if (!atStatementEnd) {
        fail("Expected the end of the statement but found " ~ describe(current));
      }
    }
  }

  private Statement parseFor(Position start) {
    auto loop = make!For(start);
    const name = expectIdentifier();
    loop.variable = new Reference(name.position, name.text);
    expectSymbol("=");
    loop.from = parseExpression();
    expectKeyword("TO");
    loop.to = parseExpression();
    if (acceptKeyword("STEP")) {
      loop.step = parseExpression();
    }
    loop.statements = parseBlock();

    if (_pendingNext.length == 0) {
      closeBlock("NEXT", start);
      while (current.kind == TokenKind.identifier) {
        _pendingNext ~= advance();
        if (!acceptSymbol(",")) {
          break;
        }
        if (current.kind != TokenKind.identifier) {
          _pendingNext = null;
          fail("Expected a name but found " ~ describe(current));
        }
      }
    }
    if (_pendingNext.length) {
      const next = _pendingNext[0];
      _pendingNext = _pendingNext[1 .. $];
      if (next.text != name.text) {
        _pendingNext = null;
        throw new SyntaxError(next.position, "NEXT " ~ next.text ~ " does not match FOR " ~ name.text);
      }
    }
    return loop;
  }

  private Statement parseWhile(Position start) {
    auto loop = make!Loop(start);
    loop.isWhile = true;
    loop.before = LoopTest.whileTrue;
    loop.condition = parseExpression();
    loop.statements = parseBlock();
    closeBlock("WEND", start);
    return loop;
  }

  private LoopTest parseLoopTest(Loop loop) {
    if (!current.isKeyword("WHILE") && !current.isKeyword("UNTIL")) {
      return LoopTest.none;
    }
    const test = advance().text == "WHILE" ? LoopTest.whileTrue : LoopTest.untilTrue;
    if (loop.condition !is null) {
      fail("DO loops can only have one condition");
    }
    loop.condition = parseExpression();
    return test;
  }

  private Statement parseDo(Position start) {
    auto loop = make!Loop(start);
    loop.before = parseLoopTest(loop);
    loop.statements = parseBlock();
    closeBlock("LOOP", start);
    loop.after = parseLoopTest(loop);
    return loop;
  }

  private Statement parseSelect(Position start) {
    auto select = make!Select(start);
    expectKeyword("CASE");
    select.subject = parseExpression();
    while (current.kind == TokenKind.eol || current.isSymbol(":")) {
      advance();
    }
    while (acceptKeyword("CASE")) {
      CaseBranch branch;
      if (!acceptKeyword("ELSE")) {
        do {
          branch.tests ~= parseCaseTest();
        } while (acceptSymbol(","));
      }
      branch.statements = parseBlock();
      select.branches ~= branch;
      if (branch.tests.length == 0 && current.isKeyword("CASE")) {
        fail("CASE ELSE has to be the last case");
      }
    }
    closeBlock("END SELECT", start);
    return select;
  }

  private CaseTest parseCaseTest() {
    CaseTest test;
    test.operator = "=";
    if (acceptKeyword("IS")) {
      if (current.kind != TokenKind.symbol || !["=", "<>", "<", "<=", ">", ">="].canFind(current.text)) {
        fail("Expected a comparison but found " ~ describe(current));
      }
      test.operator = advance().text;
      test.first = parseExpression();
      return test;
    }
    test.first = parseExpression();
    if (acceptKeyword("TO")) {
      test.isRange = true;
      test.last = parseExpression();
    }
    return test;
  }

  private Statement parseOn(Position start) {
    auto jump = make!Jump(start);
    jump.selector = parseExpression();
    if (acceptKeyword("GOSUB")) {
      jump.isGosub = true;
    } else {
      expectKeyword("GOTO");
    }
    do {
      jump.targets ~= parseTarget();
    } while (acceptSymbol(","));
    return jump;
  }

  private string parseTarget() {
    if (current.kind != TokenKind.number && current.kind != TokenKind.identifier) {
      fail("Expected a label or line number but found " ~ describe(current));
    }
    return advance().text;
  }

  private Statement parseData(Position start) {
    auto data = make!Data(start);
    do {
      if (current.kind != TokenKind.text && current.kind != TokenKind.dataItem) {
        fail("Expected a value but found " ~ describe(current));
      }
      const token = advance();
      data.items ~= DataItem(token.text, token.kind == TokenKind.text);
    } while (acceptSymbol(","));
    return data;
  }

  private Declaration parseDeclaration(bool withBounds) {
    Declaration declaration;
    const name = expectIdentifier();
    declaration.position = name.position;
    declaration.name = name.text;
    declaration.type = typeOfName(name.text);
    if (acceptSymbol("(")) {
      declaration.isArray = true;
      if (withBounds) {
        do {
          Bounds bounds;
          bounds.upper = parseExpression();
          if (acceptKeyword("TO")) {
            bounds.lower = bounds.upper;
            bounds.upper = parseExpression();
          }
          declaration.bounds ~= bounds;
        } while (acceptSymbol(","));
      }
      expectSymbol(")");
    }
    declaration.hasType = parseType(name, declaration.type);
    return declaration;
  }

  private bool parseType(const Token name, ref DataType type) {
    if (!acceptKeyword("AS")) {
      return false;
    }
    if (typeOfName(name.text) != DataType.number) {
      fail("Names with a type suffix cannot be combined with AS");
    }
    if (current.kind == TokenKind.keyword) {
      switch (current.text) {
        case "INTEGER", "LONG":
          type = DataType.integer;
          advance();
          return true;
        case "SINGLE", "DOUBLE":
          type = DataType.number;
          advance();
          return true;
        case "STRING":
          type = DataType.text;
          advance();
          return true;
        default:
      }
    }
    fail("Expected INTEGER, LONG, SINGLE, DOUBLE or STRING but found " ~ describe(current));
  }

  private void parseProcedure(Position start, bool isFunction) {
    if (_blockDepth > 1) {
      fail("Procedures can only be defined at the top level");
    }
    auto procedure = new ProcedureDefinition;
    procedure.position = start;
    procedure.isFunction = isFunction;
    const name = expectIdentifier();
    procedure.name = name.text;
    procedure.type = typeOfName(name.text);
    if (acceptSymbol("(") && !acceptSymbol(")")) {
      do {
        const declaration = parseDeclaration(false);
        procedure.parameters ~= Parameter(declaration.position, declaration.name, declaration.type,
          declaration.isArray);
      } while (acceptSymbol(","));
      expectSymbol(")");
    }
    if (isFunction) {
      parseType(name, procedure.type);
    }
    // Registered first, so that errors in the body do not hide the name.
    _tree.procedures ~= procedure;
    procedure.statements = parseBlock();
    closeBlock(isFunction ? "END FUNCTION" : "END SUB", start);
  }

  // Expressions, from the lowest to the highest precedence

  private Expression parseExpression() {
    return parseBinary(0);
  }

  private static immutable string[][] _levels = [
    ["XOR"], ["OR"], ["AND"],
    ["NOT"], // prefix operator
    ["=", "<>", "<", "<=", ">", ">="],
    ["+", "-"], ["MOD"], ["\\"], ["*", "/"]
  ];

  private Expression parseBinary(size_t level) {
    if (level == _levels.length) {
      return parseSign();
    }
    if (_levels[level] == ["NOT"]) {
      if (current.isKeyword("NOT")) {
        const position = advance().position;
        enter();
        auto operand = parseBinary(level);
        _expressionDepth--;
        return limited(new Unary(position, "NOT", operand));
      }
      return parseBinary(level + 1);
    }

    auto left = parseBinary(level + 1);
    while ((current.kind == TokenKind.symbol || current.kind == TokenKind.keyword)
      && _levels[level].canFind(current.text)) {
      const operator = advance();
      left = limited(new Binary(operator.position, operator.text, left, parseBinary(level + 1)));
    }
    return left;
  }

  private Expression parseSign() {
    if (current.isSymbol("-") || current.isSymbol("+")) {
      const sign = advance();
      enter();
      auto operand = parseSign();
      _expressionDepth--;
      return sign.text == "+" ? operand : limited(new Unary(sign.position, "-", operand));
    }
    return parsePower();
  }

  private Expression parsePower() {
    auto left = parsePrimary();
    while (current.isSymbol("^")) {
      const position = advance().position;
      // The exponent may carry a sign: 2 ^ -1
      Expression right;
      if (acceptSymbol("-")) {
        right = new Unary(position, "-", parsePrimary());
      } else {
        acceptSymbol("+");
        right = parsePrimary();
      }
      left = limited(new Binary(position, "^", left, right));
    }
    return left;
  }

  private Expression parsePrimary() {
    const token = current;
    switch (token.kind) {
      case TokenKind.number:
        advance();
        return new NumberLiteral(token.position, token.number);
      case TokenKind.text:
        advance();
        return new TextLiteral(token.position, token.text);
      case TokenKind.identifier:
        return parseReference();
      default:
    }
    if (acceptSymbol("(")) {
      enter();
      auto expression = parseExpression();
      _expressionDepth--;
      expectSymbol(")");
      return expression;
    }
    fail("Expected an expression but found " ~ describe(current));
  }

  private Reference parseVariable() {
    if (current.kind != TokenKind.identifier) {
      fail("Expected a variable but found " ~ describe(current));
    }
    return parseReference();
  }

  private Reference parseReference() {
    const name = expectIdentifier();
    auto reference = new Reference(name.position, name.text);
    if (acceptSymbol("(")) {
      reference.hasParentheses = true;
      enter();
      if (!current.isSymbol(")")) {
        do {
          auto argument = parseExpression();
          reference.arguments ~= argument;
          if (argument.depth >= reference.depth) {
            reference.depth = argument.depth + 1;
          }
        } while (acceptSymbol(","));
      }
      _expressionDepth--;
      expectSymbol(")");
      limited(reference);
    }
    return reference;
  }

  private void enter() {
    if (++_expressionDepth > maxExpressionDepth) {
      fail("Expression is too complex");
    }
  }

  private Expression limited(Expression expression) {
    if (expression.depth > maxExpressionDepth) {
      throw new SyntaxError(expression.position, "Expression is too complex");
    }
    return expression;
  }
}
