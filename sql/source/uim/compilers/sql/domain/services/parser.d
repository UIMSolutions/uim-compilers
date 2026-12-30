module uim.compilers.sql.domain.services.parser;

import std.algorithm : among, canFind, max;
import std.conv : ConvException, to;
import std.exception : enforce;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.calendar;
import uim.compilers.sql.domain.services.numbers;
import uim.compilers.sql.domain.types;

@safe:

/// Words that cannot be names without quotes, because they continue or end a clause.
private immutable bool[string] reservedWords;

shared static this() {
  bool[string] words;
  foreach (word; ["ALL", "AND", "AS", "ASC", "BETWEEN", "BY", "CASE", "CAST", "CHECK", "CONSTRAINT", "CREATE", "CROSS",
      "DEFAULT", "DELETE", "DESC", "DISTINCT", "DROP", "ELSE", "END", "EXCEPT", "EXISTS", "FALSE", "FETCH", "FOREIGN", "FROM",
      "FULL", "GROUP", "HAVING", "ILIKE", "IN", "INNER", "INSERT", "INTERSECT", "INTO", "IS", "JOIN", "LEFT", "LIKE",
      "LIMIT", "NATURAL", "NOT", "NULL", "OFFSET", "ON", "OR", "ORDER", "OUTER", "PRIMARY", "REFERENCES", "RIGHT",
      "SELECT", "SET", "TABLE", "THEN", "TRUE", "UNION", "UNIQUE", "UPDATE", "USING", "VALUES", "WHEN", "WHERE",
      "WITH"]) {
    words[word] = true;
  }
  reservedWords = (() @trusted => cast(immutable) words)();
}

/// Can this word only be used as a name if it is quoted?
bool isReservedWord(string word) {
  return (word in reservedWords) !is null;
}

private final class SyntaxError : Exception {
  Position position;

  this(Position position, string message) {
    super(message);
    this.position = position;
  }
}

/// Builds the syntax tree. Every statement reports at most one error.
struct Parser {
  // The later phases are recursive as well, so these protect the stack of the whole compiler.
  private enum maxNesting = 64;
  private enum maxDepth = 400;

  private Token[] _tokens;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private uint _nesting;
  private uint _deepest; // expression in the current query

  this(Token[] tokens, DiagnosticBag diagnostics) {
    _tokens = tokens;
    _diagnostics = diagnostics;
  }

  Statement[] parse() {
    Statement[] statements;
    while (token.kind != TokenKind.endOfFile && !_diagnostics.isFull) {
      if (acceptSymbol(";")) {
        continue;
      }
      _nesting = 0;
      _deepest = 0;
      const position = token.position;
      try {
        auto statement = parseStatement();
        statement.position = position;
        if (token.kind != TokenKind.endOfFile && !token.isSymbol(";")) {
          throw expected("';'");
        }
        statements ~= statement;
      } catch (SyntaxError error) {
        _diagnostics.error(error.position, error.msg);
        while (token.kind != TokenKind.endOfFile && !token.isSymbol(";")) {
          _index++;
        }
      }
    }
    return statements;
  }

  // Tokens

  private ref const(Token) token() const {
    return _tokens[_index];
  }

  private ref const(Token) nextToken(size_t offset = 1) const {
    return _index + offset < _tokens.length ? _tokens[_index + offset] : _tokens[$ - 1];
  }

  private bool acceptSymbol(string symbol) {
    if (!token.isSymbol(symbol)) {
      return false;
    }
    _index++;
    return true;
  }

  private void expectSymbol(string symbol) {
    if (!acceptSymbol(symbol)) {
      throw expected("'" ~ symbol ~ "'");
    }
  }

  /// Accept a sequence of keywords.
  private bool accept(string[] words...) {
    foreach (i, word; words) {
      if (!nextToken(i).isWord(word)) {
        return false;
      }
    }
    _index += words.length;
    return true;
  }

  private void expect(string word) {
    if (!accept(word)) {
      throw expected(word);
    }
  }

  private SyntaxError expected(string what) const {
    string found;
    switch (token.kind) {
      case TokenKind.endOfFile:
        found = "the end of the script";
        break;
      case TokenKind.text:
        found = "a text";
        break;
      default:
        found = "'" ~ token.text ~ "'";
    }
    return new SyntaxError(token.position, "Expected " ~ what ~ " but found " ~ found);
  }

