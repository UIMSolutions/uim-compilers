module uim.compilers.java.domain.services.parser;

import std.algorithm : canFind, max;
import std.conv : to;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types;

@safe:

/// Ends the parsing after a syntax error, which is reported before.
final class SyntaxException : Exception {
  this() pure nothrow {
    super("Syntax error");
  }
}

/**
 * Recursive descent parser.
 *
 * It stops at the first syntax error, since later messages are mostly
 * consequences of the first one.
 */
struct Parser {
  /// Nested constructs use the stack of the host.
  private enum maxNesting = 150;
  private enum maxDepth = 400;

  private Token[] _tokens;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private int _nesting;
  private uint[] _partners; /// Index of the closing parenthesis for every opening one

  this(Token[] tokens, DiagnosticBag diagnostics) {
    _tokens = tokens;
    _diagnostics = diagnostics;
    _partners.length = tokens.length;
    uint[] open;
    foreach (i, ref token; tokens) {
      if (token.isOperator("(")) {
        open ~= cast(uint) i;
      } else if (token.isOperator(")") && open.length) {
        _partners[open[$ - 1]] = cast(uint) i;
        open.length--;
      }
    }
  }

  /// Parse a complete source file.
  SourceTree parse() {
    auto tree = new SourceTree;
    try {
      parseFile(tree);
    } catch (SyntaxException) {
    }
    return tree;
  }

  /// Parse the members of a class without its braces, for generated code.
  Member[] parseMembers(ClassDeclaration owner) {
    try {
      while (current.kind != TokenKind.end) {
        parseMember(owner);
      }
    } catch (SyntaxException) {
    }
    return owner.members;
  }

  private void parseFile(SourceTree tree) {
    if (current.isKeyword("package")) {
      advance();
      parseQualifiedName();
      expect(";");
    }
    while (current.isKeyword("import")) {
      ImportNode node;
      node.position = advance().position;
      node.isStatic = acceptKeyword("static");
      node.names ~= expectIdentifier();
      while (accept(".")) {
        if (accept("*")) {
          node.isWildcard = true;
          break;
        }
        node.names ~= expectIdentifier();
      }
      expect(";");
      tree.imports ~= node;
    }
    while (current.kind != TokenKind.end) {
      if (accept(";")) {
        continue;
      }
      const modifiers = parseModifiers();
      if (!isClassStart) {
        fail("Expected a class, interface, enum or record");
      }
      tree.classes ~= parseClass(modifiers);
    }
  }

  // Tokens

  private ref const(Token) current() const return {
    return _tokens[_index];
  }

  private ref const(Token) ahead(size_t offset) const return {
    return _tokens[_index + offset < _tokens.length ? _index + offset : $ - 1];
  }

  private Token advance() {
    auto token = _tokens[_index];
    if (_index + 1 < _tokens.length) {
      _index++;
    }
    return token;
  }

  private bool accept(string operator) {
    if (!current.isOperator(operator)) {
      return false;
    }
    advance();
    return true;
  }

  private bool acceptKeyword(string keyword) {
    if (!current.isKeyword(keyword)) {
      return false;
    }
    advance();
    return true;
  }

  private Position expect(string operator) {
    if (!current.isOperator(operator)) {
      // The missing token belongs behind the previous one
      if (_index > 0 && (operator == ";" || operator == ")" || operator == "]")) {
        const previous = _tokens[_index - 1];
        _diagnostics.error(previous.position, "Expected '" ~ operator ~ "' after " ~ describe(previous));
        throw new SyntaxException;
      }
      fail("Expected '" ~ operator ~ "' instead of " ~ describe(current));
    }
    return advance().position;
  }

  private void expectKeyword(string keyword) {
    if (!acceptKeyword(keyword)) {
      fail("Expected '" ~ keyword ~ "' instead of " ~ describe(current));
    }
  }

  private string expectIdentifier() {
    if (current.kind != TokenKind.identifier) {
      fail("Expected a name instead of " ~ describe(current));
    }
    return advance().text;
  }

  private static string describe(const Token token) {
    return token.kind == TokenKind.end ? token.text : "'" ~ token.text ~ "'";
  }

  private noreturn fail(string message) {
    _diagnostics.error(current.position, message);
    throw new SyntaxException;
  }

  private void enter() {
    if (++_nesting > maxNesting) {
      fail("The program is nested too deeply");
    }
  }

  private void leave() {
    _nesting--;
  }

  // Types

  private string[] parseQualifiedName() {
    string[] names = [expectIdentifier()];
    while (accept(".")) {
      names ~= expectIdentifier();
    }
    return names;
  }

  private static TypeKind primitiveKind(const Token token) {
    if (token.kind != TokenKind.keyword) {
      return TypeKind.error;
    }
    switch (token.text) with (TypeKind) {
      case "boolean": return boolean;
      case "byte": return byte_;
      case "short": return short_;
      case "char": return char_;
      case "int": return int_;
      case "long": return long_;
      case "float": return float_;
      case "double": return double_;
      default: return error;
    }
  }

  private void skipAnnotations() {
    while (current.isOperator("@") && !ahead(1).isKeyword("interface")) {
      parseAnnotation();
    }
  }

  private string parseAnnotation() {
    expect("@");
    const names = parseQualifiedName();
    if (current.isOperator("(")) {
      const partner = _partners[_index];
      if (partner == 0) {
        fail("The parenthesis is not closed");
      }
      _index = partner;
      advance();
    }
    return names[$ - 1];
  }

  private TypeNode parseType(bool withDimensions = true) {
    enter();
    scope (exit) leave();
    skipAnnotations();
    auto node = new TypeNode;
    node.position = current.position;
    node.kind = primitiveKind(current);
    if (node.kind != TypeKind.error) {
      advance();
    } else {
      node.kind = TypeKind.class_;
      node.names ~= expectIdentifier();
      if (current.isOperator("<")) {
        parseTypeArguments(node);
      }
      while (current.isOperator(".") && ahead(1).kind == TokenKind.identifier) {
        advance();
        node.names ~= expectIdentifier();
        if (current.isOperator("<")) {
          node.arguments = null;
          parseTypeArguments(node);
        }
      }
    }
    if (withDimensions) {
      node.dimensions = parseDimensions();
    }
    return node;
  }

