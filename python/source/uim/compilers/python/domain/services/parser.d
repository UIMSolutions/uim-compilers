module uim.compilers.python.domain.services.parser;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.fields;
import uim.compilers.python.domain.services.lexer;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.types;

@safe:

/// Thrown to leave a statement that cannot be parsed. The error is already recorded.
private final class ParseFailure : Exception {
  this() pure nothrow {
    super("Syntax error");
  }
}

/// Recursive descent parser with precedence climbing for binary operators.
struct Parser {
  /// Limits of the syntax tree. Later stages walk it recursively.
  private enum maxNesting = 100;
  private enum maxHeight = 1000;

  private Token[] _tokens;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private int _nesting;
  private int _height; /// Upper bound for the height of the expressions parsed so far

  this(Token[] tokens, DiagnosticBag diagnostics) {
    _tokens = tokens;
    _diagnostics = diagnostics;
  }

  ProgramTree parse() {
    auto tree = new ProgramTree;
    while (current.kind != TokenKind.eof && !_diagnostics.isFull) {
      try {
        if (current.kind == TokenKind.indent) {
          fail("Unexpected indentation");
        }
        parseStatement(tree.body);
      } catch (ParseFailure) {
        recover();
      }
    }
    return tree;
  }

  // Tokens

  private ref Token current() return {
    return _tokens[_index];
  }

  private Token next() {
    auto token = _tokens[_index];
    if (_index + 1 < _tokens.length) {
      _index++;
    }
    return token;
  }

  private Token peek() {
    return _tokens[_index + 1 < _tokens.length ? _index + 1 : _index];
  }

  private bool acceptSymbol(string symbol) {
    if (current.isSymbol(symbol)) {
      next();
      return true;
    }
    return false;
  }

  private bool acceptKeyword(string word) {
    if (current.isKeyword(word)) {
      next();
      return true;
    }
    return false;
  }

  private void expectSymbol(string symbol) {
    if (!acceptSymbol(symbol)) {
      failExpected("'" ~ symbol ~ "'");
    }
  }

  private void expectKeyword(string word) {
    if (!acceptKeyword(word)) {
      failExpected("'" ~ word ~ "'");
    }
  }

  private string expectName() {
    if (current.kind != TokenKind.identifier) {
      failExpected("a name");
    }
    return next().text;
  }

  private void failExpected(string expected) {
    fail("Expected " ~ expected ~ " but found " ~ describe(current));
  }

  private static string describe(Token token) {
    final switch (token.kind) {
      case TokenKind.eof: return "the end of the program";
      case TokenKind.newline: return "the end of the line";
      case TokenKind.indent: return "an indented block";
      case TokenKind.dedent: return "the end of the block";
      case TokenKind.integer, TokenKind.floating: return "a number";
      case TokenKind.text, TokenKind.formatText: return "a string";
      case TokenKind.identifier, TokenKind.keyword, TokenKind.symbol: return "'" ~ token.text ~ "'";
    }
  }

  private void fail(string message) {
    failAt(current.position, message);
  }

  private void failAt(Position position, string message) {
    _diagnostics.error(position, message);
    throw new ParseFailure;
  }

  /// Skip the rest of the broken line together with a block that belongs to it.
  private void recover() {
    while (current.kind != TokenKind.newline && current.kind != TokenKind.eof
      && current.kind != TokenKind.indent && current.kind != TokenKind.dedent) {
      next();
    }
    if (current.kind == TokenKind.newline || current.kind == TokenKind.dedent) {
      next();
    }
    if (current.kind == TokenKind.indent) {
      int depth;
      do {
        depth += current.kind == TokenKind.indent ? 1 : current.kind == TokenKind.dedent ? -1 : 0;
        next();
      } while (depth > 0 && current.kind != TokenKind.eof);
    }
  }

  private void enter() {
    if (++_nesting > maxNesting) {
      _nesting = 0;
      fail("The program is nested too deeply");
    }
  }

  private void leave() {
    if (_nesting > 0) {
      _nesting--;
    }
  }

  private T create(T)(Position position) {
    auto node = new T;
    node.position = position;
    return node;
  }

  // Statements

  private void parseStatement(ref Statement[] target) {
    enter();
    scope (exit) leave();
    _height = 0;
    const position = current.position;
    if (current.kind == TokenKind.keyword) {
      switch (current.text) {
        case "if": target ~= parseIf(); return;
        case "while": target ~= parseWhile(); return;
        case "for": target ~= parseFor(); return;
        case "try": target ~= parseTry(); return;
        case "with": target ~= parseWith(); return;
        case "def": target ~= parseFunction(null); return;
        case "class": target ~= parseClass(null); return;
        case "async", "await": fail("Asynchronous code is not supported"); break;
        default:
      }
    } else if (current.isSymbol("@")) {
      Expression[] decorators;
      while (acceptSymbol("@")) {
        decorators ~= parseNamed();
        expectNewline();
      }
      if (current.isKeyword("class")) {
        target ~= parseClass(decorators);
      } else if (current.isKeyword("def")) {
        target ~= parseFunction(decorators);
      } else {
        failExpected("a function or class");
      }
      return;
    }

    do {
      if (current.kind == TokenKind.newline) {
        break;
      }
      target ~= parseSimple();
    } while (acceptSymbol(";"));
    if (current.isSymbol(":")) {
      failAt(position, "Unexpected ':', this is not the start of a supported block");
    }
    expectNewline();
  }