  private bool isName() const {
    return token.kind == TokenKind.quotedName || (token.kind == TokenKind.word && !isReservedWord(token.keyword));
  }

  private string expectName(string what) {
    if (!isName) {
      throw expected(what);
    }
    return _tokens[_index++].text;
  }

  private string[] parseNames(string what) {
    string[] names;
    expectSymbol("(");
    do {
      names ~= expectName(what);
    } while (acceptSymbol(","));
    expectSymbol(")");
    return names;
  }

  /// Returns null if there is no label.
  private string parseLabel() {
    return accept("AS") ? expectName("a name") : isName ? expectName("a name") : null;
  }

  private void enter() {
    if (++_nesting > maxNesting) {
      throw new SyntaxError(token.position, "The statement is nested too deeply");
    }
  }

  private void leave() {
    _nesting--;
  }

  // Statements

  private Statement parseStatement() {
    if (token.isWord("SELECT") || token.isWord("WITH") || token.isWord("VALUES") || token.isSymbol("(")) {
      auto statement = new QueryStatement;
      statement.query = parseQuery();
      return statement;
    }
    if (accept("EXPLAIN")) {
      auto statement = new QueryStatement;
      statement.query = parseQuery();
      statement.isExplained = true;
      return statement;
    }
    if (accept("INSERT")) {
      return parseInsert();
    }
    if (accept("UPDATE")) {
      return parseUpdate();
    }
    if (accept("DELETE")) {
      expect("FROM");
      auto statement = new DeleteStatement;
      statement.table = expectName("a table name");
      statement.label = parseLabel();
      statement.where = accept("WHERE") ? parseExpression() : null;
      return statement;
    }
    if (accept("CREATE")) {
      return parseCreate();
    }
    if (accept("DROP")) {
      return parseDrop();
    }
    if (accept("ALTER")) {
      return parseAlter();
    }
    return parseTransaction();
  }

  private Statement parseTransaction() {
    auto statement = new TransactionStatement;
    if (accept("BEGIN") || accept("START", "TRANSACTION")) {
      statement.action = TransactionAction.begin;
    } else if (accept("COMMIT")) {
      statement.action = TransactionAction.commit;
    } else if (accept("ROLLBACK")) {
      statement.action = TransactionAction.rollback;
    } else {
      throw expected("a statement");
    }
    if (!accept("TRANSACTION")) {
      accept("WORK");
    }
    return statement;
  }

  private Statement parseInsert() {
    expect("INTO");
    auto statement = new InsertStatement;
    statement.table = expectName("a table name");
    if (accept("DEFAULT", "VALUES")) {
      return statement;
    }
    // A query in parentheses may follow as well
    if (token.isSymbol("(") && !nextToken.isWord("SELECT") && !nextToken.isWord("WITH") && !nextToken.isWord("VALUES")
      && !nextToken.isSymbol("(")) {
      statement.columns = parseNames("a column name");
    }
    statement.source = parseQuery();
    return statement;
  }

  private Statement parseUpdate() {
    auto statement = new UpdateStatement;
    statement.table = expectName("a table name");
    statement.label = parseLabel();
    expect("SET");
    do {
      Assignment assignment;
      assignment.position = token.position;
      assignment.column = expectName("a column name");
      expectSymbol("=");
      assignment.value = token.isWord("DEFAULT") ? parseDefault() : parseExpression();
      statement.assignments ~= assignment;
    } while (acceptSymbol(","));
    statement.where = accept("WHERE") ? parseExpression() : null;
    return statement;
  }

  private Statement parseCreate() {
    if (accept("TABLE")) {
      return parseCreateTable();
    }
    if (accept("VIEW")) {
      auto statement = new CreateViewStatement;
      statement.name = expectName("a view name");
      if (token.isSymbol("(")) {
        statement.columns = parseNames("a column name");
      }
      expect("AS");
      statement.query = parseQuery();
      return statement;
    }
    auto statement = new CreateIndexStatement;
    statement.isUnique = accept("UNIQUE");
    if (!accept("INDEX")) {
      throw expected(statement.isUnique ? "INDEX" : "TABLE, VIEW or INDEX");
    }
    statement.ignoresExisting = accept("IF", "NOT", "EXISTS");
    statement.name = expectName("an index name");
    expect("ON");
    statement.table = expectName("a table name");
    statement.columns = parseNames("a column name");
    return statement;
  }

