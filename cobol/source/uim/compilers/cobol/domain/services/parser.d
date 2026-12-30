module uim.compilers.cobol.domain.services.parser;

import std.algorithm : among, canFind;
import std.conv : to;
import std.uni : toUpper;
import std.utf : toUTF32;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services.functions;
import uim.compilers.cobol.domain.services.reservedwords;
import uim.compilers.cobol.domain.types;

@safe:

/// Leaves the current sentence or entry. The message is already recorded.
private final class SyntaxError : Exception {
  this() pure nothrow {
    super("Syntax error");
  }
}

/// Builds the syntax tree of all programs in a source text.
struct Parser {
  private enum maxDepth = 150; /// Nesting of statements, conditions and expressions

  private Token[] _tokens;
  private size_t _next;
  private DiagnosticBag _diagnostics;
  private int _depth;
  private const(ExternalFunction)[] _externals;
  private bool _hasAllFunctions; /// REPOSITORY. FUNCTION ALL INTRINSIC

  this(Token[] tokens, DiagnosticBag diagnostics, const(ExternalFunction)[] externals = null) {
    _externals = externals;
    _tokens = tokens;
    _diagnostics = diagnostics;
  }

  /// Programs in the order of the source, the first one is the main program.
  ProgramUnit[] parse() {
    ProgramUnit[] units;
    while (peek.kind != TokenKind.eof && !_diagnostics.isFull) {
      const start = _next;
      try {
        units ~= parseProgram();
      } catch (SyntaxError) {
        // Without a header, the rest cannot be interpreted
        while (peek.kind != TokenKind.eof && !(peek.isWord("PROGRAM-ID") && _next > start + 3)) {
          _next++;
        }
      }
    }
    if (units.length == 0 && !_diagnostics.hasErrors) {
      _diagnostics.error(peek.position, "The program is empty");
    }
    return units;
  }

  // Tokens

  private Token peek(size_t distance = 0) const pure nothrow @nogc {
    const index = _next + distance;
    return _tokens[index < _tokens.length ? index : _tokens.length - 1];
  }

  private Token take() {
    const token = peek;
    if (_next + 1 < _tokens.length) {
      _next++;
    }
    return token;
  }

  private SyntaxError fail(string message) {
    return fail(peek.position, message);
  }

  private SyntaxError fail(Position position, string message) {
    _diagnostics.error(position, message);
    return new SyntaxError;
  }

  private SyntaxError unexpected(string expected) {
    return fail("Expected " ~ expected ~ " instead of " ~ peek.toString);
  }

  private bool at(string word) const {
    return peek.isWord(word);
  }

  private bool accept(string word) {
    if (at(word)) {
      take();
      return true;
    }
    return false;
  }

  private bool acceptSymbol(string symbol) {
    if (peek.isSymbol(symbol)) {
      take();
      return true;
    }
    return false;
  }

  private void expect(string word) {
    if (!accept(word)) {
      throw unexpected(word);
    }
  }

  private void expectSymbol(string symbol) {
    if (!acceptSymbol(symbol)) {
      throw unexpected("'" ~ symbol ~ "'");
    }
  }

  private void expectPeriod() {
    if (peek.kind != TokenKind.period) {
      throw unexpected("'.'");
    }
    take();
  }

  private void skipPast(TokenKind kind) {
    while (peek.kind != kind && peek.kind != TokenKind.eof) {
      take();
    }
    take();
  }

  private bool atName() const {
    return peek.kind == TokenKind.word && !isReserved(peek.text);
  }

  private string expectName(string description) {
    if (peek.kind == TokenKind.word && isReserved(peek.text)) {
      throw fail("Expected " ~ description ~ ", but '" ~ peek.text ~ "' is a reserved word");
    }
    if (peek.kind != TokenKind.word) {
      throw unexpected(description);
    }
    return take().text;
  }

  private void enter() {
    if (++_depth > maxDepth) {
      throw fail("The program is nested too deeply");
    }
  }

  private void leave() {
    _depth--;
  }

  // Divisions

  private ProgramUnit parseProgram() {
    auto unit = new ProgramUnit;
    _depth = 0;
    if (at("IDENTIFICATION") || at("ID")) {
      take();
      expect("DIVISION");
      expectPeriod();
    }
    unit.position = peek.position;
    expect("PROGRAM-ID");
    if (peek.kind == TokenKind.period) {
      take();
    }
    unit.name = peek.kind == TokenKind.text ? take().text.toUpper : expectName("the program name");
    if (accept("IS")) {
    }
    if (accept("INITIAL") || peek.text.among("RECURSIVE", "COMMON")) {
      throw fail("The attributes INITIAL, RECURSIVE and COMMON are not supported");
    }
    accept("PROGRAM");
    expectPeriod();
    while (peek.text.among("AUTHOR", "INSTALLATION", "DATE-WRITTEN", "DATE-COMPILED", "SECURITY", "REMARKS")) {
      take();
    }

    if (at("ENVIRONMENT")) {
      parseEnvironment();
    }
    if (at("DATA") && peek(1).isWord("DIVISION")) {
      take();
      take();
      expectPeriod();
      parseData(unit);
    }
    if (at("PROCEDURE")) {
      parseProcedureDivision(unit);
    } else if (!at("END") && !atProgramStart && peek.kind != TokenKind.eof) {
      throw unexpected("PROCEDURE DIVISION");
    }
    while (at("END") && peek(1).isWord("PROGRAM")) {
      take();
      take();
      take();
      expectPeriod();
    }
    return unit;
  }

  private bool atProgramStart() const {
    return at("PROGRAM-ID") || ((at("IDENTIFICATION") || at("ID")) && peek(1).isWord("DIVISION"));
  }

  private void parseEnvironment() {
    take();
    expect("DIVISION");
    expectPeriod();
    while (!(at("DATA") && peek(1).isWord("DIVISION")) && !at("PROCEDURE") && !atProgramStart
        && peek.kind != TokenKind.eof) {
      if (peek.text.among("INPUT-OUTPUT", "FILE-CONTROL")) {
        throw fail("Files are not supported");
      }
      if (at("FUNCTION") && peek(1).isWord("ALL")) {
        _hasAllFunctions = true;
      }
      if (peek.text.among("DECIMAL-POINT", "CURRENCY")) {
        throw fail(peek.text ~ " is not supported");
      }
      take();
    }
  }