  private void expectNewline() {
    if (current.kind != TokenKind.newline && current.kind != TokenKind.eof) {
      failExpected("the end of the line");
    }
    next();
  }

  private Statement[] parseBlock() {
    Statement[] result;
    expectSymbol(":");
    if (current.kind != TokenKind.newline) {
      do {
        if (current.kind == TokenKind.newline) {
          break;
        }
        result ~= parseSimple();
      } while (acceptSymbol(";"));
      expectNewline();
      return result;
    }
    next();
    if (current.kind != TokenKind.indent) {
      failExpected("an indented block");
    }
    next();
    while (current.kind != TokenKind.dedent && current.kind != TokenKind.eof && !_diagnostics.isFull) {
      const nesting = _nesting;
      try {
        if (current.kind == TokenKind.indent) {
          fail("Unexpected indentation");
        }
        parseStatement(result);
      } catch (ParseFailure) {
        _nesting = nesting;
        recover();
      }
    }
    if (current.kind == TokenKind.dedent) {
      next();
    }
    return result;
  }

  private Statement parseSimple() {
    const position = current.position;
    if (current.kind == TokenKind.keyword) {
      switch (current.text) {
        case "pass": next(); return create!PassStatement(position);
        case "break": next(); return create!BreakStatement(position);
        case "continue": next(); return create!ContinueStatement(position);
        case "return":
          next();
          auto result = create!ReturnStatement(position);
          if (!isEndOfSimple) {
            result.value = parseExpressionList();
          }
          return result;
        case "raise":
          next();
          auto raise = create!RaiseStatement(position);
          if (!isEndOfSimple) {
            raise.exception = parseTest();
            if (acceptKeyword("from")) {
              raise.cause = parseTest();
            }
          }
          return raise;
        case "global", "nonlocal":
          auto scope_ = create!ScopeStatement(position);
          scope_.isGlobal = next().text == "global";
          do {
            scope_.names ~= expectName();
          } while (acceptSymbol(","));
          return scope_;
        case "del":
          next();
          auto delete_ = create!DeleteStatement(position);
          auto target = parseExpressionList();
          auto sequence = cast(SequenceExpression) target;
          delete_.targets = sequence !is null ? sequence.items : [target];
          foreach (item; delete_.targets) {
            if (!cast(NameExpression) item && !cast(AttributeExpression) item && !cast(IndexExpression) item) {
              failAt(item.position, "This expression cannot be deleted");
            }
          }
          return delete_;
        case "assert":
          next();
          auto assertion = create!AssertStatement(position);
          assertion.condition = parseTest();
          if (acceptSymbol(",")) {
            assertion.message = parseTest();
          }
          return assertion;
        case "import", "from":
          return parseImport();
        default:
      }
    }
    return parseAssignment();
  }

  private bool isEndOfSimple() {
    return current.kind == TokenKind.newline || current.kind == TokenKind.eof || current.isSymbol(";");
  }

  private Statement parseImport() {
    auto result = create!ImportStatement(current.position);
    if (next().text == "import") {
      do {
        const name = expectName();
        if (current.isSymbol(".")) {
          fail("Packages are not supported");
        }
        result.items ~= ImportItem(name, acceptKeyword("as") ? expectName() : name);
      } while (acceptSymbol(","));
      return result;
    }
    result.from = expectName();
    if (current.isSymbol(".")) {
      fail("Packages are not supported");
    }
    expectKeyword("import");
    if (current.isSymbol("*")) {
      fail("'import *' is not supported, please list the names");
    }
    const hasParentheses = acceptSymbol("(");
    do {
      if (hasParentheses && current.isSymbol(")")) {
        break;
      }
      const name = expectName();
      result.items ~= ImportItem(name, acceptKeyword("as") ? expectName() : name);
    } while (acceptSymbol(","));
    if (hasParentheses) {
      expectSymbol(")");
    }
    return result;
  }

  private Statement parseAssignment() {
    const position = current.position;
    auto first = parseExpressionList();

    if (acceptSymbol(":")) {
      if (!cast(NameExpression) first && !cast(AttributeExpression) first && !cast(IndexExpression) first) {
        failAt(position, "Unexpected ':'");
      }
      parseTest(); // Annotations are checked, but have no effect
      if (acceptSymbol("=")) {
        auto assign = create!AssignStatement(position);
        assign.targets = [first];
        assign.value = parseExpressionList();
        return assign;
      }
      auto declaration = create!DeclarationStatement(position);
      declaration.target = first;
      return declaration;
    }

    if (current.isSymbol("=")) {
      auto assign = create!AssignStatement(position);
      auto value = first;
      while (acceptSymbol("=")) {
        checkTarget(value);
        assign.targets ~= value;
        value = parseExpressionList();
      }
      assign.value = value;
      return assign;
    }

    BinaryOperator operator;
    if (current.kind == TokenKind.symbol && current.text.length > 1 && current.text[$ - 1] == '='
      && findOperator(current.text[0 .. $ - 1], operator)) {
      if (!cast(NameExpression) first && !cast(AttributeExpression) first && !cast(IndexExpression) first) {
        failAt(position, "Cannot assign to this expression");
      }
      next();
      auto augmented = create!AugmentedAssignStatement(position);
      augmented.target = first;
      augmented.operator = operator;
      augmented.value = parseExpressionList();
      return augmented;
    }

    auto statement = create!ExpressionStatement(position);
    statement.expression = first;
    return statement;
  }