  private int parseDimensions() {
    int count;
    while (current.isOperator("[") && ahead(1).isOperator("]")) {
      advance();
      advance();
      if (++count > 20) {
        fail("The array has too many dimensions");
      }
    }
    return count;
  }

  private void parseTypeArguments(TypeNode node) {
    expect("<");
    if (accept(">")) {
      node.isDiamond = true;
      return;
    }
    node.arguments = parseTypeArgumentList();
  }

  /// Everything up to and including the closing bracket.
  private TypeNode[] parseTypeArgumentList() {
    TypeNode[] result;
    do {
      skipAnnotations();
      if (current.isOperator("?")) {
        auto wildcard = new TypeNode;
        wildcard.position = advance().position;
        wildcard.kind = TypeKind.wildcard;
        if (acceptKeyword("extends")) {
          wildcard.bound = parseType();
        } else if (acceptKeyword("super")) {
          wildcard.bound = parseType();
          wildcard.isSuper = true;
        }
        result ~= wildcard;
      } else {
        result ~= parseType();
      }
    } while (accept(","));
    expect(">");
    return result;
  }

  private TypeParameterNode[] parseTypeParameters() {
    TypeParameterNode[] result;
    if (!accept("<")) {
      return result;
    }
    do {
      skipAnnotations();
      auto parameter = new TypeParameterNode;
      parameter.position = current.position;
      parameter.name = expectIdentifier();
      if (acceptKeyword("extends")) {
        do {
          parameter.bounds ~= parseType();
        } while (accept("&"));
      }
      result ~= parameter;
    } while (accept(","));
    expect(">");
    return result;
  }

  /// Index behind a type that starts at `index`, or 0 if there is none.
  private size_t skipType(size_t index, int nesting = 0) const {
    if (nesting > 16) {
      return 0;
    }
    if (primitiveKind(_tokens[index]) != TypeKind.error) {
      index++;
    } else {
      while (true) {
        if (_tokens[index].kind != TokenKind.identifier) {
          return 0;
        }
        index++;
        if (_tokens[index].isOperator("<")) {
          index = skipTypeArguments(index, nesting);
          if (index == 0) {
            return 0;
          }
        }
        if (!_tokens[index].isOperator(".") || _tokens[index + 1].kind != TokenKind.identifier) {
          break;
        }
        index++;
      }
    }
    while (_tokens[index].isOperator("[") && _tokens[index + 1].isOperator("]")) {
      index += 2;
    }
    return index;
  }

  /// Index behind type arguments whose opening bracket is at `index`, or 0.
  private size_t skipTypeArguments(size_t index, int nesting) const {
    index++;
    if (_tokens[index].isOperator(">")) {
      return index + 1;
    }
    while (true) {
      if (_tokens[index].isOperator("?")) {
        index++;
        if (_tokens[index].isKeyword("extends") || _tokens[index].isKeyword("super")) {
          index = skipType(index + 1, nesting + 1);
        }
      } else {
        index = skipType(index, nesting + 1);
      }
      if (index == 0) {
        return 0;
      }
      if (_tokens[index].isOperator(">")) {
        return index + 1;
      }
      if (!_tokens[index].isOperator(",")) {
        return 0;
      }
      index++;
    }
  }

  private bool isDeclarationStart() const {
    const end = skipType(_index);
    return end > 0 && _tokens[end].kind == TokenKind.identifier;
  }

  private bool isVarStart() const {
    return current.isIdentifier("var") && ahead(1).kind == TokenKind.identifier;
  }

  /// Type of a local variable, where `var` is possible.
  private TypeNode parseLocalType() {
    if (isVarStart) {
      auto node = new TypeNode;
      node.position = advance().position;
      node.kind = TypeKind.any;
      return node;
    }
    return parseType();
  }

  // Declarations

  private uint parseModifiers() {
    uint result;
    while (true) {
      if (current.isOperator("@") && !ahead(1).isKeyword("interface")) {
        const name = parseAnnotation();
        if (name == "Override") {
          result |= Modifier.override_;
        } else if (name == "FunctionalInterface") {
          result |= Modifier.functional;
        }
        continue;
      }
      uint modifier;
      if (current.kind == TokenKind.keyword) {
        switch (current.text) with (Modifier) {
          case "public": modifier = public_; break;
          case "protected": modifier = protected_; break;
          case "private": modifier = private_; break;
          case "static": modifier = static_; break;
          case "final": modifier = final_; break;
          case "abstract": modifier = abstract_; break;
          case "native": modifier = native_; break;
          case "synchronized":
            if (ahead(1).isOperator("(")) {
              return result;
            }
            modifier = ignored;
            break;
          case "volatile", "transient", "strictfp": modifier = ignored; break;
          case "default":
            if (ahead(1).isOperator(":") || ahead(1).isOperator("->")) {
              return result;
            }
            modifier = default_;
            break;
          default: return result;
        }
      } else if (current.isIdentifier("sealed") && isClassAhead(1)) {
        modifier = Modifier.sealed_;
      } else if (current.isIdentifier("non") && ahead(1).isOperator("-") && ahead(2).isIdentifier("sealed")) {
        advance();
        advance();
        modifier = Modifier.nonSealed;
      } else {
        return result;
      }
      if ((result & modifier) && modifier != Modifier.ignored) {
        fail("The modifier '" ~ current.text ~ "' is repeated");
      }
      result |= modifier;
      advance();
    }
  }

  private bool isClassAhead(size_t offset) const {
    const token = ahead(offset);
    return token.isKeyword("class") || token.isKeyword("interface") || token.isKeyword("abstract")
      || token.isKeyword("public") || token.isKeyword("static") || token.isKeyword("private")
      || token.isKeyword("protected");
  }

  private bool isRecordStart() const {
    return current.isIdentifier("record") && ahead(1).kind == TokenKind.identifier
      && (ahead(2).isOperator("(") || ahead(2).isOperator("<"));
  }

  private bool isClassStart() const {
    return current.isKeyword("class") || current.isKeyword("interface") || current.isKeyword("enum")
      || isRecordStart || (current.isOperator("@") && ahead(1).isKeyword("interface"));
  }

