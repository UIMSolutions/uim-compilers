module uim.compilers.fortran.domain.services.lexer;

import std.algorithm : among, startsWith;
import std.array : appender;
import std.ascii : isAlpha, isAlphaNum, isDigit;
import std.conv : ConvException, to;
import std.string : toLower;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types;

@safe:

/// Splits free-form source text into tokens.
struct Lexer {
  private string _source;
  private DiagnosticBag _diagnostics;
  private Token[] _tokens;
  private size_t _index;
  private uint _line = 1;
  // Columns are counted incrementally, otherwise long lines take quadratic time
  private size_t _columnIndex;
  private uint _column = 1;

  this(string source, DiagnosticBag diagnostics) {
    _source = source.startsWith("\uFEFF") ? source[3 .. $] : source;
    _diagnostics = diagnostics;
  }

  /// All tokens. Statements are separated by one `eol`, the last token is `eof`.
  Token[] tokenize() {
    while (_index < _source.length) {
      const c = _source[_index];
      if (c == '\n') {
        endStatement();
        advanceLine();
      } else if (c == ';') {
        endStatement();
        _index++;
      } else if (c == ' ' || c == '\t' || c == '\r') {
        _index++;
      } else if (c == '!') {
        skipComment();
      } else if (c == '&') {
        continueLine();
      } else if (isDigit(c) || (c == '.' && isDigit(peek(1)))) {
        readNumber();
      } else if (isAlpha(c)) {
        readName();
      } else if (c == '"' || c == '\'') {
        readText(c);
      } else if (c == '.' && isAlpha(peek(1))) {
        readDotOperator();
      } else {
        readSymbol();
      }
    }
    endStatement();
    add(TokenKind.eof, null, _index);
    return _tokens;
  }

  private char peek(size_t offset) const {
    return _index + offset < _source.length ? _source[_index + offset] : '\0';
  }

  private Position positionAt(size_t index) {
    for (; _columnIndex < index; _columnIndex++) {
      _column += (_source[_columnIndex] & 0xC0) != 0x80;
    }
    return Position(_line, _column);
  }

  private ref Token add(TokenKind kind, string text, size_t start) {
    _tokens ~= Token(kind, text, 0, 0, positionAt(start));
    return _tokens[$ - 1];
  }

  private void endStatement() {
    if (_tokens.length && _tokens[$ - 1].kind != TokenKind.eol) {
      add(TokenKind.eol, null, _index);
    }
  }

  private void advanceLine() {
    _index++;
    _line++;
    _columnIndex = _index;
    _column = 1;
  }

  private void skipComment() {
    while (_index < _source.length && _source[_index] != '\n') {
      _index++;
    }
  }

  private void skipBlanks() {
    while (_index < _source.length && _source[_index].among(' ', '\t', '\r')) {
      _index++;
    }
  }

  /// `&` joins the next line that is neither empty nor a comment.
  private void continueLine() {
    const position = positionAt(_index);
    _index++;
    skipBlanks();
    if (peek(0) == '!') {
      skipComment();
    }
    if (_index < _source.length && _source[_index] != '\n') {
      _diagnostics.error(position, "'&' has to be the last character of the line");
      return;
    }
    while (_index < _source.length) {
      advanceLine();
      skipBlanks();
      if (peek(0) == '!') {
        skipComment();
      }
      if (_index < _source.length && _source[_index] != '\n') {
        break;
      }
    }
    if (peek(0) == '&') {
      _index++;
    }
  }

  private void readNumber() {
    const start = _index;
    auto rest = _source[start .. $];
    bool isReal;
    auto length = numberLength(rest, isReal);
    // `1.eq.x` starts with an integer, but `1.e5` is a real number
    size_t digits;
    while (digits < rest.length && isDigit(rest[digits])) {
      digits++;
    }
    if (isReal && digits > 0 && rest[digits] == '.' && startsWithDotOperator(rest[digits .. $])) {
      length = digits;
      isReal = false;
    }
    _index += length;
    const literal = _source[start .. _index];
    if (peek(0) == '_') {
      _index++;
      if (!isAlphaNum(peek(0))) {
        _diagnostics.error(positionAt(start), "Expected a kind after '_'");
      }
      while (isAlphaNum(peek(0)) || peek(0) == '_') {
        _index++;
      }
    } else if (isAlpha(peek(0))) {
      _diagnostics.error(positionAt(start), "Invalid number");
      while (isAlphaNum(peek(0))) {
        _index++;
      }
    }

    if (isReal) {
      double value;
      if (!toReal(literal, value)) {
        _diagnostics.error(positionAt(start), "Number out of range");
      }
      add(TokenKind.real_, literal, start).real_ = value;
    } else {
      long value;
      if (!parseInteger(literal, value)) {
        _diagnostics.error(positionAt(start), "Number out of range");
      }
      add(TokenKind.integer, literal, start).integer = value;
    }
  }