  /// Report an error unless values can be assigned to the expression.
  private void checkTarget(Expression target) {
    if (auto sequence = cast(SequenceExpression) target) {
      if (sequence.kind != ValueKind.set) {
        size_t stars;
        foreach (item; sequence.items) {
          auto starred = cast(StarredExpression) item;
          stars += starred !is null;
          checkTarget(starred !is null ? starred.value : item);
        }
        if (stars > 1) {
          failAt(target.position, "Only one '*' is allowed in an assignment");
        }
        return;
      }
    } else if (cast(NameExpression) target || cast(AttributeExpression) target || cast(IndexExpression) target) {
      return;
    }
    failAt(target.position, "Cannot assign to this expression");
  }

  private Statement parseIf() {
    auto result = create!IfStatement(current.position);
    do {
      next();
      auto condition = parseNamed();
      result.branches ~= ConditionalBlock(condition, parseBlock());
    } while (current.isKeyword("elif"));
    result.otherwise = parseElse();
    return result;
  }

  private Statement[] parseElse() {
    return acceptKeyword("else") ? parseBlock() : null;
  }

  private Statement parseWhile() {
    auto result = create!WhileStatement(next().position);
    result.condition = parseNamed();
    result.body = parseBlock();
    result.otherwise = parseElse();
    return result;
  }

  private Statement parseFor() {
    auto result = create!ForStatement(next().position);
    result.target = parseLoopTarget();
    expectKeyword("in");
    result.iterable = parseExpressionList();
    result.body = parseBlock();
    result.otherwise = parseElse();
    return result;
  }

  /// Targets of `for` end before `in`, which would otherwise be an operator.
  private Expression parseLoopTarget() {
    const position = current.position;
    Expression[] items;
    bool isTuple;
    do {
      if (current.isKeyword("in")) {
        break;
      }
      const itemPosition = current.position;
      if (acceptSymbol("*")) {
        auto starred = create!StarredExpression(itemPosition);
        starred.value = parsePostfix();
        items ~= starred;
      } else {
        items ~= parsePostfix();
      }
      isTuple = isTuple || current.isSymbol(",");
    } while (acceptSymbol(","));
    if (items.length == 0) {
      failExpected("a name");
    }
    Expression target = items[0];
    if (isTuple || cast(StarredExpression) target) {
      target = createSequence(position, ValueKind.tuple, items);
    }
    checkTarget(target);
    return target;
  }

  private Statement parseTry() {
    auto result = create!TryStatement(next().position);
    result.body = parseBlock();
    while (current.isKeyword("except")) {
      ExceptionHandler handler;
      handler.position = next().position;
      if (current.isSymbol("*")) {
        fail("Exception groups are not supported");
      }
      if (!current.isSymbol(":")) {
        handler.type = parseTest();
        if (current.isSymbol(",")) {
          fail("Several exception types need parentheses");
        }
        if (acceptKeyword("as")) {
          handler.name = expectName();
        }
      }
      if (result.handlers.length && result.handlers[$ - 1].type is null) {
        failAt(handler.position, "'except:' has to be the last handler");
      }
      handler.body = parseBlock();
      result.handlers ~= handler;
    }
    if (result.handlers.length) {
      result.otherwise = parseElse();
    }
    const hasCleanup = acceptKeyword("finally");
    if (hasCleanup) {
      result.cleanup = parseBlock();
    }
    if (!hasCleanup && result.handlers.length == 0) {
      failExpected("'except' or 'finally'");
    }
    return result;
  }

  private Statement parseWith() {
    const position = next().position;
    WithStatement outer;
    WithStatement inner;
    // Parentheses around several items look like a tuple until 'as' or ':' follows
    const start = _index;
    bool hasParentheses = current.isSymbol("(") && isParenthesizedWith();
    if (hasParentheses) {
      next();
    }
    do {
      if (hasParentheses && current.isSymbol(")")) {
        break;
      }
      enter();
      auto item = create!WithStatement(position);
      item.context = parseTest();
      if (acceptKeyword("as")) {
        item.target = parsePostfix();
        checkTarget(item.target);
      }
      if (outer is null) {
        outer = item;
      } else {
        inner.body = [item];
      }
      inner = item;
    } while (acceptSymbol(","));
    if (hasParentheses) {
      expectSymbol(")");
    }
    inner.body = parseBlock();
    for (auto item = outer; item !is null; item = item is inner ? null : cast(WithStatement) item.body[0]) {
      leave();
    }
    return outer;
  }