  private ClassDeclaration parseClass(uint modifiers) {
    enter();
    scope (exit) leave();
    if (current.isOperator("@")) {
      fail("Annotation types are not supported");
    }
    auto result = new ClassDeclaration;
    result.modifiers = modifiers;
    const keyword = advance().text;
    result.kind = keyword == "class" ? ClassKind.class_ : keyword == "interface" ? ClassKind.interface_
      : keyword == "enum" ? ClassKind.enum_ : ClassKind.record_;
    result.position = current.position;
    result.name = expectIdentifier();
    result.typeParameters = parseTypeParameters();
    if (result.kind == ClassKind.record_) {
      expect("(");
      bool isVariadic;
      result.components = parseParameters(isVariadic);
      if (isVariadic) {
        fail("Variable numbers of record components are not supported");
      }
    }
    if (acceptKeyword("extends")) {
      if (result.kind == ClassKind.interface_) {
        do {
          result.interfaces ~= parseType(false);
        } while (accept(","));
      } else if (result.kind == ClassKind.class_) {
        result.superclass = parseType(false);
      } else {
        fail("Enums and records cannot extend a class");
      }
    }
    if (acceptKeyword("implements")) {
      if (result.kind == ClassKind.interface_) {
        fail("An interface extends other interfaces, it does not implement them");
      }
      do {
        result.interfaces ~= parseType(false);
      } while (accept(","));
    }
    if (current.isIdentifier("permits")) {
      advance();
      do {
        result.permits ~= parseType(false);
      } while (accept(","));
    }
    parseClassBody(result);
    return result;
  }

  private void parseClassBody(ClassDeclaration owner) {
    expect("{");
    if (owner.kind == ClassKind.enum_) {
      parseEnumConstants(owner);
    }
    while (!current.isOperator("}")) {
      if (current.kind == TokenKind.end) {
        fail("The body of " ~ (owner.name.length ? "'" ~ owner.name ~ "'" : "the class") ~ " is not closed, expected '}'");
      }
      parseMember(owner);
    }
    owner.end = advance().position;
  }

  private void parseEnumConstants(ClassDeclaration owner) {
    while (!current.isOperator(";") && !current.isOperator("}")) {
      skipAnnotations();
      auto creation = new NewExpression;
      creation.position = current.position;
      creation.enumName = expectIdentifier();
      creation.enumOrdinal = cast(int) owner.enumConstants.length;
      creation.typeNode = new TypeNode;
      creation.typeNode.position = creation.position;
      creation.typeNode.kind = TypeKind.class_;
      creation.typeNode.names = [owner.name];
      if (accept("(")) {
        creation.arguments = parseArguments();
      }
      if (current.isOperator("{")) {
        creation.body_ = new ClassDeclaration;
        creation.body_.position = creation.position;
        parseClassBody(creation.body_);
      }
      auto field = new FieldDeclaration;
      field.position = creation.position;
      field.name = creation.enumName;
      field.modifiers = Modifier.public_ | Modifier.static_ | Modifier.final_;
      field.typeNode = creation.typeNode;
      field.initializer = creation;
      owner.enumConstants ~= field;
      owner.members ~= field;
      if (!accept(",")) {
        break;
      }
    }
    if (!accept(";") && !current.isOperator("}")) {
      fail("Expected ',', ';' or '}' after the enum constant");
    }
  }

  private void parseMember(ClassDeclaration owner) {
    if (accept(";")) {
      return;
    }
    if (current.isOperator("{") || (current.isKeyword("static") && ahead(1).isOperator("{"))) {
      auto initializer = new InitializerDeclaration;
      initializer.position = current.position;
      initializer.modifiers = acceptKeyword("static") ? Modifier.static_ : Modifier.none;
      if (owner.kind == ClassKind.interface_) {
        fail("An interface cannot have initializer blocks");
      }
      initializer.body_ = parseBlock();
      owner.members ~= initializer;
      return;
    }
    const modifiers = parseModifiers();
    if (isClassStart) {
      owner.members ~= parseClass(modifiers);
      return;
    }

    auto typeParameters = parseTypeParameters();
    const position = current.position;
    if (current.kind == TokenKind.identifier && (ahead(1).isOperator("(")
        || (owner.kind == ClassKind.record_ && ahead(1).isOperator("{")))) {
      auto constructor = new MethodDeclaration;
      constructor.position = position;
      constructor.modifiers = modifiers;
      constructor.isConstructor = true;
      constructor.typeParameters = typeParameters;
      constructor.name = advance().text;
      if (constructor.name != owner.name) {
        _diagnostics.error(position, "The method '" ~ constructor.name ~ "' needs a return type");
        throw new SyntaxException;
      }
      if (accept("(")) {
        constructor.parameters = parseParameters(constructor.isVariadic);
      } else {
        constructor.isCompact = true;
      }
      constructor.exceptions = parseThrows();
      constructor.body_ = parseBlock();
      owner.members ~= constructor;
      return;
    }

    TypeNode type;
    if (current.isKeyword("void")) {
      type = new TypeNode;
      type.position = advance().position;
      type.kind = TypeKind.void_;
    } else {
      type = parseType();
    }
    const namePosition = current.position;
    const name = expectIdentifier();
    if (accept("(")) {
      auto method = new MethodDeclaration;
      method.position = namePosition;
      method.modifiers = modifiers;
      method.name = name;
      method.typeParameters = typeParameters;
      method.returnType = type;
      method.parameters = parseParameters(method.isVariadic);
      method.exceptions = parseThrows();
      if (current.isOperator("{")) {
        method.body_ = parseBlock();
      } else {
        expect(";");
      }
      owner.members ~= method;
      return;
    }
    if (typeParameters.length || type.kind == TypeKind.void_) {
      fail("Expected '(' instead of " ~ describe(current));
    }
    parseVariables(type, name, namePosition, (TypeNode variableType, string variableName, Position start, Expression value) {
      auto field = new FieldDeclaration;
      field.position = start;
      field.modifiers = modifiers;
      field.typeNode = variableType;
      field.name = variableName;
      field.initializer = value;
      owner.members ~= field;
    });
    expect(";");
  }