  private static bool startsWithDotOperator(string text) {
    size_t end = 1;
    while (end < text.length && isAlpha(text[end])) {
      end++;
    }
    return end > 1 && end < text.length && text[end] == '.';
  }

  private void readName() {
    const start = _index;
    while (isAlphaNum(peek(0)) || peek(0) == '_') {
      _index++;
    }
    add(TokenKind.name, _source[start .. _index].toLower, start);
  }

  private void readText(char quote) {
    const start = _index;
    auto text = appender!string;
    _index++;
    while (true) {
      const part = _index;
      while (_index < _source.length && _source[_index] != quote && _source[_index] != '\n') {
        _index++;
      }
      text ~= _source[part .. _index];
      if (peek(0) != quote) {
        _diagnostics.error(positionAt(start), "Missing closing quote");
        break;
      }
      _index++;
      if (peek(0) != quote) {
        break;
      }
      text ~= quote;
      _index++;
    }
    add(TokenKind.text, text.data, start);
  }

  private void readDotOperator() {
    const start = _index;
    _index++;
    while (isAlpha(peek(0))) {
      _index++;
    }
    if (peek(0) == '.') {
      _index++;
    }
    const operator = _source[start .. _index].toLower;
    switch (operator) {
      case ".true.", ".false.":
        add(TokenKind.logical, operator, start).integer = operator == ".true.";
        break;
      case ".and.", ".or.", ".not.", ".eqv.", ".neqv.": add(TokenKind.symbol, operator, start); break;
      case ".eq.": add(TokenKind.symbol, "==", start); break;
      case ".ne.": add(TokenKind.symbol, "/=", start); break;
      case ".lt.": add(TokenKind.symbol, "<", start); break;
      case ".le.": add(TokenKind.symbol, "<=", start); break;
      case ".gt.": add(TokenKind.symbol, ">", start); break;
      case ".ge.": add(TokenKind.symbol, ">=", start); break;
      default: _diagnostics.error(positionAt(start), "Unknown operator " ~ operator);
    }
  }

  private void readSymbol() {
    static immutable symbols = ["**", "==", "/=", "<=", ">=", "::", "//", "(/", "/)", "=>",
      "+", "-", "*", "/", "=", "<", ">", "(", ")", "[", "]", ",", ":", "%"];

    const start = _index;
    const rest = _source[start .. $];
    foreach (symbol; symbols) {
      // `(/=` never starts an array constructor
      if (rest.startsWith(symbol) && !(symbol == "(/" && rest.startsWith("(/="))) {
        _index += symbol.length;
        add(TokenKind.symbol, symbol, start);
        return;
      }
    }
    import std.utf : stride;

    _index += stride(rest);
    _diagnostics.error(positionAt(start), "Unexpected character '" ~ rest[0 .. _index - start] ~ "'");
  }
}

unittest {
  import std.algorithm : equal, map;

  static Token[] lex(string source) {
    auto diagnostics = new DiagnosticBag;
    auto tokens = Lexer(source, diagnostics).tokenize();
    assert(!diagnostics.hasErrors, source);
    return tokens;
  }

  assert(lex("X = 1.EQ.2 ! c\n\n;y").map!(t => t.text).equal(["x", "=", "1", "==", "2", null, "y", null, null]));
  assert(lex("a = 1 + & ! c\n\n ! d\n  & 2")[4].position == Position(4, 5));
  assert(lex("1.e2")[0].real_ == 100 && lex("1._dp")[0].real_ == 1 && lex(".5d0")[0].real_ == 0.5);
  assert(lex("'it''s'")[0].text == "it's");
}