  /// Does the matching parenthesis end the list of a `with` statement?
  private bool isParenthesizedWith() {
    int depth;
    bool hasTarget;
    foreach (i; _index .. _tokens.length) {
      const token = _tokens[i];
      if (token.kind == TokenKind.newline || token.kind == TokenKind.eof) {
        return false;
      }
      if (token.isSymbol("(") || token.isSymbol("[") || token.isSymbol("{")) {
        depth++;
      } else if (token.isSymbol(")") || token.isSymbol("]") || token.isSymbol("}")) {
        if (--depth == 0) {
          return hasTarget && i + 1 < _tokens.length && _tokens[i + 1].isSymbol(":");
        }
      } else if (depth == 1 && (token.isKeyword("as") || token.isSymbol(","))) {
        hasTarget = true;
      }
    }
    return false;
  }

  private Statement parseFunction(Expression[] decorators) {
    auto result = create!FunctionStatement(current.position);
    result.decorators = decorators;
    auto node = new FunctionNode;
    node.position = next().position;
    node.name = expectName();
    expectSymbol("(");
    node.parameters = parseParameters(")", true);
    expectSymbol(")");
    if (acceptSymbol("->")) {
      parseTest();
    }
    node.body = parseBlock();
    result.function_ = node;
    return result;
  }

  private Parameter[] parseParameters(string end, bool withAnnotations) {
    Parameter[] result;
    bool[string] names;
    auto kind = ParameterKind.regular;
    bool needsNamed;
    bool hasDefault;
    while (!current.isSymbol(end)) {
      Parameter parameter;
      parameter.position = current.position;
      if (acceptSymbol("/")) {
        if (result.length == 0 || kind != ParameterKind.regular || result[0].kind == ParameterKind.positionalOnly) {
          failAt(parameter.position, "Unexpected '/'");
        }
        foreach (ref earlier; result) {
          earlier.kind = ParameterKind.positionalOnly;
        }
      } else if (current.isSymbol("*") && (peek.isSymbol(",") || peek.isSymbol(end))) {
        if (kind != ParameterKind.regular) {
          fail("Unexpected '*'");
        }
        next();
        kind = ParameterKind.keywordOnly;
        needsNamed = true;
      } else {
        parameter.kind = kind;
        if (acceptSymbol("**")) {
          parameter.kind = ParameterKind.keywords;
        } else if (acceptSymbol("*")) {
          if (kind != ParameterKind.regular) {
            failAt(parameter.position, "Unexpected '*'");
          }
          parameter.kind = ParameterKind.rest;
          kind = ParameterKind.keywordOnly;
        }
        parameter.name = expectName();
        if (parameter.name in names) {
          failAt(parameter.position, "Duplicate parameter '" ~ parameter.name ~ "'");
        }
        names[parameter.name] = true;
        if (withAnnotations && acceptSymbol(":")) {
          parseTest();
        }
        const isNamed = parameter.kind == ParameterKind.regular || parameter.kind == ParameterKind.keywordOnly;
        if (isNamed && acceptSymbol("=")) {
          parameter.defaultValue = parseTest();
          hasDefault = hasDefault || parameter.kind == ParameterKind.regular;
        } else if (parameter.kind == ParameterKind.regular && hasDefault) {
          failAt(parameter.position, "Parameter '" ~ parameter.name ~ "' needs a default value like the ones before it");
        }
        needsNamed = needsNamed && parameter.kind != ParameterKind.keywordOnly;
        result ~= parameter;
        if (parameter.kind == ParameterKind.keywords) {
          acceptSymbol(",");
          break;
        }
      }
      if (!acceptSymbol(",")) {
        break;
      }
    }
    if (needsNamed) {
      fail("A parameter has to follow '*'");
    }
    return result;
  }

  private Statement parseClass(Expression[] decorators) {
    auto result = create!ClassStatement(next().position);
    result.decorators = decorators;
    result.name = expectName();
    if (acceptSymbol("(")) {
      while (!current.isSymbol(")")) {
        if (current.isSymbol("*") || current.isSymbol("**") || peek.isSymbol("=")) {
          fail("Metaclasses and class options are not supported");
        }
        result.bases ~= parseTest();
        if (!acceptSymbol(",")) {
          break;
        }
      }
      expectSymbol(")");
    }
    result.body = parseBlock();
    return result;
  }

  // Expressions

  /// One or more expressions, several ones form a tuple. Allows `yield`.
  private Expression parseExpressionList() {
    if (current.isKeyword("yield")) {
      return parseYield();
    }
    const position = current.position;
    auto first = parseItem();
    if (!current.isSymbol(",")) {
      if (auto starred = cast(StarredExpression) first) {
        failAt(position, "'*' is only allowed inside of a list, tuple or call");
      }
      return first;
    }
    Expression[] items = [first];
    while (acceptSymbol(",")) {
      if (!startsExpression) {
        break;
      }
      items ~= parseItem();
    }
    return createSequence(position, ValueKind.tuple, items);
  }