  private TypeNode[] parseThrows() {
    TypeNode[] result;
    if (acceptKeyword("throws")) {
      do {
        result ~= parseType();
      } while (accept(","));
    }
    return result;
  }

  /// Everything up to and including the closing parenthesis.
  private ParameterNode[] parseParameters(out bool isVariadic) {
    ParameterNode[] result;
    if (accept(")")) {
      return result;
    }
    do {
      if (isVariadic) {
        fail("Only the last parameter can have a variable number of values");
      }
      auto parameter = new ParameterNode;
      skipAnnotations();
      parameter.isFinal = acceptKeyword("final");
      skipAnnotations();
      parameter.typeNode = parseType();
      if (accept("...")) {
        isVariadic = true;
        parameter.typeNode.dimensions++;
      }
      parameter.position = current.position;
      parameter.name = expectIdentifier();
      parameter.typeNode.dimensions += parseDimensions();
      result ~= parameter;
      if (result.length > 255) {
        fail("Too many parameters");
      }
    } while (accept(","));
    expect(")");
    return result;
  }

  /// Variables of one declaration, after their type and the first name.
  private void parseVariables(TypeNode type, string name, Position position,
    scope void delegate(TypeNode, string, Position, Expression) @safe declare) {
    while (true) {
      auto variableType = type;
      const dimensions = parseDimensions();
      if (dimensions) {
        variableType = new TypeNode;
        variableType.position = type.position;
        variableType.kind = type.kind;
        variableType.names = type.names;
        variableType.arguments = type.arguments;
        variableType.dimensions = type.dimensions + dimensions;
      }
      Expression value;
      if (accept("=")) {
        value = parseInitializer();
      }
      declare(variableType, name, position, value);
      if (!accept(",")) {
        return;
      }
      position = current.position;
      name = expectIdentifier();
    }
  }

  private Expression parseInitializer() {
    return current.isOperator("{") ? parseArray() : parseExpression();
  }

  private ArrayExpression parseArray() {
    enter();
    scope (exit) leave();
    auto result = new ArrayExpression;
    result.position = expect("{");
    while (!current.isOperator("}")) {
      result.elements ~= parseInitializer();
      if (!accept(",")) {
        break;
      }
    }
    expect("}");
    return result;
  }

  // Statements

  private BlockStatement parseBlock() {
    enter();
    scope (exit) leave();
    auto block = new BlockStatement;
    block.position = expect("{");
    while (!current.isOperator("}")) {
      if (current.kind == TokenKind.end) {
        fail("The block that starts in line " ~ block.position.line.to!string ~ " is not closed, expected '}'");
      }
      parseBlockStatement(block.statements);
    }
    block.end = advance().position;
    return block;
  }

  private bool isYield() const {
    if (!current.isIdentifier("yield")) {
      return false;
    }
    const next = ahead(1);
    return !(next.isOperator("=") || next.isOperator(".") || next.isOperator("[") || next.isOperator("+=")
        || next.isOperator("-=") || next.isOperator("++") && ahead(2).isOperator(";")
        || next.isOperator("--") && ahead(2).isOperator(";"));
  }

  /// Statement or declaration. A declaration may consist of several statements.
  private void parseBlockStatement(ref Statement[] target) {
    const start = _index;
    const position = current.position;
    if (!isYield) {
      const modifiers = parseModifiers();
      if (isClassStart) {
        auto statement = new ClassStatement;
        statement.position = position;
        statement.declaration = parseClass(modifiers);
        target ~= statement;
        return;
      }
      if (isVarStart || isDeclarationStart) {
        if (modifiers & ~Modifier.final_) {
          fail("Only 'final' is possible for local variables");
        }
        target ~= parseLocalVariables((modifiers & Modifier.final_) != 0);
        expect(";");
        return;
      }
      if (_index != start) {
        fail("Expected a declaration");
      }
    }
    target ~= parseStatement();
  }

  private Statement[] parseLocalVariables(bool isFinal) {
    Statement[] result;
    auto type = parseLocalType();
    const position = current.position;
    const name = expectIdentifier();
    parseVariables(type, name, position, (TypeNode variableType, string variableName, Position start, Expression value) {
      auto variable = new VariableStatement;
      variable.position = start;
      variable.typeNode = variableType;
      variable.name = variableName;
      variable.isFinal = isFinal;
      variable.initializer = value;
      result ~= variable;
    });
    return result;
  }

  private Statement parseStatement() {
    enter();
    scope (exit) leave();
    const position = current.position;
    Statement result;
    if (current.isOperator("{")) {
      return parseBlock();
    }
    if (accept(";")) {
      result = new BlockStatement;
    } else if (current.kind == TokenKind.identifier && ahead(1).isOperator(":")) {
      auto labeled = new LabeledStatement;
      labeled.label = advance().text;
      advance();
      labeled.body_ = parseStatement();
      result = labeled;
    } else if (isYield) {
      advance();
      auto yielded = new YieldStatement;
      yielded.value = parseExpression();
      expect(";");
      result = yielded;
    } else if (current.kind == TokenKind.keyword) {
      result = parseKeywordStatement();
    }
    if (result is null) {
      auto statement = new ExpressionStatement;
      statement.expression = parseExpression();
      if (!isStatementExpression(statement.expression)) {
        _diagnostics.error(position, "This expression is not a statement");
        throw new SyntaxException;
      }
      expect(";");
      result = statement;
    }
    result.position = position;
    return result;
  }

  private static bool isStatementExpression(Expression expression) {
    if (auto unary = cast(UnaryExpression) expression) {
      return unary.operator >= UnaryOperator.preIncrement;
    }
    return cast(AssignExpression) expression || cast(CallExpression) expression || cast(NewExpression) expression;
  }