  private void parseData(ProgramUnit unit) {
    while (peek.kind == TokenKind.word && peek(1).isWord("SECTION")) {
      const section = take();
      take();
      expectPeriod();
      switch (section.text) {
        case "WORKING-STORAGE": unit.storage ~= parseEntries(); break;
        case "LOCAL-STORAGE": unit.localStorage ~= parseEntries(); break;
        case "LINKAGE": unit.linkage ~= parseEntries(); break;
        case "FILE": throw fail(section.position, "Files are not supported");
        default: throw fail(section.position, "The section " ~ section.text ~ " is not supported");
      }
    }
  }

  private DataEntry[] parseEntries() {
    DataEntry[] entries;
    while (peek.kind == TokenKind.number && !_diagnostics.isFull) {
      try {
        entries ~= parseEntry();
      } catch (SyntaxError) {
        _depth = 0;
        skipPast(TokenKind.period);
      }
    }
    return entries;
  }

  private DataEntry parseEntry() {
    DataEntry entry;
    entry.position = peek.position;
    entry.level = expectInteger("a level number");
    if (entry.level == 66) {
      throw fail(entry.position, "RENAMES is not supported");
    }
    if (entry.level == 0 || (entry.level > 49 && entry.level != 77 && entry.level != 88)) {
      throw fail(entry.position, "The level number has to be 1 to 49, 77 or 88");
    }
    if (!accept("FILLER") && atName) {
      entry.name = take().text;
    } else if (peek.kind == TokenKind.word && isReserved(peek.text) && !isClause(peek.text)) {
      throw fail("'" ~ peek.text ~ "' is a reserved word and cannot be used as a name");
    }
    while (peek.kind != TokenKind.period) {
      parseClause(entry);
    }
    take();
    if (entry.level == 88 && (entry.name.length == 0 || entry.values.length == 0)) {
      throw fail(entry.position, "A condition-name needs a name and a VALUE");
    }
    return entry;
  }

  private static bool isClause(string word) pure nothrow @nogc {
    switch (word) {
      case "PIC", "PICTURE", "USAGE", "COMP", "COMP-1", "COMP-2", "COMP-3", "COMP-4", "COMP-5", "COMPUTATIONAL",
        "COMPUTATIONAL-3", "BINARY", "PACKED-DECIMAL", "DISPLAY", "VALUE", "VALUES", "OCCURS", "REDEFINES", "SIGN",
        "JUST", "JUSTIFIED", "BLANK", "SYNC", "SYNCHRONIZED", "LEADING", "TRAILING", "GLOBAL":
        return true;
      default:
        return false;
    }
  }

  private void parseClause(ref DataEntry entry) {
    const clause = take();
    switch (clause.kind == TokenKind.word ? clause.text : "") {
      case "PIC", "PICTURE":
        if (peek.kind != TokenKind.picture || peek.text.length == 0) {
          throw unexpected("a picture");
        }
        entry.picture = take().text;
        break;
      case "USAGE":
        accept("IS");
        break;
      case "DISPLAY":
        entry.usage = Usage.display;
        break;
      case "COMP", "COMP-4", "COMP-5", "COMPUTATIONAL", "BINARY":
        entry.usage = Usage.binary;
        break;
      case "COMP-3", "COMPUTATIONAL-3", "PACKED-DECIMAL":
        entry.usage = Usage.packed;
        break;
      case "INDEX":
        entry.usage = Usage.index;
        break;
      case "COMP-1", "COMP-2":
        throw fail(clause.position, "Floating-point items are not supported. Use a decimal picture");
      case "VALUE", "VALUES":
        parseValues(entry);
        break;
      case "OCCURS":
        parseOccurs(entry);
        break;
      case "REDEFINES":
        entry.redefines = expectName("the name of a data item");
        break;
      case "SIGN":
        accept("IS");
        break;
      case "LEADING", "TRAILING":
        const isLeading = clause.text == "LEADING";
        entry.sign = isLeading ? SignKind.leading : SignKind.trailing;
        if (accept("SEPARATE")) {
          accept("CHARACTER");
          entry.sign = isLeading ? SignKind.leadingSeparate : SignKind.trailingSeparate;
        }
        break;
      case "JUST", "JUSTIFIED":
        accept("RIGHT");
        entry.isJustified = true;
        break;
      case "BLANK":
        accept("WHEN");
        if (!accept("ZERO") && !accept("ZEROS") && !accept("ZEROES")) {
          throw unexpected("ZERO");
        }
        entry.isBlankWhenZero = true;
        break;
      case "SYNC", "SYNCHRONIZED":
        if (!accept("LEFT")) {
          accept("RIGHT");
        }
        break;
      default:
        if (clause.kind == TokenKind.eof || clause.kind == TokenKind.number) {
          throw fail(clause.position, "Expected '.' instead of " ~ clause.toString);
        }
        throw fail(clause.position, "The clause " ~ clause.toString ~ " is not supported");
    }
  }

  private void parseValues(ref DataEntry entry) {
    if (!accept("IS")) {
      accept("ARE");
    }
    do {
      ValueRange range;
      range.first = parseLiteral();
      if (accept("THRU") || accept("THROUGH")) {
        range.last = parseLiteral();
      }
      entry.values ~= range;
    } while (entry.level == 88 && peek.kind != TokenKind.period && !at("WHEN") && !at("FALSE"));
    if (entry.level == 88 && peek.kind != TokenKind.period) {
      accept("WHEN");
      accept("SET");
      accept("TO");
      expect("FALSE");
      accept("IS");
      entry.falseValue = parseLiteral();
    }
  }

  private void parseOccurs(ref DataEntry entry) {
    entry.occurs = expectInteger("the number of elements");
    entry.minimum = entry.occurs;
    if (accept("TO")) {
      entry.occurs = expectInteger("the number of elements");
    }
    accept("TIMES");
    if (accept("DEPENDING")) {
      accept("ON");
      entry.size = parseReference();
    } else if (entry.minimum != entry.occurs) {
      throw unexpected("DEPENDING ON");
    }
    if (entry.occurs < 1 || entry.minimum > entry.occurs) {
      throw fail(entry.position, "A table needs at least one element");
    }
    while (true) {
      if (at("ASCENDING") || at("DESCENDING")) {
        entry.keys ~= parseKeys();
      } else if (accept("INDEXED")) {
        accept("BY");
        do {
          entry.indexes ~= expectName("the name of an index");
        } while (atName);
      } else {
        return;
      }
    }
  }