  private bool startsExpression() {
    final switch (current.kind) {
      case TokenKind.eof, TokenKind.newline, TokenKind.indent, TokenKind.dedent:
        return false;
      case TokenKind.integer, TokenKind.floating, TokenKind.text, TokenKind.formatText, TokenKind.identifier:
        return true;
      case TokenKind.keyword:
        switch (current.text) {
          case "None", "True", "False", "not", "lambda", "yield": return true;
          default: return false;
        }
      case TokenKind.symbol:
        switch (current.text) {
          case "(", "[", "{", "-", "+", "~", "*", "...": return true;
          default: return false;
        }
    }
  }

  private SequenceExpression createSequence(Position position, ValueKind kind, Expression[] items) {
    auto result = create!SequenceExpression(position);
    result.kind = kind;
    result.items = items;
    return result;
  }

  /// Expression or `*expression`
  private Expression parseItem() {
    const position = current.position;
    if (acceptSymbol("*")) {
      auto starred = create!StarredExpression(position);
      starred.value = parseBinary(0);
      return starred;
    }
    return parseNamed();
  }

  private Expression parseNamed() {
    auto value = parseTest();
    if (current.isSymbol(":=")) {
      auto name = cast(NameExpression) value;
      if (name is null) {
        fail("':=' needs a simple name on its left side");
      }
      next();
      auto result = create!NamedExpression(name.position);
      result.target = name;
      result.value = parseTest();
      return result;
    }
    return value;
  }

  private Expression parseYield() {
    auto result = create!YieldExpression(next().position);
    if (acceptKeyword("from")) {
      result.isFrom = true;
      result.value = parseTest();
    } else if (startsExpression) {
      result.value = parseExpressionList();
    }
    return result;
  }

  /// Expression including conditions and lambda. All nested expressions pass through here.
  private Expression parseTest() {
    enter();
    scope (exit) leave();
    // The tree is at most one higher than the highest part, see `grow` for the operators
    const surrounding = _height;
    _height = 0;
    scope (success) {
      grow();
      _height = _height > surrounding ? _height : surrounding;
    }

    const position = current.position;
    if (acceptKeyword("lambda")) {
      auto lambda = create!LambdaExpression(position);
      lambda.function_ = new FunctionNode;
      lambda.function_.name = "<lambda>";
      lambda.function_.position = position;
      lambda.function_.parameters = parseParameters(":", false);
      expectSymbol(":");
      lambda.function_.expression = parseTest();
      return lambda;
    }
    auto value = parseOr();
    if (acceptKeyword("if")) {
      auto result = create!ConditionalExpression(position);
      result.whenTrue = value;
      result.condition = parseOr();
      expectKeyword("else");
      result.whenFalse = parseTest();
      return result;
    }
    return value;
  }

  /// An operator was applied to the highest expression.
  private void grow() {
    if (++_height > maxHeight) {
      _height = 0;
      fail("The expression is too complex");
    }
  }

  private Expression parseOr() {
    return parseLogical!("or", false)();
  }

  private Expression parseAnd() {
    return parseLogical!("and", true)();
  }

  private Expression parseLogical(string word, bool isAnd)() {
    const position = current.position;
    Expression operand() {
      static if (isAnd) {
        return parseNot();
      } else {
        return parseAnd();
      }
    }
    auto first = operand();
    if (!current.isKeyword(word)) {
      return first;
    }
    auto result = create!LogicalExpression(position);
    result.isAnd = isAnd;
    result.operands = [first];
    while (acceptKeyword(word)) {
      result.operands ~= operand();
    }
    grow();
    return result;
  }

  private Expression parseNot() {
    const position = current.position;
    if (acceptKeyword("not")) {
      enter();
      scope (exit) leave();
      return createUnary(position, UnaryOperator.not, parseNot());
    }
    return parseComparison();
  }

  private Expression createUnary(Position position, UnaryOperator operator, Expression operand) {
    auto result = create!UnaryExpression(position);
    result.operator = operator;
    result.operand = operand;
    grow();
    return result;
  }

  private Expression parseComparison() {
    const position = current.position;
    auto first = parseBinary(0);
    CompareExpression result;
    Comparison operator;
    while (acceptComparison(operator)) {
      if (result is null) {
        result = create!CompareExpression(position);
        result.first = first;
        grow();
      }
      result.operators ~= operator;
      result.operands ~= parseBinary(0);
    }
    return result is null ? first : result;
  }

  private bool acceptComparison(out Comparison operator) {
    if (current.kind == TokenKind.symbol) {
      switch (current.text) {
        case "==": operator = Comparison.equal; break;
        case "!=": operator = Comparison.notEqual; break;
        case "<": operator = Comparison.less; break;
        case "<=": operator = Comparison.lessEqual; break;
        case ">": operator = Comparison.greater; break;
        case ">=": operator = Comparison.greaterEqual; break;
        default: return false;
      }
      next();
      return true;
    }
    if (acceptKeyword("in")) {
      operator = Comparison.contained;
      return true;
    }
    if (acceptKeyword("is")) {
      operator = acceptKeyword("not") ? Comparison.notIdentical : Comparison.identical;
      return true;
    }
    if (current.isKeyword("not") && peek.isKeyword("in")) {
      next();
      next();
      operator = Comparison.notContained;
      return true;
    }
    return false;
  }