  private Statement parseCreateTable() {
    auto statement = new CreateTableStatement;
    statement.ignoresExisting = accept("IF", "NOT", "EXISTS");
    statement.name = expectName("a table name");
    expectSymbol("(");
    do {
      if (!parseTableConstraint(statement)) {
        parseColumn(statement);
      }
    } while (acceptSymbol(","));
    expectSymbol(")");
    return statement;
  }

  private bool parseTableConstraint(CreateTableStatement statement) {
    const position = token.position;
    const name = accept("CONSTRAINT") ? expectName("a constraint name") : null;
    if (accept("PRIMARY")) {
      expect("KEY");
      statement.keys ~= KeyClause(name, parseNames("a column name"), true, position);
    } else if (accept("UNIQUE")) {
      statement.keys ~= KeyClause(name, parseNames("a column name"), false, position);
    } else if (accept("CHECK")) {
      statement.checks ~= CheckClause(name, parseParenthesized(), position);
    } else if (accept("FOREIGN")) {
      expect("KEY");
      auto columns = parseNames("a column name");
      expect("REFERENCES");
      statement.foreignKeys ~= parseReference(name, columns, position);
    } else if (name.length) {
      throw expected("PRIMARY KEY, UNIQUE, CHECK or FOREIGN KEY");
    } else {
      return false;
    }
    return true;
  }

  private ForeignKeyClause parseReference(string name, string[] columns, Position position) {
    ForeignKeyClause clause;
    clause.name = name;
    clause.columns = columns;
    clause.position = position;
    clause.table = expectName("a table name");
    if (token.isSymbol("(")) {
      clause.targetColumns = parseNames("a column name");
    }
    while (accept("ON")) {
      const isDelete = accept("DELETE");
      if (!isDelete) {
        expect("UPDATE");
      }
      const actionPosition = token.position;
      auto action = ReferentialAction.restrict;
      if (accept("CASCADE")) {
        action = ReferentialAction.cascade;
      } else if (accept("SET", "NULL")) {
        action = ReferentialAction.setNull;
      } else if (!accept("RESTRICT") && !accept("NO", "ACTION")) {
        throw expected("CASCADE, SET NULL, RESTRICT or NO ACTION");
      }
      if (isDelete) {
        clause.onDelete = action;
      } else if (action != ReferentialAction.restrict) {
        throw new SyntaxError(actionPosition, "ON UPDATE only supports RESTRICT and NO ACTION");
      }
    }
    return clause;
  }

  private void parseColumn(CreateTableStatement statement) {
    ColumnClause column;
    column.position = token.position;
    column.name = expectName("a column name");
    column.type = parseTypeName();
    while (true) {
      const position = token.position;
      const name = accept("CONSTRAINT") ? expectName("a constraint name") : null;
      if (accept("NOT", "NULL")) {
        column.isRequired = true;
      } else if (accept("NULL")) {
        // The default
      } else if (accept("DEFAULT")) {
        column.defaultValue = parseAdditive();
      } else if (accept("PRIMARY")) {
        expect("KEY");
        statement.keys ~= KeyClause(name, [column.name], true, position);
      } else if (accept("UNIQUE")) {
        statement.keys ~= KeyClause(name, [column.name], false, position);
      } else if (accept("CHECK")) {
        statement.checks ~= CheckClause(name, parseParenthesized(), position);
      } else if (accept("REFERENCES")) {
        statement.foreignKeys ~= parseReference(name, [column.name], position);
      } else if (accept("AUTO_INCREMENT") || accept("AUTOINCREMENT")) {
        column.isIdentity = true;
      } else if (accept("GENERATED")) {
        if (!accept("ALWAYS")) {
          expect("BY");
          expect("DEFAULT");
        }
        expect("AS");
        expect("IDENTITY");
        column.isIdentity = true;
      } else if (name.length) {
        throw expected("a constraint");
      } else {
        break;
      }
    }
    statement.columns ~= column;
  }