  private KeyName[] parseKeys() {
    const isDescending = take().text == "DESCENDING";
    accept("KEY");
    accept("IS");
    KeyName[] keys;
    while (atName) {
      keys ~= KeyName(parseReference(), isDescending);
    }
    if (keys.length == 0) {
      throw unexpected("the name of a key");
    }
    return keys;
  }

  private int expectInteger(string description) {
    long value;
    if (peek.kind != TokenKind.number || peek.number.scale || !peek.number.toLong(value) || value > 100_000_000) {
      throw unexpected(description);
    }
    take();
    return cast(int) value;
  }

  // Procedures

  private void parseProcedureDivision(ProgramUnit unit) {
    take();
    expect("DIVISION");
    if (accept("USING")) {
      while (peek.kind != TokenKind.period) {
        if (accept("BY")) {
          expect("REFERENCE");
        }
        unit.parameters ~= parseReference();
      }
    }
    expectPeriod();

    string section;
    unit.procedures = [Procedure.init];
    while (peek.kind != TokenKind.eof && !_diagnostics.isFull) {
      if (atProgramStart || (at("END") && peek(1).isWord("PROGRAM"))) {
        return;
      }
      if (at("DECLARATIVES")) {
        throw fail("DECLARATIVES are not supported");
      }
      const isName = atName || peek.kind == TokenKind.number;
      if (isName && peek(1).kind == TokenKind.period) {
        unit.procedures ~= Procedure(peek.text, section, false, peek.position);
        take();
        take();
        continue;
      }
      if (isName && peek(1).isWord("SECTION")) {
        section = peek.text;
        unit.procedures ~= Procedure(section, section, true, peek.position);
        take();
        take();
        expectPeriod();
        continue;
      }
      try {
        unit.procedures[$ - 1].sentences ~= parseSentence();
      } catch (SyntaxError) {
        _depth = 0;
        skipPast(TokenKind.period);
      }
    }
  }

  private Sentence parseSentence() {
    Sentence sentence;
    if (peek.kind == TokenKind.period) {
      take();
      return sentence;
    }
    sentence.statements = parseStatements();
    if (peek.kind != TokenKind.period) {
      if (peek.kind == TokenKind.word && peek.text.length > 4 && peek.text[0 .. 4] == "END-") {
        throw fail("There is no open statement for " ~ peek.text);
      }
      throw unexpected("a statement or '.'");
    }
    take();
    return sentence;
  }

  /// Statements up to a word that is not a verb.
  private Statement[] parseStatements() {
    Statement[] statements;
    enter();
    while (peek.kind == TokenKind.word && isVerb(peek.text)) {
      const position = peek.position;
      auto statement = parseStatement();
      statement.position = position;
      statements ~= statement;
    }
    leave();
    return statements;
  }

  private Statement[] parseBody(string owner) {
    auto statements = parseStatements();
    if (statements.length == 0) {
      throw fail(owner ~ " needs a statement instead of " ~ peek.toString);
    }
    return statements;
  }

  private Statement parseStatement() {
    const verb = take();
    switch (verb.text) {
      case "ACCEPT": return parseAccept();
      case "ADD": return parseAdd();
      case "CALL": return parseCall();
      case "COMPUTE": return parseCompute();
      case "CONTINUE": return new ContinueStatement;
      case "DISPLAY": return parseDisplay();
      case "DIVIDE": return parseDivide();
      case "EVALUATE": return parseEvaluate();
      case "EXIT": return parseExit();
      case "GO": return parseGoTo();
      case "GOBACK":
        auto statement = new ExitStatement;
        statement.kind = ExitKind.goback;
        return statement;
      case "IF": return parseIf();
      case "INITIALIZE":
        auto statement = new InitializeStatement;
        statement.targets = parseReferences();
        return statement;
      case "INSPECT": return parseInspect();
      case "MOVE": return parseMove();
      case "MULTIPLY": return parseMultiply();
      case "NEXT":
        expect("SENTENCE");
        return new NextSentenceStatement;
      case "PERFORM": return parsePerform();
      case "SEARCH": return parseSearch();
      case "SET": return parseSet();
      case "SORT": return parseSort();
      case "STOP":
        expect("RUN");
        return new StopStatement;
      case "STRING": return parseString();
      case "SUBTRACT": return parseSubtract();
      case "UNSTRING": return parseUnstring();
      case "OPEN", "CLOSE", "READ", "WRITE", "REWRITE", "DELETE", "START":
        throw fail(verb.position, "Files are not supported");
      default:
        throw fail(verb.position, "The statement " ~ verb.text ~ " is not supported");
    }
  }

  /// Parse phrases such as `ON SIZE ERROR ... NOT ON SIZE ERROR ... END-ADD`.
  private Handlers parseHandlers(string[] condition, string end) {
    Handlers handlers;
    bool acceptPhrase(bool isNegated) {
      size_t distance;
      if (isNegated) {
        if (!at("NOT")) {
          return false;
        }
        distance++;
      }
      if (peek(distance).isWord("ON")) {
        distance++;
      }
      foreach (word; condition) {
        if (!peek(distance++).isWord(word)) {
          return false;
        }
      }
      foreach (i; 0 .. distance) {
        take();
      }
      return true;
    }

    if (acceptPhrase(false)) {
      handlers.hasFailure = true;
      handlers.failure = parseBody("The phrase");
    }
    if (acceptPhrase(true)) {
      handlers.success = parseBody("The phrase");
    }
    accept(end);
    return handlers;
  }

  private AcceptStatement parseAccept() {
    auto statement = new AcceptStatement;
    statement.target = parseReference();
    if (accept("FROM")) {
      const source = take();
      switch (source.text) {
        case "DATE":
          statement.source = accept("YYYYMMDD") ? SystemValue.longDate : SystemValue.date;
          break;
        case "DAY":
          statement.source = accept("YYYYDDD") ? SystemValue.longDay : SystemValue.day;
          break;
        case "DAY-OF-WEEK": statement.source = SystemValue.dayOfWeek; break;
        case "TIME": statement.source = SystemValue.time; break;
        case "CONSOLE", "SYSIN": break;
        default: throw fail(source.position, "ACCEPT cannot read from " ~ source.toString);
      }
    }
    statement.handlers = parseHandlers(["EXCEPTION"], "END-ACCEPT");
    return statement;
  }

  private Receiver[] parseReceivers() {
    Receiver[] receivers;
    do {
      auto receiver = Receiver(parseReference());
      receiver.isRounded = accept("ROUNDED");
      receivers ~= receiver;
    } while (atName);
    return receivers;
  }