  private static bool findOperator(string symbol, out BinaryOperator operator) {
    switch (symbol) {
      case "+": operator = BinaryOperator.add; break;
      case "-": operator = BinaryOperator.subtract; break;
      case "*": operator = BinaryOperator.multiply; break;
      case "/": operator = BinaryOperator.divide; break;
      case "//": operator = BinaryOperator.floorDivide; break;
      case "%": operator = BinaryOperator.modulo; break;
      case "**": operator = BinaryOperator.power; break;
      case "@": operator = BinaryOperator.matrixMultiply; break;
      case "<<": operator = BinaryOperator.shiftLeft; break;
      case ">>": operator = BinaryOperator.shiftRight; break;
      case "&": operator = BinaryOperator.bitAnd; break;
      case "|": operator = BinaryOperator.bitOr; break;
      case "^": operator = BinaryOperator.bitXor; break;
      default: return false;
    }
    return true;
  }

  private static int precedenceOf(BinaryOperator operator) {
    final switch (operator) with (BinaryOperator) {
      case bitOr: return 1;
      case bitXor: return 2;
      case bitAnd: return 3;
      case shiftLeft, shiftRight: return 4;
      case add, subtract: return 5;
      case multiply, divide, floorDivide, modulo, matrixMultiply: return 6;
      case power: return 7;
    }
  }

  private Expression parseBinary(int minimum) {
    auto left = parseUnary();
    BinaryOperator operator;
    while (current.kind == TokenKind.symbol && findOperator(current.text, operator)
      && operator != BinaryOperator.power && precedenceOf(operator) > minimum) {
      const position = next().position;
      auto right = parseBinary(precedenceOf(operator));
      left = createBinary(position, operator, left, right);
    }
    return left;
  }

  private Expression createBinary(Position position, BinaryOperator operator, Expression left, Expression right) {
    auto result = create!BinaryExpression(position);
    result.operator = operator;
    result.left = left;
    result.right = right;
    grow();
    return result;
  }

  /// Signs bind weaker than the power operator on their right side: -2 ** 2 is -4.
  private Expression parseUnary() {
    const position = current.position;
    UnaryOperator operator;
    if (current.isSymbol("-")) {
      operator = UnaryOperator.negate;
    } else if (current.isSymbol("+")) {
      operator = UnaryOperator.plus;
    } else if (current.isSymbol("~")) {
      operator = UnaryOperator.invert;
    } else {
      auto base = parsePostfix();
      if (current.isSymbol("**")) {
        const powerPosition = next().position;
        enter();
        scope (exit) leave();
        return createBinary(powerPosition, BinaryOperator.power, base, parseUnary());
      }
      return base;
    }
    next();
    enter();
    scope (exit) leave();
    return createUnary(position, operator, parseUnary());
  }

  private Expression parsePostfix() {
    auto value = parsePrimary();
    while (true) {
      const position = current.position;
      if (acceptSymbol(".")) {
        auto attribute = create!AttributeExpression(position);
        attribute.object = value;
        attribute.name = expectName();
        value = attribute;
      } else if (acceptSymbol("(")) {
        auto call = create!CallExpression(position);
        call.callee = value;
        call.arguments = parseArguments();
        value = call;
      } else if (acceptSymbol("[")) {
        auto index = create!IndexExpression(position);
        index.object = value;
        index.index = parseSubscript();
        expectSymbol("]");
        value = index;
      } else {
        return value;
      }
      grow();
    }
  }

  private Argument[] parseArguments() {
    Argument[] result;
    bool[string] names;
    bool hasNamed;
    bool hasKeywords;
    while (!current.isSymbol(")")) {
      const position = current.position;
      Argument argument;
      if (acceptSymbol("**")) {
        argument.stars = 2;
        argument.value = parseTest();
        hasKeywords = true;
      } else if (acceptSymbol("*")) {
        argument.stars = 1;
        argument.value = parseTest();
        if (hasKeywords) {
          failAt(position, "'*' cannot follow '**'");
        }
      } else if (current.kind == TokenKind.identifier && peek.isSymbol("=")) {
        argument.name = next().text;
        next();
        if (argument.name in names) {
          failAt(position, "Argument '" ~ argument.name ~ "' is given twice");
        }
        names[argument.name] = true;
        argument.value = parseTest();
        hasNamed = true;
      } else {
        argument.value = parseNamed();
        if (current.isKeyword("for")) {
          argument.value = parseComprehension(position, ValueKind.iterator, null, argument.value);
          if (result.length || !current.isSymbol(")")) {
            failAt(position, "The generator expression needs parentheses");
          }
        }
        if (hasNamed || hasKeywords) {
          failAt(position, "Positional arguments have to come first");
        }
      }
      result ~= argument;
      if (!acceptSymbol(",")) {
        break;
      }
    }
    expectSymbol(")");
    return result;
  }