  private Expression parseParenthesized() {
    expectSymbol("(");
    auto expression = parseExpression();
    expectSymbol(")");
    return expression;
  }

  private Statement parseDrop() {
    auto statement = new DropStatement;
    if (accept("TABLE")) {
      statement.target = DropTarget.table;
    } else if (accept("VIEW")) {
      statement.target = DropTarget.view;
    } else if (accept("INDEX")) {
      statement.target = DropTarget.index;
    } else {
      throw expected("TABLE, VIEW or INDEX");
    }
    statement.ignoresMissing = accept("IF", "EXISTS");
    statement.name = expectName("a name");
    return statement;
  }

  private Statement parseAlter() {
    expect("TABLE");
    auto statement = new AlterTableStatement;
    statement.table = expectName("a table name");
    if (accept("ADD")) {
      accept("COLUMN");
      statement.action = AlterAction.addColumn;
      statement.addition = new CreateTableStatement;
      parseColumn(statement.addition);
    } else if (accept("DROP")) {
      accept("COLUMN");
      statement.action = AlterAction.dropColumn;
      statement.name = expectName("a column name");
    } else {
      if (!accept("RENAME")) {
        throw expected("ADD, DROP or RENAME");
      }
      if (accept("TO")) {
        statement.action = AlterAction.renameTable;
      } else {
        accept("COLUMN");
        statement.action = AlterAction.renameColumn;
        statement.name = expectName("a column name");
        expect("TO");
      }
      statement.newName = expectName("a name");
    }
    return statement;
  }

  // Queries

  private Query parseQuery() {
    enter();
    scope (exit) leave();
    auto query = new Query;
    query.position = token.position;
    if (accept("WITH")) {
      query.isRecursive = accept("RECURSIVE");
      do {
        CommonTable table;
        table.position = token.position;
        table.name = expectName("a name");
        if (token.isSymbol("(")) {
          table.columns = parseNames("a column name");
        }
        expect("AS");
        expectSymbol("(");
        table.query = parseQuery();
        expectSymbol(")");
        query.commonTables ~= table;
      } while (acceptSymbol(","));
    }
    query.content = parseSetBody();
    if (accept("ORDER")) {
      expect("BY");
      do {
        query.order ~= parseSortItem();
      } while (acceptSymbol(","));
    }
    if (accept("LIMIT")) {
      query.limit = accept("ALL") ? null : parseAdditive();
    }
    if (accept("OFFSET")) {
      query.offset = parseAdditive();
      if (!accept("ROWS")) {
        accept("ROW");
      }
    }
    if (query.limit is null && accept("FETCH")) {
      if (!accept("FIRST")) {
        expect("NEXT");
      }
      query.limit = parseAdditive();
      if (!accept("ROWS")) {
        expect("ROW");
      }
      expect("ONLY");
    }
    return query;
  }

  private SortItem parseSortItem() {
    SortItem item;
    item.expression = parseExpression();
    item.isDescending = !accept("ASC") && accept("DESC");
    // NULL counts as the largest value
    item.nullsFirst = item.isDescending;
    if (accept("NULLS")) {
      item.nullsFirst = accept("FIRST");
      if (!item.nullsFirst) {
        expect("LAST");
      }
    }
    return item;
  }

  /// INTERSECT binds more tightly than UNION and EXCEPT.
  private QueryBody parseSetBody() {
    auto left = parseIntersection();
    uint count;
    while (token.isWord("UNION") || token.isWord("EXCEPT")) {
      const operator = token.isWord("UNION") ? SetOperator.union_ : SetOperator.except;
      _index++;
      left = combine(operator, left, () => parseIntersection(), ++count);
    }
    return left;
  }

  private QueryBody parseIntersection() {
    auto left = parseSimpleBody();
    uint count;
    while (accept("INTERSECT")) {
      left = combine(SetOperator.intersect, left, () => parseSimpleBody(), ++count);
    }
    return left;
  }

  private QueryBody combine(SetOperator operator, QueryBody left, scope QueryBody delegate() @safe parseRight,
    uint count) {
    if (count > maxDepth / 2) {
      throw new SyntaxError(token.position, "The statement combines too many queries");
    }
    auto result = new SetBody;
    result.position = left.position;
    result.operator = operator;
    result.keepsDuplicates = accept("ALL");
    if (!result.keepsDuplicates) {
      accept("DISTINCT");
    }
    result.left = left;
    result.right = parseRight();
    return result;
  }