  /// Returns null if the keyword starts an expression.
  private Statement parseKeywordStatement() {
    const position = current.position;
    switch (current.text) {
      case "if": {
        advance();
        auto statement = new IfStatement;
        statement.condition = parseCondition();
        statement.whenTrue = parseStatement();
        if (acceptKeyword("else")) {
          statement.whenFalse = parseStatement();
        }
        return statement;
      }
      case "while": {
        advance();
        auto statement = new WhileStatement;
        statement.condition = parseCondition();
        statement.body_ = parseStatement();
        return statement;
      }
      case "do": {
        advance();
        auto statement = new WhileStatement;
        statement.isDoWhile = true;
        statement.body_ = parseStatement();
        expectKeyword("while");
        statement.condition = parseCondition();
        expect(";");
        return statement;
      }
      case "for":
        advance();
        return parseFor();
      case "return": {
        advance();
        auto statement = new ReturnStatement;
        if (!current.isOperator(";")) {
          statement.value = parseExpression();
        }
        expect(";");
        return statement;
      }
      case "break", "continue": {
        auto statement = new JumpStatement;
        statement.isContinue = advance().text == "continue";
        if (current.kind == TokenKind.identifier) {
          statement.label = advance().text;
        }
        expect(";");
        return statement;
      }
      case "throw": {
        advance();
        auto statement = new ThrowStatement;
        statement.value = parseExpression();
        expect(";");
        return statement;
      }
      case "try":
        advance();
        return parseTry();
      case "switch": {
        auto body_ = parseSwitch(false);
        // `switch (x) {...}.method();` is possible, but nobody writes it
        auto statement = new SwitchStatement;
        statement.body_ = body_;
        return statement;
      }
      case "synchronized": {
        advance();
        auto statement = new SynchronizedStatement;
        statement.lock = parseCondition();
        statement.body_ = parseBlock();
        return statement;
      }
      case "assert": {
        advance();
        auto statement = new AssertStatement;
        statement.condition = parseExpression();
        if (accept(":")) {
          statement.message = parseExpression();
        }
        expect(";");
        return statement;
      }
      case "else":
        fail("'else' without 'if'");
      case "catch", "finally":
        fail("'" ~ current.text ~ "' without 'try'");
      case "case", "default":
        fail("'" ~ current.text ~ "' outside of a switch");
      default:
        return null;
    }
  }

  private Expression parseCondition() {
    expect("(");
    auto result = parseExpression();
    expect(")");
    return result;
  }

  private Statement parseFor() {
    expect("(");
    const start = _index;
    const isFinal = (parseModifiers() & Modifier.final_) != 0;
    if (isVarStart || isDeclarationStart) {
      const end = isVarStart ? _index + 1 : skipType(_index);
      if (_tokens[end + 1].isOperator(":")) {
        auto statement = new ForEachStatement;
        statement.isFinal = isFinal;
        statement.typeNode = parseLocalType();
        statement.name = expectIdentifier();
        expect(":");
        statement.iterable = parseExpression();
        expect(")");
        statement.body_ = parseStatement();
        return statement;
      }
    } else if (_index != start) {
      fail("Expected a declaration");
    }
    auto statement = new ForStatement;
    if (isVarStart || isDeclarationStart) {
      statement.initializers = parseLocalVariables(isFinal);
    } else if (!current.isOperator(";")) {
      foreach (expression; parseUpdates()) {
        auto item = new ExpressionStatement;
        item.position = expression.position;
        item.expression = expression;
        statement.initializers ~= item;
      }
    }
    expect(";");
    if (!current.isOperator(";")) {
      statement.condition = parseExpression();
    }
    expect(";");
    if (!current.isOperator(")")) {
      statement.updates = parseUpdates();
    }
    expect(")");
    statement.body_ = parseStatement();
    return statement;
  }

  private Expression[] parseUpdates() {
    Expression[] result;
    do {
      const position = current.position;
      auto expression = parseExpression();
      if (!isStatementExpression(expression)) {
        _diagnostics.error(position, "This expression is not a statement");
        throw new SyntaxException;
      }
      result ~= expression;
    } while (accept(","));
    return result;
  }

  private Statement parseTry() {
    auto statement = new TryStatement;
    if (accept("(")) {
      while (!current.isOperator(")")) {
        const position = current.position;
        const isFinal = acceptKeyword("final");
        if (isVarStart || isDeclarationStart) {
          auto variable = new VariableStatement;
          variable.typeNode = parseLocalType();
          variable.position = current.position;
          variable.name = expectIdentifier();
          variable.isFinal = true;
          expect("=");
          variable.initializer = parseExpression();
          statement.resources ~= variable;
        } else {
          if (isFinal) {
            fail("Expected a declaration");
          }
          auto item = new ExpressionStatement;
          item.position = position;
          item.expression = parseExpression();
          statement.resources ~= item;
        }
        if (!accept(";")) {
          break;
        }
      }
      expect(")");
    }
    statement.body_ = parseBlock();
    while (current.isKeyword("catch")) {
      auto clause = new CatchClause;
      clause.position = advance().position;
      expect("(");
      acceptKeyword("final");
      clause.typeNode = parseType();
      while (accept("|")) {
        clause.typeNode.others ~= parseType();
      }
      clause.name = expectIdentifier();
      expect(")");
      clause.body_ = parseBlock();
      statement.catches ~= clause;
    }
    if (acceptKeyword("finally")) {
      statement.finally_ = parseBlock();
    }
    if (statement.catches.length == 0 && statement.finally_ is null && statement.resources.length == 0) {
      fail("'try' needs a 'catch' or 'finally' block");
    }
    return statement;
  }

  private SwitchBody parseSwitch(bool isExpression) {
    auto result = new SwitchBody;
    result.isExpression = isExpression;
    result.position = advance().position;
    result.subject = parseCondition();
    expect("{");
    bool isFirst = true;
    while (!current.isOperator("}")) {
      auto item = new SwitchCase;
      item.position = current.position;
      if (acceptKeyword("default")) {
        item.hasDefault = true;
      } else {
        expectKeyword("case");
        parseLabels(item);
      }
      const isArrow = current.isOperator("->");
      if (!isArrow && !current.isOperator(":")) {
        fail("Expected ':' or '->' instead of " ~ describe(current));
      }
      if (!isFirst && isArrow != result.isArrow) {
        fail("A switch cannot mix ':' and '->'");
      }
      isFirst = false;
      result.isArrow = isArrow;
      advance();
      if (!isArrow) {
        while (!current.isOperator("}") && !current.isKeyword("case") && !(current.isKeyword("default")
            && (ahead(1).isOperator(":") || ahead(1).isOperator("->")))) {
          if (current.kind == TokenKind.end) {
            fail("The switch is not closed, expected '}'");
          }
          parseBlockStatement(item.statements);
        }
      } else if (current.isOperator("{") || current.isKeyword("throw")) {
        item.statements ~= parseStatement();
      } else {
        item.result = parseExpression();
        if (!isExpression && !isStatementExpression(item.result)) {
          fail("This expression is not a statement");
        }
        expect(";");
      }
      result.cases ~= item;
    }
    result.end = advance().position;
    return result;
  }