  private Expression parseSubscript() {
    const position = current.position;
    auto first = parseSliceItem();
    if (!current.isSymbol(",")) {
      return first;
    }
    Expression[] items = [first];
    while (acceptSymbol(",")) {
      if (current.isSymbol("]")) {
        break;
      }
      items ~= parseSliceItem();
    }
    return createSequence(position, ValueKind.tuple, items);
  }

  private Expression parseSliceItem() {
    const position = current.position;
    Expression start;
    if (!current.isSymbol(":")) {
      start = parseNamed();
      if (!current.isSymbol(":")) {
        return start;
      }
    }
    next();
    auto result = create!SliceExpression(position);
    result.start = start;
    bool hasBound() {
      return !current.isSymbol(":") && !current.isSymbol("]") && !current.isSymbol(",");
    }
    if (hasBound) {
      result.stop = parseTest();
    }
    if (acceptSymbol(":") && hasBound) {
      result.step = parseTest();
    }
    return result;
  }

  private Expression parsePrimary() {
    const token = current;
    final switch (token.kind) {
      case TokenKind.integer:
      case TokenKind.floating:
        next();
        auto number = create!ConstantExpression(token.position);
        try {
          number.value = token.kind == TokenKind.integer ? parseIntegerLiteral(token.text) : Value(parseFloat(token.text));
        } catch (PythonException error) {
          failAt(token.position, error.msg);
        }
        return number;
      case TokenKind.text, TokenKind.formatText:
        return parseText();
      case TokenKind.identifier:
        next();
        return createName(token.position, token.text);
      case TokenKind.keyword:
        auto constant = create!ConstantExpression(token.position);
        switch (token.text) {
          case "None": constant.value = Value.none; break;
          case "True": constant.value = Value(true); break;
          case "False": constant.value = Value(false); break;
          case "await": fail("Asynchronous code is not supported"); break;
          default: failExpected("an expression");
        }
        next();
        return constant;
      case TokenKind.symbol:
        if (acceptSymbol("(")) {
          return parseParenthesized(token.position);
        }
        if (acceptSymbol("[")) {
          return parseDisplay(token.position, ValueKind.list, "]");
        }
        if (acceptSymbol("{")) {
          return parseBraces(token.position);
        }
        if (acceptSymbol("...")) {
          auto ellipsis = create!ConstantExpression(token.position);
          ellipsis.value = Value.simple(ValueKind.ellipsis);
          return ellipsis;
        }
        goto case;
      case TokenKind.eof, TokenKind.newline, TokenKind.indent, TokenKind.dedent:
        failExpected("an expression");
    }
    assert(false);
  }

  private NameExpression createName(Position position, string name) {
    auto result = create!NameExpression(position);
    result.name = name;
    return result;
  }

  private Expression parseParenthesized(Position position) {
    if (acceptSymbol(")")) {
      return createSequence(position, ValueKind.tuple, null);
    }
    if (current.isKeyword("yield")) {
      enter();
      scope (exit) leave();
      auto value = parseYield();
      expectSymbol(")");
      return value;
    }
    auto first = parseItem();
    if (current.isKeyword("for")) {
      auto result = parseComprehension(position, ValueKind.iterator, null, first);
      expectSymbol(")");
      return result;
    }
    if (acceptSymbol(")")) {
      if (cast(StarredExpression) first) {
        failAt(position, "'*' is only allowed inside of a list, tuple or call");
      }
      return first;
    }
    return parseItems(position, ValueKind.tuple, first, ")");
  }

  private Expression parseDisplay(Position position, ValueKind kind, string end) {
    if (acceptSymbol(end)) {
      return createSequence(position, kind, null);
    }
    auto first = parseItem();
    if (current.isKeyword("for")) {
      auto result = parseComprehension(position, kind, null, first);
      expectSymbol(end);
      return result;
    }
    return parseItems(position, kind, first, end);
  }

  private Expression parseItems(Position position, ValueKind kind, Expression first, string end) {
    Expression[] items = [first];
    while (acceptSymbol(",")) {
      if (current.isSymbol(end)) {
        break;
      }
      items ~= parseItem();
    }
    expectSymbol(end);
    return createSequence(position, kind, items);
  }

  /// Dictionary or set
  private Expression parseBraces(Position position) {
    auto result = create!DictionaryExpression(position);
    if (acceptSymbol("}")) {
      return result;
    }
    if (!current.isSymbol("**")) {
      auto first = parseItem();
      if (!acceptSymbol(":")) {
        if (current.isKeyword("for")) {
          auto comprehension = parseComprehension(position, ValueKind.set, null, first);
          expectSymbol("}");
          return comprehension;
        }
        return parseItems(position, ValueKind.set, first, "}");
      }
      auto value = parseTest();
      if (current.isKeyword("for")) {
        auto comprehension = parseComprehension(position, ValueKind.dictionary, first, value);
        expectSymbol("}");
        return comprehension;
      }
      result.keys ~= first;
      result.values ~= value;
      if (!acceptSymbol(",")) {
        expectSymbol("}");
        return result;
      }
    }
    while (!current.isSymbol("}")) {
      if (acceptSymbol("**")) {
        result.keys ~= null;
      } else {
        result.keys ~= parseTest();
        expectSymbol(":");
      }
      result.values ~= parseTest();
      if (!acceptSymbol(",")) {
        break;
      }
    }
    expectSymbol("}");
    return result;
  }