  private Expression parseSum(string end) {
    auto sum = parseOperand();
    while (atOperand) {
      const position = peek.position;
      sum = new BinaryExpression('+', sum, parseOperand(), position);
    }
    if (end.length) {
      expect(end);
    }
    return sum;
  }

  private void finishArithmetic(ArithmeticStatement statement, string end) {
    if (accept("GIVING")) {
      statement.operator = '=';
      statement.receivers = parseReceivers();
    }
    if (accept("REMAINDER")) {
      statement.remainder = parseReference();
    }
    statement.handlers = parseHandlers(["SIZE", "ERROR"], end);
  }

  /// The receivers of the short form, which are operands if GIVING follows.
  private Receiver toReceiver(Expression operand, bool isRounded) {
    auto target = cast(Reference) operand;
    if (target is null) {
      throw fail(operand.position, "The result needs a data item");
    }
    return Receiver(target, isRounded);
  }

  private ArithmeticStatement parseAdd() {
    auto statement = new ArithmeticStatement;
    if (at("CORRESPONDING") || at("CORR")) {
      throw fail("Only MOVE supports CORRESPONDING");
    }
    statement.value = parseSum(null);
    if (accept("TO")) {
      Receiver[] receivers;
      Expression[] operands;
      do {
        operands ~= parseOperand();
        if (!at("GIVING")) {
          receivers ~= toReceiver(operands[$ - 1], accept("ROUNDED"));
        }
      } while (atOperand);
      if (at("GIVING")) {
        foreach (operand; operands) {
          statement.value = new BinaryExpression('+', statement.value, operand, operand.position);
        }
      } else {
        statement.operator = '+';
        statement.receivers = receivers;
      }
    } else if (!at("GIVING")) {
      throw unexpected("TO or GIVING");
    }
    finishArithmetic(statement, "END-ADD");
    return statement;
  }

  private ArithmeticStatement parseSubtract() {
    auto statement = new ArithmeticStatement;
    statement.value = parseSum("FROM");
    finishBinary(statement, '-', "END-SUBTRACT");
    return statement;
  }

  private ArithmeticStatement parseMultiply() {
    auto statement = new ArithmeticStatement;
    statement.value = parseOperand();
    expect("BY");
    finishBinary(statement, '*', "END-MULTIPLY");
    return statement;
  }

  private ArithmeticStatement parseDivide() {
    auto statement = new ArithmeticStatement;
    statement.value = parseOperand();
    if (accept("BY")) {
      const position = peek.position;
      statement.value = new BinaryExpression('/', statement.value, parseOperand(), position);
      if (!at("GIVING")) {
        throw unexpected("GIVING");
      }
      finishArithmetic(statement, "END-DIVIDE");
    } else {
      expect("INTO");
      finishBinary(statement, '/', "END-DIVIDE");
    }
    if (statement.remainder !is null && (statement.operator != '=' || statement.receivers.length != 1)) {
      throw fail("REMAINDER needs GIVING with a single item");
    }
    return statement;
  }

  /// `value` is the right operand of the calculation, the receivers or the next operand are the left one.
  private void finishBinary(ArithmeticStatement statement, char operator, string end) {
    auto operand = parseOperand();
    if (at("GIVING")) {
      statement.value = new BinaryExpression(operator, operand, statement.value, operand.position);
    } else {
      statement.operator = operator;
      statement.receivers = [toReceiver(operand, accept("ROUNDED"))];
      if (atName) {
        statement.receivers ~= parseReceivers();
      }
    }
    finishArithmetic(statement, end);
  }

  private ArithmeticStatement parseCompute() {
    auto statement = new ArithmeticStatement;
    statement.receivers = parseReceivers();
    if (!accept("EQUAL")) {
      expectSymbol("=");
    }
    statement.value = parseExpression();
    statement.handlers = parseHandlers(["SIZE", "ERROR"], "END-COMPUTE");
    return statement;
  }

  private CallStatement parseCall() {
    auto statement = new CallStatement;
    if (peek.kind != TokenKind.text) {
      throw unexpected("the name of the program in quotes");
    }
    statement.name = take().text.toUpper;
    if (accept("USING")) {
      bool isCopied;
      while (true) {
        if (accept("BY")) {
          if (!at("CONTENT") && !at("REFERENCE")) {
            throw unexpected("REFERENCE or CONTENT");
          }
        }
        if (accept("CONTENT")) {
          isCopied = true;
        } else if (accept("REFERENCE")) {
          isCopied = false;
        }
        if (!atOperand) {
          break;
        }
        statement.arguments ~= CallArgument(parseOperand(), isCopied);
      }
      if (statement.arguments.length == 0) {
        throw unexpected("an argument");
      }
    }
    if (accept("RETURNING") || accept("GIVING")) {
      statement.returning = parseReference();
    }
    statement.handlers = parseHandlers(["EXCEPTION"], "END-CALL");
    return statement;
  }

  private DisplayStatement parseDisplay() {
    auto statement = new DisplayStatement;
    do {
      statement.operands ~= parseOperand();
    } while (atOperand);
    if (accept("UPON")) {
      take();
    }
    if (at("WITH") || at("NO")) {
      accept("WITH");
      expect("NO");
      accept("ADVANCING");
      statement.hasLineEnding = false;
    }
    accept("END-DISPLAY");
    return statement;
  }

  private EvaluateStatement parseEvaluate() {
    auto statement = new EvaluateStatement;
    do {
      statement.subjects ~= parseEvaluateItem(true, false);
    } while (accept("ALSO"));

    while (at("WHEN")) {
      EvaluateBranch branch;
      bool isOther;
      while (accept("WHEN")) {
        if (accept("OTHER")) {
          isOther = true;
          break;
        }
        EvaluateItem[] items;
        do {
          if (items.length == statement.subjects.length) {
            throw fail("WHEN has more values than EVALUATE has subjects");
          }
          const subject = statement.subjects[items.length];
          items ~= parseEvaluateItem(false, cast(const ConstantCondition) subject.condition !is null);
        } while (accept("ALSO"));
        if (items.length < statement.subjects.length) {
          throw fail("WHEN has fewer values than EVALUATE has subjects");
        }
        branch.alternatives ~= items;
      }
      branch.statements = parseBody("WHEN");
      if (isOther) {
        statement.otherwise = branch.statements;
        break;
      }
      statement.branches ~= branch;
    }
    if (statement.branches.length == 0 && statement.otherwise.length == 0) {
      throw unexpected("WHEN");
    }
    accept("END-EVALUATE");
    return statement;
  }