  private void parseLabels(SwitchCase item) {
    do {
      if (acceptKeyword("null")) {
        item.hasNull = true;
      } else if (acceptKeyword("default")) {
        item.hasDefault = true;
      } else if (current.isKeyword("final") || isDeclarationStart) {
        acceptKeyword("final");
        if (item.patternNode !is null || item.labels.length) {
          fail("A pattern has to be the only label of a case");
        }
        item.patternNode = parseType();
        item.patternName = expectIdentifier();
      } else {
        const end = skipType(_index);
        if (end > 0 && _tokens[end].isOperator("(") && _partners[end] > 0
            && (_tokens[_partners[end] + 1].isOperator("->") || _tokens[_partners[end] + 1].isOperator(":")
              || _tokens[_partners[end] + 1].isIdentifier("when"))) {
          fail("Record patterns are not supported, use a type pattern");
        }
        item.labels ~= parseTernary();
      }
    } while (accept(","));
    if (current.isIdentifier("when")) {
      advance();
      item.guard = parseExpression();
    }
  }

  // Expressions

  /// Set the position and limit the depth of the tree, which later phases visit recursively.
  private T finish(T)(T node, Position position, scope Expression[] children...) {
    node.position = position;
    ushort depth;
    foreach (child; children) {
      if (child !is null) {
        depth = max(depth, child.depth);
      }
    }
    node.depth = cast(ushort)(depth + 1);
    if (node.depth > maxDepth) {
      fail("The expression is too long, please split it");
    }
    return node;
  }

  private Expression parseExpression() {
    enter();
    scope (exit) leave();
    if (isLambdaStart) {
      return parseLambda();
    }
    auto left = parseTernary();
    BinaryOperator operator;
    size_t length = 1;
    if (current.kind != TokenKind.operator) {
      return left;
    }
    switch (current.text) with (BinaryOperator) {
      case "=": operator = none; break;
      case "+=": operator = add; break;
      case "-=": operator = subtract; break;
      case "*=": operator = multiply; break;
      case "/=": operator = divide; break;
      case "%=": operator = remainder; break;
      case "&=": operator = and; break;
      case "|=": operator = or; break;
      case "^=": operator = xor; break;
      case "<<=": operator = shiftLeft; break;
      case ">":
        // `>>=` and `>>>=` consist of single characters
        if (current.isAdjacent && ahead(1).isOperator(">") && ahead(1).isAdjacent) {
          if (ahead(2).isOperator("=")) {
            operator = shiftRight;
            length = 3;
            break;
          }
          if (ahead(2).isOperator(">") && ahead(2).isAdjacent && ahead(3).isOperator("=")) {
            operator = shiftRightUnsigned;
            length = 4;
            break;
          }
        }
        return left;
      default: return left;
    }
    const position = current.position;
    if (!cast(NameExpression) left && !cast(FieldExpression) left && !cast(IndexExpression) left) {
      _diagnostics.error(left.position, "Only variables, fields and array elements can be assigned");
      throw new SyntaxException;
    }
    foreach (_; 0 .. length) {
      advance();
    }
    auto result = new AssignExpression;
    result.operator = operator;
    result.target = left;
    result.value = parseExpression();
    return finish(result, position, result.target, result.value);
  }

  private bool isLambdaStart() const {
    if (current.kind == TokenKind.identifier) {
      return ahead(1).isOperator("->");
    }
    return current.isOperator("(") && _partners[_index] > 0 && _tokens[_partners[_index] + 1].isOperator("->");
  }

  private Expression parseLambda() {
    auto result = new LambdaExpression;
    const position = current.position;
    if (current.kind == TokenKind.identifier) {
      auto parameter = new ParameterNode;
      parameter.position = position;
      parameter.name = advance().text;
      result.parameters = [parameter];
    } else {
      advance();
      if (current.kind == TokenKind.identifier && (ahead(1).isOperator(",") || ahead(1).isOperator(")"))) {
        do {
          auto parameter = new ParameterNode;
          parameter.position = current.position;
          parameter.name = expectIdentifier();
          result.parameters ~= parameter;
        } while (accept(","));
        expect(")");
      } else {
        bool isVariadic;
        result.parameters = parseParameters(isVariadic);
        result.hasTypes = result.parameters.length > 0;
        foreach (parameter; result.parameters) {
          if (parameter.typeNode.names == ["var"]) {
            result.hasTypes = false;
          }
        }
      }
    }
    expect("->");
    if (current.isOperator("{")) {
      result.block = parseBlock();
    } else {
      result.expression = parseExpression();
    }
    return finish(result, position, result.expression);
  }

  private Expression parseTernary() {
    auto condition = parseBinary(0);
    if (!current.isOperator("?")) {
      return condition;
    }
    enter();
    scope (exit) leave();
    auto result = new ConditionalExpression;
    const position = advance().position;
    result.condition = condition;
    result.whenTrue = parseExpression();
    expect(":");
    result.whenFalse = isLambdaStart ? parseLambda() : parseTernary();
    return finish(result, position, result.condition, result.whenTrue, result.whenFalse);
  }