  private QueryBody parseSimpleBody() {
    const position = token.position;
    QueryBody result;
    if (accept("SELECT")) {
      result = parseSelect();
    } else if (accept("VALUES")) {
      auto values = new ValuesBody;
      do {
        Expression[] row;
        expectSymbol("(");
        do {
          row ~= token.isWord("DEFAULT") ? parseDefault() : parseExpression();
        } while (acceptSymbol(","));
        expectSymbol(")");
        values.rows ~= row;
      } while (acceptSymbol(","));
      result = values;
    } else if (acceptSymbol("(")) {
      auto nested = new NestedBody;
      nested.query = parseQuery();
      expectSymbol(")");
      result = nested;
    } else {
      throw expected("SELECT");
    }
    result.position = position;
    return result;
  }

  private Expression parseDefault() {
    auto result = new DefaultExpression;
    result.position = token.position;
    expect("DEFAULT");
    return result;
  }

  private QueryBody parseSelect() {
    auto result = new SelectBody;
    result.isDistinct = accept("DISTINCT");
    if (!result.isDistinct) {
      accept("ALL");
    }
    do {
      result.items ~= parseSelectItem();
    } while (acceptSymbol(","));
    if (accept("FROM")) {
      result.from = parseTables();
    }
    result.where = accept("WHERE") ? parseExpression() : null;
    if (accept("GROUP")) {
      expect("BY");
      do {
        result.groups ~= parseExpression();
      } while (acceptSymbol(","));
    }
    result.having = accept("HAVING") ? parseExpression() : null;
    return result;
  }

  private SelectItem parseSelectItem() {
    const position = token.position;
    auto star = new StarExpression;
    star.position = position;
    if (acceptSymbol("*")) {
      return SelectItem(star);
    }
    if (isName && nextToken.isSymbol(".") && nextToken(2).isSymbol("*")) {
      star.table = expectName("a table name");
      _index += 2;
      return SelectItem(star);
    }
    auto expression = parseExpression();
    return SelectItem(expression, parseLabel());
  }

  private TableReference parseTables() {
    auto left = parseJoins();
    uint count;
    while (acceptSymbol(",")) {
      left = join(JoinType.cross, left, parseJoins(), ++count);
    }
    return left;
  }

  private JoinedTable join(JoinType type, TableReference left, TableReference right, uint count) {
    if (count > maxNesting) {
      throw new SyntaxError(right.position, "The query joins too many tables");
    }
    auto result = new JoinedTable;
    result.position = right.position;
    result.type = type;
    result.left = left;
    result.right = right;
    return result;
  }

  private TableReference parseJoins() {
    auto left = parseTable();
    uint count;
    while (true) {
      JoinType type;
      if (accept("CROSS")) {
        type = JoinType.cross;
      } else if (accept("LEFT")) {
        type = JoinType.left;
      } else if (accept("RIGHT")) {
        type = JoinType.right;
      } else if (accept("FULL")) {
        type = JoinType.full;
      } else if (accept("INNER") || token.isWord("JOIN")) {
        type = JoinType.inner;
      } else {
        return left;
      }
      if (type != JoinType.cross && type != JoinType.inner) {
        accept("OUTER");
      }
      expect("JOIN");
      auto result = join(type, left, parseTable(), ++count);
      if (type != JoinType.cross) {
        if (token.isWord("USING")) {
          _index++;
          result.shared_ = parseNames("a column name");
        } else {
          if (!accept("ON")) {
            throw expected("ON or USING");
          }
          result.condition = parseExpression();
        }
      }
      left = result;
    }
  }

  private TableReference parseTable() {
    const position = token.position;
    if (!acceptSymbol("(")) {
      auto table = new NamedTable;
      table.position = position;
      table.name = expectName("a table name");
      table.label = parseLabel();
      return table;
    }
    if (!token.isWord("SELECT") && !token.isWord("WITH") && !token.isWord("VALUES")) {
      enter();
      scope (exit) leave();
      auto tables = parseJoins();
      expectSymbol(")");
      return tables;
    }
    auto table = new DerivedTable;
    table.position = position;
    table.query = parseQuery();
    expectSymbol(")");
    table.label = parseLabel();
    if (table.label.length && token.isSymbol("(")) {
      table.columns = parseNames("a column name");
    }
    return table;
  }