  private EvaluateItem parseEvaluateItem(bool isSubject, bool wantsCondition) {
    EvaluateItem item;
    if (at("TRUE") || at("FALSE")) {
      auto constant = new ConstantCondition;
      constant.position = peek.position;
      constant.value = take().text == "TRUE";
      item.condition = constant;
      return item;
    }
    if (!isSubject && accept("ANY")) {
      return item;
    }
    if (wantsCondition || (isSubject && isConditionAhead)) {
      item.condition = parseCondition();
      return item;
    }
    item.isNegated = !isSubject && accept("NOT");
    item.value = parseExpression();
    if (!isSubject && (accept("THRU") || accept("THROUGH"))) {
      item.last = parseExpression();
    }
    return item;
  }

  /// Is there a relational operator before the next WHEN or ALSO?
  private bool isConditionAhead() const {
    for (size_t i = 0; ; i++) {
      const token = peek(i);
      if (token.kind == TokenKind.eof || token.kind == TokenKind.period || token.isWord("WHEN")
          || token.isWord("ALSO")) {
        return false;
      }
      if (isRelational(token)) {
        return true;
      }
    }
  }

  private Statement parseExit() {
    auto statement = new ExitStatement;
    if (accept("PARAGRAPH")) {
      statement.kind = ExitKind.paragraph;
    } else if (accept("SECTION")) {
      statement.kind = ExitKind.section;
    } else if (accept("PROGRAM")) {
      statement.kind = ExitKind.program;
    } else if (accept("PERFORM")) {
      statement.kind = accept("CYCLE") ? ExitKind.performCycle : ExitKind.perform;
    } else {
      return new ContinueStatement;
    }
    return statement;
  }

  private ProcedureName parseProcedureName() {
    ProcedureName result;
    result.position = peek.position;
    result.name = peek.kind == TokenKind.number ? take().text : expectName("the name of a paragraph");
    if (accept("OF") || accept("IN")) {
      result.section = expectName("the name of a section");
    }
    return result;
  }

  private GoToStatement parseGoTo() {
    auto statement = new GoToStatement;
    accept("TO");
    do {
      statement.targets ~= parseProcedureName();
    } while (atName || peek.kind == TokenKind.number);
    if (accept("DEPENDING")) {
      accept("ON");
      statement.selector = parseReference();
    } else if (statement.targets.length > 1) {
      throw unexpected("DEPENDING ON");
    }
    return statement;
  }

  private IfStatement parseIf() {
    auto statement = new IfStatement;
    statement.condition = parseCondition();
    accept("THEN");
    statement.consequent = parseBody("IF");
    if (accept("ELSE")) {
      statement.alternative = parseBody("ELSE");
    }
    accept("END-IF");
    return statement;
  }

  private InspectLimit parseInspectLimit() {
    InspectLimit limit;
    if (at("BEFORE") || at("AFTER")) {
      limit.isAfter = take().text == "AFTER";
      accept("INITIAL");
      limit.mark = parseOperand();
      if (at("BEFORE") || at("AFTER")) {
        throw fail("BEFORE and AFTER cannot be combined");
      }
    }
    return limit;
  }

  private InspectStatement parseInspect() {
    auto statement = new InspectStatement;
    statement.target = parseReference();
    if (accept("CONVERTING")) {
      statement.from = parseOperand();
      expect("TO");
      statement.to = parseOperand();
      statement.limit = parseInspectLimit();
      return statement;
    }

    bool isKind() {
      return at("CHARACTERS") || at("ALL") || at("LEADING") || at("FIRST");
    }

    InspectPhrase[] parsePhrases(Reference counter, bool isReplacing) {
      InspectPhrase[] phrases;
      while (isKind) {
        if (at("FIRST") && !isReplacing) {
          throw unexpected("ALL, LEADING or CHARACTERS");
        }
        InspectPhrase phrase;
        phrase.counter = counter;
        const word = take().text;
        if (word == "CHARACTERS") {
          phrase.kind = InspectKind.characters;
          if (isReplacing) {
            expect("BY");
            phrase.replacement = parseOperand();
          }
          phrase.limit = parseInspectLimit();
          phrases ~= phrase;
          continue;
        }
        phrase.kind = word == "ALL" ? InspectKind.all : word == "LEADING" ? InspectKind.leading : InspectKind.first;
        // One word can introduce several patterns
        do {
          phrase.pattern = parseOperand();
          if (isReplacing) {
            expect("BY");
            phrase.replacement = parseOperand();
          }
          phrase.limit = parseInspectLimit();
          phrases ~= phrase;
        } while (atOperand && !isKind && !(atName && peek(1).isWord("FOR")));
      }
      if (phrases.length == 0) {
        throw unexpected(isReplacing ? "CHARACTERS, ALL, LEADING or FIRST" : "CHARACTERS, ALL or LEADING");
      }
      return phrases;
    }

    if (accept("TALLYING")) {
      do {
        auto counter = parseReference();
        expect("FOR");
        statement.tallying ~= parsePhrases(counter, false);
      } while (atName);
    }
    if (accept("REPLACING")) {
      statement.replacing = parsePhrases(null, true);
    }
    if (statement.tallying.length == 0 && statement.replacing.length == 0) {
      throw unexpected("TALLYING, REPLACING or CONVERTING");
    }
    return statement;
  }

  private MoveStatement parseMove() {
    auto statement = new MoveStatement;
    statement.isCorresponding = accept("CORRESPONDING") || accept("CORR");
    statement.source = parseOperand();
    expect("TO");
    statement.targets = parseReferences();
    return statement;
  }

  private PerformStatement parsePerform() {
    auto statement = new PerformStatement;
    // `PERFORM 5 TIMES` and `PERFORM N TIMES` are inline
    if ((atName && !atCount) || (peek.kind == TokenKind.number && !peek(1).isWord("TIMES"))) {
      statement.first = parseProcedureName();
      statement.last = statement.first;
      if (accept("THRU") || accept("THROUGH")) {
        statement.last = parseProcedureName();
      }
    }

    if (at("WITH") || at("TEST")) {
      accept("WITH");
      expect("TEST");
      if (!at("BEFORE") && !at("AFTER")) {
        throw unexpected("BEFORE or AFTER");
      }
      statement.testsAfter = take().text == "AFTER";
    }
    if (accept("VARYING")) {
      do {
        Varying loop;
        loop.variable = parseReference();
        expect("FROM");
        loop.from = parseOperand();
        if (accept("BY")) {
          loop.by = parseOperand();
        } else {
          auto one = new NumberLiteral;
          one.position = peek.position;
          one.value = Decimal(1);
          one.text = "1";
          loop.by = one;
        }
        expect("UNTIL");
        loop.until = parseCondition();
        statement.varying ~= loop;
      } while (accept("AFTER"));
    } else if (accept("UNTIL")) {
      statement.until = parseCondition();
    } else if (atOperand && !isVerb(peek.text)) {
      statement.times = parseOperand();
      expect("TIMES");
    }

    if (statement.first.name.length == 0) {
      statement.statements = parseStatements();
      if (!at("END-PERFORM")) {
        throw unexpected("END-PERFORM");
      }
      take();
    }
    return statement;
  }