  /// Binary operator at the current position with its precedence and number of tokens.
  private BinaryOperator binaryOperator(out int precedence, out size_t length) const {
    length = 1;
    if (current.kind != TokenKind.operator) {
      return BinaryOperator.none;
    }
    with (BinaryOperator) {
      BinaryOperator result(int level, BinaryOperator operator) {
        precedence = level;
        return operator;
      }

      switch (current.text) {
        case "||": return result(1, conditionalOr);
        case "&&": return result(2, conditionalAnd);
        case "|": return result(3, or);
        case "^": return result(4, xor);
        case "&": return result(5, and);
        case "==": return result(6, equal);
        case "!=": return result(6, notEqual);
        case "<": return result(7, less);
        case "<=": return result(7, lessOrEqual);
        case ">": {
          size_t count = 1;
          while (count < 3 && ahead(count - 1).isAdjacent && ahead(count).isOperator(">")) {
            count++;
          }
          if (ahead(count - 1).isAdjacent && ahead(count).isOperator("=")) {
            if (count == 1) {
              length = 2;
              return result(7, greaterOrEqual);
            }
            return none; // Compound assignment
          }
          length = count;
          return count == 1 ? result(7, greater) : result(8, count == 2 ? shiftRight : shiftRightUnsigned);
        }
        case "<<": return result(8, shiftLeft);
        case "+": return result(9, add);
        case "-": return result(9, subtract);
        case "*": return result(10, multiply);
        case "/": return result(10, divide);
        case "%": return result(10, remainder);
        default: return none;
      }
    }
  }

  private Expression parseBinary(int minimum) {
    auto left = parseUnary();
    while (true) {
      if (current.isKeyword("instanceof") && minimum <= 7) {
        auto test = new InstanceOfExpression;
        const position = advance().position;
        test.operand = left;
        test.isFinal = acceptKeyword("final");
        test.typeNode = parseType();
        if (current.kind == TokenKind.identifier && !current.isIdentifier("when")) {
          test.name = advance().text;
        } else if (current.isOperator("(")) {
          fail("Record patterns are not supported, use a type pattern");
        }
        left = finish(test, position, left);
        continue;
      }
      int precedence;
      size_t length;
      const operator = binaryOperator(precedence, length);
      if (operator == BinaryOperator.none || precedence < minimum) {
        return left;
      }
      const position = current.position;
      foreach (_; 0 .. length) {
        advance();
      }
      auto binary = new BinaryExpression;
      binary.operator = operator;
      binary.left = left;
      binary.right = parseBinary(precedence + 1);
      left = finish(binary, position, binary.left, binary.right);
    }
  }

  private Expression parseUnary() {
    enter();
    scope (exit) leave();
    const position = current.position;
    if (current.kind == TokenKind.operator) {
      UnaryOperator operator;
      switch (current.text) with (UnaryOperator) {
        case "+": operator = plus; break;
        case "-":
          if (ahead(1).needsNegation) {
            // The value already is the smallest number, its negation gives the same one
            advance();
            auto literal = new LiteralExpression;
            literal.constant = advance().value;
            return parsePostfix(finish(literal, position));
          }
          operator = negate;
          break;
        case "!": operator = not; break;
        case "~": operator = complement; break;
        case "++": operator = preIncrement; break;
        case "--": operator = preDecrement; break;
        case "(":
          if (auto result = parseCast()) {
            return result;
          }
          return parsePostfix(parsePrimary());
        default: return parsePostfix(parsePrimary());
      }
      advance();
      auto unary = new UnaryExpression;
      unary.operator = operator;
      unary.operand = parseUnary();
      return finish(unary, position, unary.operand);
    }
    return parsePostfix(parsePrimary());
  }

  /// Returns null if the parenthesis does not start a cast.
  private Expression parseCast() {
    const end = skipType(_index + 1);
    if (end == 0) {
      return null;
    }
    size_t close = end;
    while (_tokens[close].isOperator("&")) {
      close = skipType(close + 1);
      if (close == 0) {
        return null;
      }
    }
    if (!_tokens[close].isOperator(")")) {
      return null;
    }
    const isPrimitive = primitiveKind(_tokens[end - 1]) != TypeKind.error;
    const next = _tokens[close + 1];
    if (!isPrimitive) {
      const startsOperand = next.kind == TokenKind.identifier || next.kind == TokenKind.literal
        || next.isOperator("(") || next.isOperator("!") || next.isOperator("~")
        || (next.kind == TokenKind.keyword && next.text != "instanceof");
      if (!startsOperand) {
        return null;
      }
    }
    auto result = new CastExpression;
    const position = advance().position;
    result.typeNode = parseType();
    while (accept("&")) {
      result.typeNode.others ~= parseType();
    }
    expect(")");
    result.operand = isLambdaStart ? parseLambda() : parseUnary();
    return finish(result, position, result.operand);
  }

  /// Arguments up to and including the closing parenthesis.
  private Expression[] parseArguments() {
    Expression[] result;
    if (accept(")")) {
      return result;
    }
    do {
      result ~= parseExpression();
      if (result.length > 255) {
        fail("Too many arguments");
      }
    } while (accept(","));
    expect(")");
    return result;
  }

  private Expression parsePrimary() {
    const token = current;
    const position = token.position;
    final switch (token.kind) {
      case TokenKind.end:
        fail("Unexpected end of file");
      case TokenKind.literal: {
        if (token.needsNegation) {
          fail("The integer number is too large");
        }
        auto literal = new LiteralExpression;
        literal.constant = advance().value;
        return finish(literal, position);
      }
      case TokenKind.identifier: {
        // `int[]::new`, `List<String>::new` and `String[].class`
        const end = skipType(_index);
        if (end > _index + 1 && (_tokens[end - 1].isOperator(">") || _tokens[end - 1].isOperator("]"))) {
          if (_tokens[end].isOperator("::")) {
            return parseReference(null, parseType());
          }
          if (_tokens[end].isOperator(".") && _tokens[end + 1].isKeyword("class")) {
            return parseClassLiteral();
          }
        }
        auto name = new NameExpression;
        name.name = advance().text;
        if (accept("(")) {
          auto call = new CallExpression;
          call.name = name.name;
          call.arguments = parseArguments();
          return finish(call, position, call.arguments);
        }
        return finish(name, position);
      }
      case TokenKind.operator:
        if (accept("(")) {
          auto inner = parseExpression();
          expect(")");
          // Keeps `(a) = 1` and `(a + b)::c` simple, parentheses have no node
          return inner;
        }
        fail("Expected an expression instead of " ~ describe(token));
      case TokenKind.keyword:
        break;
    }
    switch (token.text) {
      case "null": {
        advance();
        auto literal = new LiteralExpression;
        literal.isNull = true;
        return finish(literal, position);
      }
      case "this": {
        advance();
        if (accept("(")) {
          return parseConstructorCall("this", position);
        }
        return finish(new ThisExpression, position);
      }
      case "super": {
        advance();
        if (accept("(")) {
          return parseConstructorCall("super", position);
        }
        return parseSuper(null, position);
      }
      case "new":
        advance();
        return parseNew(null, position);
      case "switch": {
        auto result = new SwitchExpression;
        result.body_ = parseSwitch(true);
        return finish(result, position, result.body_.subject);
      }
      case "void":
        return parseClassLiteral();
      default:
        if (primitiveKind(token) != TypeKind.error) {
          const end = skipType(_index);
          return _tokens[end].isOperator("::") ? parseReference(null, parseType()) : parseClassLiteral();
        }
        fail("Expected an expression instead of " ~ describe(token));
    }
  }