  // Expressions

  private Expression parseExpression() {
    enter();
    scope (exit) leave();
    return parseOr();
  }

  /// Set the position and the depth of a new expression.
  private T complete(T : Expression)(T expression, Position position, uint queryDepth = 0) {
    expression.position = position;
    uint depth = queryDepth;
    foreach (child; expression.children) {
      depth = max(depth, child.depth);
    }
    expression.depth = depth + 1;
    if (expression.depth > maxDepth) {
      throw new SyntaxError(position, "The expression is too complex");
    }
    _deepest = max(_deepest, expression.depth);
    return expression;
  }

  private Expression binary(Operator operator, Expression left, Expression right, Position position) {
    auto result = new BinaryExpression;
    result.operator = operator;
    result.left = left;
    result.right = right;
    return complete(result, position);
  }

  private Expression parseOr() {
    auto left = parseAnd();
    while (token.isWord("OR")) {
      const position = _tokens[_index++].position;
      left = binary(Operator.or, left, parseAnd(), position);
    }
    return left;
  }

  private Expression parseAnd() {
    auto left = parseNot();
    while (token.isWord("AND")) {
      const position = _tokens[_index++].position;
      left = binary(Operator.and, left, parseNot(), position);
    }
    return left;
  }

  private Expression parseNot() {
    const position = token.position;
    if (!accept("NOT")) {
      return parsePredicate();
    }
    enter();
    scope (exit) leave();
    auto result = new UnaryExpression;
    result.isNot = true;
    result.operand = parseNot();
    return complete(result, position);
  }

  private Expression parsePredicate() {
    auto left = parseAdditive();
    while (true) {
      const position = token.position;
      if (token.kind == TokenKind.symbol) {
        const operator = comparison(token.text);
        if (operator == Operator.or) {
          return left;
        }
        _index++;
        left = binary(operator, left, parseAdditive(), position);
      } else if (accept("IS")) {
        left = parseIs(left, position);
      } else {
        const isNegated = token.isWord("NOT")
          && nextToken.keyword.among("LIKE", "ILIKE", "BETWEEN", "IN");
        if (isNegated) {
          _index++;
        }
        if (token.isWord("LIKE") || token.isWord("ILIKE")) {
          auto result = new LikeExpression;
          result.ignoresCase = token.isWord("ILIKE");
          _index++;
          result.isNegated = isNegated;
          result.operand = left;
          result.pattern = parseAdditive();
          result.escape = accept("ESCAPE") ? parseAdditive() : null;
          left = complete(result, position);
        } else if (accept("BETWEEN")) {
          auto result = new BetweenExpression;
          result.isNegated = isNegated;
          result.operand = left;
          result.low = parseAdditive();
          expect("AND");
          result.high = parseAdditive();
          left = complete(result, position);
        } else if (accept("IN")) {
          left = parseIn(left, isNegated, position);
        } else {
          return left;
        }
      }
    }
  }

  /// Returns `or` for all other symbols.
  private static Operator comparison(string symbol) {
    switch (symbol) {
      case "=": return Operator.equal;
      case "<>", "!=": return Operator.notEqual;
      case "<": return Operator.less;
      case "<=": return Operator.lessEqual;
      case ">": return Operator.greater;
      case ">=": return Operator.greaterEqual;
      default: return Operator.or;
    }
  }

  private Expression parseIs(Expression left, Position position) {
    const isNegated = accept("NOT");
    if (accept("DISTINCT", "FROM")) {
      return binary(isNegated ? Operator.notDistinctFrom : Operator.distinctFrom, left, parseAdditive(), position);
    }
    auto result = new TestExpression;
    result.operand = left;
    result.isNegated = isNegated;
    if (accept("TRUE")) {
      result.tested = Value.ofBoolean(true);
    } else if (accept("FALSE")) {
      result.tested = Value.ofBoolean(false);
    } else if (!accept("NULL")) {
      throw expected("NULL, TRUE, FALSE or DISTINCT FROM");
    }
    return complete(result, position);
  }