  /// Is the next name a repeat count? It may have qualifiers and subscripts.
  private bool atCount() const {
    size_t i = 1;
    while (peek(i).isWord("OF") || peek(i).isWord("IN")) {
      i += 2;
    }
    if (peek(i).isSymbol("(")) {
      i = closingParenthesis(i) + 1;
    }
    return peek(i).isWord("TIMES");
  }

  /// Distance of the matching parenthesis.
  private size_t closingParenthesis(size_t distance) const {
    int open;
    while (true) {
      const token = peek(distance);
      if (token.isSymbol("(")) {
        open++;
      } else if (token.isSymbol(")") && --open == 0) {
        return distance;
      } else if (token.kind == TokenKind.eof || token.kind == TokenKind.period) {
        return distance;
      }
      distance++;
    }
  }

  private SearchStatement parseSearch() {
    auto statement = new SearchStatement;
    statement.isBinary = accept("ALL");
    statement.table = parseReference();
    if (accept("VARYING")) {
      statement.varying = parseReference();
    }
    if (at("AT") || at("END")) {
      accept("AT");
      expect("END");
      statement.atEnd = parseBody("AT END");
    }
    while (accept("WHEN")) {
      SearchBranch branch;
      branch.condition = parseCondition();
      branch.statements = parseBody("WHEN");
      statement.branches ~= branch;
    }
    if (statement.branches.length == 0 || (statement.isBinary && statement.branches.length > 1)) {
      throw fail(statement.isBinary ? "SEARCH ALL needs exactly one WHEN" : "SEARCH needs a WHEN");
    }
    accept("END-SEARCH");
    return statement;
  }

  private Statement parseSet() {
    auto targets = parseReferences();
    if (accept("TO")) {
      if (at("TRUE") || at("FALSE")) {
        auto statement = new SetConditionStatement;
        statement.targets = targets;
        statement.value = take().text == "TRUE";
        return statement;
      }
      return setNumber(targets, '=');
    }
    const word = peek.text;
    if (!accept("UP") && !accept("DOWN")) {
      throw unexpected("TO, UP BY or DOWN BY");
    }
    expect("BY");
    return setNumber(targets, word == "UP" ? '+' : '-');
  }

  private Statement setNumber(Reference[] targets, char operator) {
    auto statement = new ArithmeticStatement;
    statement.operator = operator;
    statement.value = parseExpression();
    foreach (target; targets) {
      statement.receivers ~= Receiver(target);
    }
    return statement;
  }

  private SortStatement parseSort() {
    auto statement = new SortStatement;
    statement.table = parseReference();
    while (at("ON") || at("ASCENDING") || at("DESCENDING")) {
      accept("ON");
      if (!at("ASCENDING") && !at("DESCENDING")) {
        throw unexpected("ASCENDING or DESCENDING");
      }
      statement.keys ~= parseKeys();
    }
    if (at("USING") || at("INPUT") || at("GIVING") || at("OUTPUT")) {
      throw fail("SORT only supports tables");
    }
    return statement;
  }

  private StringStatement parseString() {
    auto statement = new StringStatement;
    size_t first;
    while (atOperand) {
      statement.parts ~= StringPart(parseOperand());
      if (accept("DELIMITED")) {
        accept("BY");
        auto delimiter = accept("SIZE") ? null : parseOperand();
        foreach (ref part; statement.parts[first .. $]) {
          part.delimiter = delimiter;
        }
        first = statement.parts.length;
      }
    }
    if (statement.parts.length == 0) {
      throw unexpected("a text");
    }
    expect("INTO");
    statement.target = parseReference();
    statement.pointer = parsePointer();
    statement.handlers = parseHandlers(["OVERFLOW"], "END-STRING");
    return statement;
  }

  private Reference parsePointer() {
    if (at("WITH") || at("POINTER")) {
      accept("WITH");
      expect("POINTER");
      return parseReference();
    }
    return null;
  }

  private UnstringStatement parseUnstring() {
    auto statement = new UnstringStatement;
    statement.source = parseOperand();
    if (accept("DELIMITED")) {
      accept("BY");
      do {
        UnstringDelimiter delimiter;
        // ALL is a phrase here and not part of a figurative constant
        delimiter.isAll = accept("ALL");
        delimiter.text = parseOperand();
        statement.delimiters ~= delimiter;
      } while (accept("OR"));
    }
    expect("INTO");
    do {
      UnstringTarget target;
      target.target = parseReference();
      if (accept("DELIMITER")) {
        accept("IN");
        target.delimiter = parseReference();
      }
      if (accept("COUNT")) {
        accept("IN");
        target.count = parseReference();
      }
      statement.targets ~= target;
    } while (atName);
    statement.pointer = parsePointer();
    if (accept("TALLYING")) {
      accept("IN");
      statement.tally = parseReference();
    }
    statement.handlers = parseHandlers(["OVERFLOW"], "END-UNSTRING");
    return statement;
  }

  // Conditions

  private Condition parseCondition() {
    Relation previous;
    return parseDisjunction(previous);
  }

  private Condition parseDisjunction(ref Relation previous) {
    enter();
    auto left = parseConjunction(previous);
    while (at("OR")) {
      left = join(left, false, () => parseConjunction(previous));
    }
    leave();
    return left;
  }

  private Condition parseConjunction(ref Relation previous) {
    auto left = parseInversion(previous);
    while (at("AND")) {
      left = join(left, true, () => parseInversion(previous));
    }
    return left;
  }

  private Condition join(Condition left, bool isAnd, scope Condition delegate() @safe parseRight) {
    auto junction = new Junction;
    junction.position = take().position;
    junction.isAnd = isAnd;
    junction.left = left;
    junction.right = parseRight();
    return junction;
  }