  private Expression parseConstructorCall(string name, Position position) {
    auto call = new CallExpression;
    call.name = name;
    call.arguments = parseArguments();
    return finish(call, position, call.arguments);
  }

  /// After `super` or `Interface.super`
  private Expression parseSuper(Expression qualifier, Position position) {
    if (current.isOperator("::")) {
      fail("'super::method' is not supported, use a lambda");
    }
    expect(".");
    auto name = expectIdentifier();
    if (!accept("(")) {
      auto field = new FieldExpression;
      field.name = name;
      auto self = new ThisExpression;
      self.position = position;
      self.isSuper = true;
      field.target = self;
      return finish(field, position, self);
    }
    auto call = new CallExpression;
    call.isSuperCall = true;
    call.target = qualifier;
    call.name = name;
    call.arguments = parseArguments();
    return finish(call, position, call.arguments);
  }

  private Expression parseClassLiteral() {
    auto result = new ClassLiteralExpression;
    const position = current.position;
    if (current.isKeyword("void")) {
      fail("Expected an expression instead of 'void'");
    }
    result.typeNode = parseType();
    expect(".");
    expectKeyword("class");
    return finish(result, position);
  }

  private Expression parseReference(Expression target, TypeNode type) {
    auto result = new ReferenceExpression;
    result.target = target;
    result.typeNode = type;
    const position = expect("::");
    result.name = acceptKeyword("new") ? "new" : expectIdentifier();
    return finish(result, position, target);
  }

  private Expression parseNew(Expression outer, Position position) {
    skipAnnotations();
    auto type = parseType(false);
    if (current.isOperator("[")) {
      if (outer !is null) {
        fail("Expected '('");
      }
      auto array = new NewArrayExpression;
      array.elementNode = type;
      while (current.isOperator("[") && !ahead(1).isOperator("]")) {
        advance();
        array.sizes ~= parseExpression();
        expect("]");
      }
      array.extraDimensions = parseDimensions();
      if (array.sizes.length + array.extraDimensions > 20) {
        fail("The array has too many dimensions");
      }
      if (array.sizes.length == 0) {
        if (!current.isOperator("{")) {
          fail("The array needs a size or an initializer");
        }
        array.initializer = parseArray();
      }
      return finish(array, position, array.sizes);
    }
    auto result = new NewExpression;
    result.outer = outer;
    result.typeNode = type;
    expect("(");
    result.arguments = parseArguments();
    if (current.isOperator("{")) {
      enter();
      scope (exit) leave();
      result.body_ = new ClassDeclaration;
      result.body_.position = position;
      parseClassBody(result.body_);
    }
    return finish(result, position, result.arguments);
  }

  private Expression parsePostfix(Expression left) {
    while (current.kind == TokenKind.operator) {
      const position = current.position;
      switch (current.text) {
        case ".": {
          advance();
          if (acceptKeyword("new")) {
            left = parseNew(left, position);
            continue;
          }
          if (current.isKeyword("class") || current.isKeyword("this")) {
            auto type = toTypeNode(left);
            if (type is null) {
              fail("Expected a name instead of " ~ describe(current));
            }
            if (acceptKeyword("class")) {
              auto literal = new ClassLiteralExpression;
              literal.typeNode = type;
              left = finish(literal, position);
            } else {
              advance();
              auto self = new ThisExpression;
              self.qualifier = type;
              left = finish(self, position);
            }
            continue;
          }
          if (acceptKeyword("super")) {
            left = parseSuper(left, position);
            continue;
          }
          TypeNode[] typeArguments;
          if (accept("<")) {
            typeArguments = parseTypeArgumentList();
          }
          const namePosition = current.position;
          const name = expectIdentifier();
          if (accept("(")) {
            auto call = new CallExpression;
            call.target = left;
            call.name = name;
            call.typeArguments = typeArguments;
            call.arguments = parseArguments();
            left = finish(call, namePosition, left ~ call.arguments);
          } else {
            auto field = new FieldExpression;
            field.target = left;
            field.name = name;
            left = finish(field, namePosition, left);
          }
          continue;
        }
        case "[": {
          advance();
          auto index = new IndexExpression;
          index.array = left;
          index.index = parseExpression();
          expect("]");
          left = finish(index, position, left, index.index);
          continue;
        }
        case "++", "--": {
          auto unary = new UnaryExpression;
          unary.operator = advance().text == "++" ? UnaryOperator.postIncrement : UnaryOperator.postDecrement;
          unary.operand = left;
          left = finish(unary, position, left);
          continue;
        }
        case "::":
          left = parseReference(left, null);
          continue;
        default:
          return left;
      }
    }
    return left;
  }

  /// Reinterpret a qualified name as a type, or return null.
  private static TypeNode toTypeNode(Expression expression) {
    string[] names;
    while (true) {
      if (auto name = cast(NameExpression) expression) {
        auto result = new TypeNode;
        result.position = expression.position;
        result.kind = TypeKind.class_;
        result.names = name.name ~ names;
        return result;
      }
      auto field = cast(FieldExpression) expression;
      if (field is null) {
        return null;
      }
      names = field.name ~ names;
      expression = field.target;
    }
  }
}