  private Expression parseIn(Expression left, bool isNegated, Position position) {
    auto result = new InExpression;
    result.isNegated = isNegated;
    result.operand = left;
    expectSymbol("(");
    uint depth;
    if (token.isWord("SELECT") || token.isWord("WITH") || token.isWord("VALUES")) {
      result.query = parseSubquery(depth);
    } else {
      do {
        result.items ~= parseExpression();
      } while (acceptSymbol(","));
    }
    expectSymbol(")");
    return complete(result, position, depth);
  }

  /// Params: depth = set to the depth of the deepest expression in the query
  private Query parseSubquery(out uint depth) {
    const outer = _deepest;
    _deepest = 0;
    auto query = parseQuery();
    depth = _deepest;
    _deepest = outer;
    return query;
  }

  private Expression parseAdditive() {
    auto left = parseMultiplicative();
    while (token.isSymbol("+") || token.isSymbol("-") || token.isSymbol("||")) {
      const operator = token.isSymbol("+") ? Operator.add : token.isSymbol("-") ? Operator.subtract : Operator.concatenate;
      const position = _tokens[_index++].position;
      left = binary(operator, left, parseMultiplicative(), position);
    }
    return left;
  }

  private Expression parseMultiplicative() {
    auto left = parseSigned();
    while (token.isSymbol("*") || token.isSymbol("/") || token.isSymbol("%")) {
      const operator = token.isSymbol("*") ? Operator.multiply : token.isSymbol("/") ? Operator.divide : Operator.modulo;
      const position = _tokens[_index++].position;
      left = binary(operator, left, parseSigned(), position);
    }
    return left;
  }

  private Expression parseSigned() {
    const position = token.position;
    if (!token.isSymbol("-") && !token.isSymbol("+")) {
      return parsePrimary();
    }
    enter();
    scope (exit) leave();
    if (acceptSymbol("+")) {
      return parseSigned();
    }
    expectSymbol("-");
    auto result = new UnaryExpression;
    result.operand = parseSigned();
    return complete(result, position);
  }

  private Expression literal(Value value, Position position) {
    auto result = new LiteralExpression;
    result.value = value;
    return complete(result, position);
  }

  private Expression parsePrimary() {
    const start = token;
    switch (start.kind) {
      case TokenKind.integer:
      case TokenKind.decimal:
      case TokenKind.floating:
        _index++;
        return literal(parseNumber(start), start.position);
      case TokenKind.text:
        _index++;
        return literal(Value.ofText(start.text), start.position);
      case TokenKind.quotedName:
        return parseNamed();
      case TokenKind.symbol:
        if (!acceptSymbol("(")) {
          throw expected("an expression");
        }
        if (token.isWord("SELECT") || token.isWord("WITH") || token.isWord("VALUES")) {
          _index--;
          return parseQueryExpression(false, start.position);
        }
        auto expression = parseExpression();
        expectSymbol(")");
        return expression;
      case TokenKind.word:
        return parseWord();
      default:
        throw expected("an expression");
    }
  }

  private static Value parseNumber(const Token token) {
    try {
      switch (token.kind) {
        case TokenKind.integer:
          return Value.ofInteger(token.text.to!long);
        case TokenKind.decimal:
          return parseDecimal(token.text);
        default:
          return Value.ofFloating(finite(token.text.to!double));
      }
    } catch (ConvException) {
    } catch (SqlRuntimeException) {
    }
    throw new SyntaxError(token.position, "The number " ~ token.text ~ " is out of range");
  }

  private Expression parseQueryExpression(bool isExists, Position position) {
    auto result = new QueryExpression;
    result.isExists = isExists;
    uint depth;
    expectSymbol("(");
    result.query = parseSubquery(depth);
    expectSymbol(")");
    return complete(result, position, depth);
  }