  private Condition parseInversion(ref Relation previous) {
    // In `A > 1 AND NOT < 5`, NOT belongs to the operator
    if (at("NOT") && !(previous !is null && isRelational(peek(1)))) {
      auto inversion = new Inversion;
      inversion.position = take().position;
      inversion.operand = parseSimpleCondition(previous);
      return inversion;
    }
    return parseSimpleCondition(previous);
  }

  private Condition parseSimpleCondition(ref Relation previous) {
    const position = peek.position;
    if (peek.isSymbol("(") && isConditionGroup) {
      take();
      auto condition = parseDisjunction(previous);
      expectSymbol(")");
      return condition;
    }
    if (previous !is null && (isRelational(peek) || (at("NOT") && isRelational(peek(1))))) {
      const comparison = parseComparison();
      previous = new Relation(comparison, previous.left, parseExpression(), position);
      return previous;
    }

    auto left = parseExpression();
    accept("IS");
    const isNegated = at("NOT") && (isRelational(peek(1)) || isClassWord(peek(1).text));
    const word = peek(isNegated ? 1 : 0);
    if (word.kind == TokenKind.word && isClassWord(word.text)) {
      if (isNegated) {
        take();
      }
      take();
      return classCondition(word.text, left, isNegated, position);
    }
    if (isNegated || isRelational(peek)) {
      const comparison = parseComparison();
      previous = new Relation(comparison, left, parseExpression(), position);
      return previous;
    }
    if (cast(Reference) left is null && previous is null) {
      throw unexpected("a relational operator");
    }
    auto named = new NamedCondition;
    named.position = position;
    named.operand = left;
    named.previous = previous;
    return named;
  }

  private static bool isClassWord(string word) pure nothrow @nogc {
    switch (word) {
      case "NUMERIC", "ALPHABETIC", "ALPHABETIC-LOWER", "ALPHABETIC-UPPER", "POSITIVE", "NEGATIVE", "ZERO":
        return true;
      default:
        return false;
    }
  }

  private Condition classCondition(string word, Expression operand, bool isNegated, Position position) {
    Condition condition;
    if (word == "POSITIVE" || word == "NEGATIVE" || word == "ZERO") {
      auto zero = new NumberLiteral;
      zero.position = position;
      zero.text = "0";
      condition = new Relation(word == "POSITIVE" ? Comparison.greater : word == "NEGATIVE" ? Comparison.less
        : Comparison.equal, operand, zero, position);
    } else {
      auto test = new ClassTest;
      test.operand = operand;
      test.kind = word == "NUMERIC" ? ClassKind.numeric : word == "ALPHABETIC" ? ClassKind.alphabetic
        : word == "ALPHABETIC-LOWER" ? ClassKind.alphabeticLower : ClassKind.alphabeticUpper;
      test.position = position;
      condition = test;
    }
    if (isNegated) {
      auto inversion = new Inversion;
      inversion.position = position;
      inversion.operand = condition;
      return inversion;
    }
    return condition;
  }

  private static bool isRelational(Token token) pure nothrow @nogc {
    if (token.kind == TokenKind.symbol) {
      switch (token.text) {
        case "=", "<", ">", "<=", ">=", "<>": return true;
        default: return false;
      }
    }
    return token.isWord("EQUAL") || token.isWord("EQUALS") || token.isWord("GREATER") || token.isWord("LESS");
  }

  /// Does the parenthesis enclose a condition? Otherwise, it belongs to an expression.
  private bool isConditionGroup() const {
    const end = closingParenthesis(0);
    foreach (i; 1 .. end) {
      const token = peek(i);
      if (isRelational(token) || (token.kind == TokenKind.word
          && (token.text.among("AND", "OR", "NOT", "IS") || isClassWord(token.text)))) {
        return true;
      }
    }
    // A condition-name in parentheses is followed by the end of the condition
    const next = peek(end + 1);
    return !(isRelational(next) || (next.kind == TokenKind.symbol && !next.isSymbol(")"))
      || next.isWord("IS") || next.isWord("NOT") || (next.kind == TokenKind.word && isClassWord(next.text)));
  }

  private Comparison parseComparison() {
    const isNegated = accept("NOT");
    Comparison comparison;
    const operator = take();
    switch (operator.text) {
      case "=": comparison = Comparison.equal; break;
      case "<>": comparison = Comparison.notEqual; break;
      case "<": comparison = Comparison.less; break;
      case ">": comparison = Comparison.greater; break;
      case "<=": comparison = Comparison.lessEqual; break;
      case ">=": comparison = Comparison.greaterEqual; break;
      case "EQUAL", "EQUALS":
        accept("TO");
        comparison = Comparison.equal;
        break;
      case "GREATER", "LESS":
        accept("THAN");
        const isGreater = operator.text == "GREATER";
        comparison = isGreater ? Comparison.greater : Comparison.less;
        if (at("OR") && peek(1).isWord("EQUAL")) {
          take();
          take();
          accept("TO");
          comparison = isGreater ? Comparison.greaterEqual : Comparison.lessEqual;
        }
        break;
      default:
        throw fail(operator.position, "Expected a relational operator instead of " ~ operator.toString);
    }
    return isNegated ? comparison.negated : comparison;
  }

  // Expressions

  /// Binary operators end at a comma, so that `MAX(A, -1)` has two arguments.
  private bool atOperator(string first, string second) const {
    return !peek.afterSeparator && (peek.isSymbol(first) || peek.isSymbol(second));
  }

  private Expression parseExpression() {
    enter();
    auto left = parseTerm();
    while (atOperator("+", "-")) {
      const operator = take();
      left = new BinaryExpression(operator.text[0], left, parseTerm(), operator.position);
    }
    leave();
    return left;
  }

  private Expression parseTerm() {
    auto left = parsePower();
    while (atOperator("*", "/")) {
      const operator = take();
      left = new BinaryExpression(operator.text[0], left, parsePower(), operator.position);
    }
    return left;
  }

  private Expression parsePower() {
    auto left = parseSign();
    while (atOperator("**", "**")) {
      const operator = take();
      left = new BinaryExpression('^', left, parseSign(), operator.position);
    }
    return left;
  }

  private Expression parseSign() {
    if (peek.isSymbol("(")) {
      take();
      auto expression = parseExpression();
      expectSymbol(")");
      return expression;
    }
    if ((peek.isSymbol("-") || peek.isSymbol("+")) && peek(1).kind != TokenKind.number) {
      const sign = take();
      enter();
      auto operand = parseSign();
      leave();
      if (sign.text == "+") {
        return operand;
      }
      auto negation = new Negation;
      negation.position = sign.position;
      negation.operand = operand;
      return negation;
    }
    return parseOperand();
  }