  private Expression parseComprehension(Position position, ValueKind kind, Expression key, Expression value) {
    if (cast(StarredExpression) value) {
      failAt(value.position, "'*' cannot be used in a comprehension");
    }
    auto result = create!ComprehensionExpression(position);
    result.kind = kind;
    result.key = key;
    result.value = value;
    while (acceptKeyword("for")) {
      enter();
      ComprehensionClause clause;
      clause.target = parseLoopTarget();
      expectKeyword("in");
      clause.iterable = parseOr();
      while (acceptKeyword("if")) {
        clause.conditions ~= parseOr();
      }
      result.clauses ~= clause;
    }
    foreach (_; result.clauses) {
      leave();
    }
    if (current.isKeyword("async")) {
      fail("Asynchronous code is not supported");
    }
    return result;
  }

  // Strings

  /// Adjacent literals are joined
  private Expression parseText() {
    import std.array : appender;

    const position = current.position;
    auto literal = appender!string;
    Expression[] parts;
    void flush() {
      if (literal.data.length) {
        parts ~= createText(position, literal.data);
        literal = appender!string;
      }
    }
    while (current.kind == TokenKind.text || current.kind == TokenKind.formatText) {
      const token = next();
      if (token.kind == TokenKind.text) {
        literal ~= token.text;
        continue;
      }
      parseFormatText(token.text, token.position, token.isRaw, false, (string text) { literal ~= text; },
        (Expression part) { flush(); parts ~= part; });
    }
    if (parts.length == 0) {
      return createText(position, literal.data);
    }
    flush();
    auto result = create!JoinedTextExpression(position);
    result.parts = parts;
    return result;
  }

  private ConstantExpression createText(Position position, string text) {
    auto result = create!ConstantExpression(position);
    result.value = Value(new TextObject(text));
    return result;
  }

  /// Split the content of an f-string or of a format inside of it.
  private void parseFormatText(string text, Position start, bool isRaw, bool isFormat,
    scope void delegate(string) @safe addText, scope void delegate(Expression) @safe addPart) {
    size_t literalStart;
    size_t position;
    // Token positions advance step by step, so that long strings stay fast
    size_t knownOffset;
    Position known = start;
    Position locate(size_t offset) {
      known = advance(known, text[knownOffset .. offset]);
      knownOffset = offset;
      return known;
    }
    void addLiteral(size_t end) {
      if (end > literalStart) {
        string message;
        const content = text[literalStart .. end];
        addText(isRaw ? content : resolveEscapes(content, message));
        if (message.length) {
          failAt(start, message);
        }
      }
    }

    while (position < text.length) {
      const c = text[position];
      const isDouble = !isFormat && position + 1 < text.length && text[position + 1] == c;
      if ((c == '{' || c == '}') && isDouble) {
        addLiteral(position + 1);
        position += 2;
        literalStart = position;
      } else if (c == '}') {
        failAt(locate(position), "Unexpected '}' in the f-string");
      } else if (c == '{') {
        addLiteral(position);
        const fieldPosition = locate(position);
        Field field;
        if (auto message = scanField(text, position + 1, field)) {
          failAt(fieldPosition, message);
        }
        auto part = create!FormattedExpression(fieldPosition);
        part.value = parseEmbedded(text[field.start .. field.expressionEnd], locate(field.start));
        part.conversion = field.conversion;
        if (field.isDebug) {
          addText(text[field.start .. field.debugEnd]);
          if (field.conversion == 0 && !field.hasFormat) {
            part.conversion = 'r';
          }
        }
        if (field.hasFormat) {
          part.format = create!JoinedTextExpression(fieldPosition);
          parseFormatText(text[field.formatStart .. field.formatEnd], locate(field.formatStart), isRaw, true,
            (string literal) { part.format.parts ~= createText(fieldPosition, literal); },
            (Expression inner) { part.format.parts ~= inner; });
        }
        addPart(part);
        position = field.end;
        literalStart = position;
      } else {
        // \N{...} is rejected by the literal, other escapes cannot contain braces
        position += c == '\\' && !isRaw && position + 1 < text.length && text[position + 1] != '{' ? 2 : 1;
      }
    }
    addLiteral(text.length);
  }

  private Expression parseEmbedded(string source, Position start) {
    auto inner = Parser(Lexer(source, _diagnostics, start, true).tokenize(), _diagnostics);
    inner._nesting = _nesting + 1;
    inner._height = _height;
    if (_diagnostics.hasErrors && _diagnostics.isFull) {
      throw new ParseFailure;
    }
    auto result = inner.parseExpressionList();
    if (inner.current.kind != TokenKind.eof) {
      inner.failExpected("'}'");
    }
    _height = inner._height;
    grow();
    return result;
  }
}