  private Expression parseWord() {
    const start = token;
    switch (start.keyword) {
      case "NULL":
        _index++;
        return literal(Value.init, start.position);
      case "TRUE", "FALSE":
        _index++;
        return literal(Value.ofBoolean(start.keyword == "TRUE"), start.position);
      case "DATE", "TIMESTAMP":
        if (nextToken.kind != TokenKind.text) {
          return parseNamed();
        }
        _index++;
        const text = _tokens[_index++].text;
        try {
          return literal(parseTemporal(text, start.isWord("DATE") ? DataKind.date : DataKind.timestamp), start.position);
        } catch (ConvException) {
          throw new SyntaxError(start.position, "'" ~ text ~ "' is not a valid " ~ (start.isWord("DATE") ? "date" : "timestamp"));
        }
      case "EXISTS":
        _index++;
        return parseQueryExpression(true, start.position);
      case "CASE":
        return parseCase();
      case "CAST":
        return parseCast();
      case "CURRENT_DATE", "CURRENT_TIMESTAMP":
        if (nextToken.isSymbol("(")) {
          return parseNamed();
        }
        _index++;
        auto call = new CallExpression;
        call.name = start.keyword;
        return complete(call, start.position);
      case "LEFT", "RIGHT":
        if (nextToken.isSymbol("(")) {
          return parseCall();
        }
        throw expected("an expression");
      default:
        return parseNamed();
    }
  }

  /// Column or function
  private Expression parseNamed() {
    if (token.kind == TokenKind.word && nextToken.isSymbol("(") && isName) {
      return parseCall();
    }
    const position = token.position;
    auto result = new ColumnExpression;
    result.name = expectName("an expression");
    if (acceptSymbol(".")) {
      result.table = result.name;
      result.name = expectName("a column name");
    }
    return complete(result, position);
  }

  private Expression parseCall() {
    const position = token.position;
    auto call = new CallExpression;
    call.name = _tokens[_index++].keyword;
    expectSymbol("(");
    if (acceptSymbol("*")) {
      call.isStar = true;
    } else if (call.name == "EXTRACT") {
      call.arguments ~= literal(Value.ofText(token.keyword), token.position);
      if (!isDatePart(token.keyword)) {
        throw expected("a part of a date such as YEAR");
      }
      _index++;
      expect("FROM");
      call.arguments ~= parseExpression();
    } else if (!token.isSymbol(")")) {
      call.isDistinct = accept("DISTINCT");
      call.arguments ~= parseExpression();
      if (call.name == "SUBSTRING" && accept("FROM")) {
        call.arguments ~= parseExpression();
        if (accept("FOR")) {
          call.arguments ~= parseExpression();
        }
      }
      while (acceptSymbol(",")) {
        call.arguments ~= parseExpression();
      }
    }
    expectSymbol(")");
    if (token.isWord("OVER")) {
      throw new SyntaxError(token.position, "Window functions are not supported");
    }
    return complete(call, position);
  }

  private Expression parseCase() {
    const position = token.position;
    auto result = new CaseExpression;
    expect("CASE");
    if (!token.isWord("WHEN")) {
      result.operand = parseExpression();
    }
    do {
      expect("WHEN");
      result.conditions ~= parseExpression();
      expect("THEN");
      result.results ~= parseExpression();
    } while (token.isWord("WHEN"));
    result.otherwise = accept("ELSE") ? parseExpression() : null;
    expect("END");
    return complete(result, position);
  }

  private Expression parseCast() {
    const position = token.position;
    auto result = new CastExpression;
    expect("CAST");
    expectSymbol("(");
    result.operand = parseExpression();
    expect("AS");
    result.type = parseTypeName();
    expectSymbol(")");
    return complete(result, position);
  }

  private TypeName parseTypeName() {
    TypeName type;
    type.position = token.position;
    if (token.kind != TokenKind.word || isReservedWord(token.keyword)) {
      throw expected("a data type");
    }
    type.name = _tokens[_index++].keyword;
    if (type.name == "DOUBLE") {
      accept("PRECISION");
    } else if (type.name == "CHARACTER" && accept("VARYING")) {
      type.name = "VARCHAR";
    }
    if (acceptSymbol("(")) {
      do {
        if (token.kind != TokenKind.integer) {
          throw expected("a number");
        }
        try {
          type.arguments ~= token.text.to!uint;
        } catch (ConvException) {
          throw new SyntaxError(token.position, "The number " ~ token.text ~ " is out of range");
        }
        _index++;
      } while (acceptSymbol(","));
      expectSymbol(")");
    }
    return type;
  }
}