  private bool atOperand() const {
    const token = peek;
    final switch (token.kind) {
      case TokenKind.number, TokenKind.text:
        return true;
      case TokenKind.symbol:
        return (token.text == "-" || token.text == "+") && peek(1).kind == TokenKind.number;
      case TokenKind.word:
        return !isReserved(token.text) || isFigurative(token.text) || token.text.among("ALL", "FUNCTION", "LENGTH");
      case TokenKind.eof, TokenKind.period, TokenKind.picture:
        return false;
    }
  }

  private static bool isFigurative(string word) pure nothrow @nogc {
    switch (word) {
      case "SPACE", "SPACES", "ZERO", "ZEROS", "ZEROES", "HIGH-VALUE", "HIGH-VALUES", "LOW-VALUE", "LOW-VALUES",
        "QUOTE", "QUOTES":
        return true;
      default:
        return false;
    }
  }

  private Expression parseLiteral() {
    const token = peek;
    if (token.kind == TokenKind.word && !isFigurative(token.text) && token.text != "ALL") {
      throw unexpected("a literal");
    }
    return parseOperand();
  }

  /// Literal, data item or function.
  private Expression parseOperand() {
    const token = peek;
    if (!atOperand) {
      throw unexpected("a value");
    }
    final switch (token.kind) {
      case TokenKind.symbol, TokenKind.number:
        auto literal = new NumberLiteral;
        literal.position = token.position;
        const isNegative = token.isSymbol("-");
        if (token.kind == TokenKind.symbol) {
          take();
        }
        const number = take();
        literal.value = isNegative ? number.number.negated : number.number;
        literal.text = number.text;
        return literal;
      case TokenKind.text:
        take();
        auto literal = new TextLiteral;
        literal.position = token.position;
        literal.text = token.text;
        return literal;
      case TokenKind.word:
        if (isFigurative(token.text) || token.text == "ALL") {
          return parseFigurative();
        }
        if (token.text == "LENGTH") {
          return parseLength();
        }
        if (token.text == "FUNCTION") {
          take();
          return parseFunction();
        }
        if (_hasAllFunctions && findFunction(token.text) >= 0
            && (peek(1).isSymbol("(") || findFunctionInfo(token.text).minimum == 0)) {
          return parseFunction();
        }
        return parseReference();
      case TokenKind.eof, TokenKind.period, TokenKind.picture:
        assert(false);
    }
  }

  private Figurative parseFigurative() {
    auto result = new Figurative;
    result.position = peek.position;
    const isRepeated = accept("ALL");
    const token = take();
    if (isRepeated && token.kind == TokenKind.text) {
      if (token.text.length == 0) {
        throw fail(token.position, "ALL needs a text that is not empty");
      }
      result.text = token.text.toUTF32;
      return result;
    }
    switch (token.text) {
      case "SPACE", "SPACES": result.text = " "d; break;
      case "ZERO", "ZEROS", "ZEROES": result.text = "0"d; result.isZero = true; break;
      case "HIGH-VALUE", "HIGH-VALUES": result.text = [highValue]; break;
      case "LOW-VALUE", "LOW-VALUES": result.text = [lowValue]; break;
      case "QUOTE", "QUOTES": result.text = "\""d; break;
      default: throw fail(token.position, "Expected a text after ALL instead of " ~ token.toString);
    }
    return result;
  }

  private FunctionCall parseLength() {
    auto call = new FunctionCall;
    call.position = take().position;
    call.name = "LENGTH";
    accept("OF");
    call.arguments = [parseOperand()];
    return call;
  }

  private FunctionCall parseFunction() {
    auto call = new FunctionCall;
    call.position = peek.position;
    if (peek.kind != TokenKind.word) {
      throw unexpected("the name of a function");
    }
    call.name = take().text;
    FunctionInfo info;
    if (findFunction(call.name) >= 0) {
      info = findFunctionInfo(call.name);
    } else {
      foreach (i, ref external; _externals) {
        if (external.name == call.name) {
          call.external = cast(int) i;
          info.minimum = info.maximum = cast(int) external.parameters.length;
        }
      }
      if (call.external < 0) {
        throw fail(call.position, "The function " ~ call.name ~ " is not supported");
      }
      if (!_externals[call.external].isExpression) {
        throw fail(call.position, "The function " ~ call.name ~ " has no result or changes its arguments. Use CALL");
      }
    }
    // Without arguments, a parenthesis is a reference modification
    if (info.maximum > 0 && acceptSymbol("(")) {
      while (!peek.isSymbol(")")) {
        if (call.name == "TRIM" && call.arguments.length == 1 && (at("LEADING") || at("TRAILING"))) {
          call.option = take().text == "LEADING" ? 1 : 2;
          break;
        }
        call.arguments ~= isFigurative(peek.text) ? parseOperand() : parseExpression();
      }
      expectSymbol(")");
    }
    if (call.arguments.length < info.minimum || call.arguments.length > info.maximum) {
      throw fail(call.position, "The function " ~ call.name ~ " has the wrong number of arguments");
    }
    if (peek.isSymbol("(")) {
      take();
      parseSlice(call.start, call.length);
    }
    return call;
  }

  /// `start : [length] )`
  private void parseSlice(out Expression start, out Expression length) {
    start = parseExpression();
    expectSymbol(":");
    if (!peek.isSymbol(")")) {
      length = parseExpression();
    }
    expectSymbol(")");
  }

  private Reference[] parseReferences() {
    Reference[] references;
    do {
      references ~= parseReference();
    } while (atName);
    return references;
  }

  private Reference parseReference() {
    auto reference = new Reference;
    reference.position = peek.position;
    reference.name = expectName("a data item");
    while (at("OF") || at("IN")) {
      take();
      reference.qualifiers ~= expectName("a data item");
    }
    if (acceptSymbol("(")) {
      auto first = parseExpression();
      if (acceptSymbol(":")) {
        reference.start = first;
        if (!peek.isSymbol(")")) {
          reference.length = parseExpression();
        }
        expectSymbol(")");
        return reference;
      }
      reference.subscripts = [first];
      while (!acceptSymbol(")")) {
        reference.subscripts ~= parseExpression();
      }
      if (acceptSymbol("(")) {
        parseSlice(reference.start, reference.length);
      }
    }
    return reference;
  }
}
