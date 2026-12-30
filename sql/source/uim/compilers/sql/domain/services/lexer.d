module uim.compilers.sql.domain.services.lexer;

import std.array : appender;
import std.ascii : isAlpha, isDigit;
import std.conv : ConvException, to;
import std.uni : isUniAlpha = isAlpha, toUpper;
import std.utf : decode, stride;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.types;

@safe:

/// Splits a script into tokens. Errors are reported and skipped.
struct Lexer {
  private string _source;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private uint _line = 1;
  private size_t _lineStart;
  private size_t _wideBytes; // continuation bytes in the current line

  this(string source, DiagnosticBag diagnostics) {
    _source = source;
    _diagnostics = diagnostics;
  }

  /// The last token is always `endOfFile`.
  Token[] tokenize() {
    auto tokens = appender!(Token[]);
    while (!_diagnostics.isFull) {
      skipBlanks();
      const position = here;
      if (_index >= _source.length) {
        break;
      }
      const start = _index;
      const c = peek;
      if (isDigit(c) || (c == '.' && isDigit(peek(1)))) {
        tokens ~= readNumber(position);
      } else if (c == '\'') {
        tokens ~= Token(TokenKind.text, readQuoted('\'', position), null, position);
      } else if (c == '"' || c == '`') {
        const name = readQuoted(c, position);
        if (name.length == 0) {
          _diagnostics.error(position, "A quoted name must not be empty");
        }
        tokens ~= Token(TokenKind.quotedName, name, null, position);
      } else if (skipWord()) {
        const word = _source[start .. _index];
        tokens ~= Token(TokenKind.word, word, word.toUpper, position);
      } else if (const length = symbolLength()) {
        _index += length;
        tokens ~= Token(TokenKind.symbol, _source[start .. _index], null, position);
      } else {
        advance();
        _diagnostics.error(position, "Unexpected character '" ~ _source[start .. _index] ~ "'");
      }
    }
    tokens ~= Token(TokenKind.endOfFile, null, null, here);
    return tokens.data;
  }

  private char peek(size_t offset = 0) const {
    return _index + offset < _source.length ? _source[_index + offset] : '\0';
  }

  private Position here() const {
    return Position(_line, cast(uint)(_index - _lineStart - _wideBytes + 1));
  }

  /// Skip one code point.
  private void advance() {
    const length = stride(_source, _index);
    _index += length;
    if (_source[_index - 1] == '\n') {
      _line++;
      _lineStart = _index;
      _wideBytes = 0;
    } else {
      _wideBytes += length - 1;
    }
  }

  private void skipBlanks() {
    while (_index < _source.length) {
      const c = peek;
      if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
        advance();
      } else if (c == '-' && peek(1) == '-') {
        while (_index < _source.length && peek != '\n') {
          advance();
        }
      } else if (c == '/' && peek(1) == '*') {
        const position = here;
        _index += 2;
        while (_index < _source.length && !(peek == '*' && peek(1) == '/')) {
          advance();
        }
        if (_index >= _source.length) {
          _diagnostics.error(position, "Missing end of the comment");
          return;
        }
        _index += 2;
      } else {
        return;
      }
    }
  }

  /// Returns false if there is no word at the current position.
  private bool skipWord() {
    const start = _index;
    while (_index < _source.length) {
      const c = peek;
      if (isAlpha(c) || c == '_' || (_index > start && isDigit(c))) {
        _index++;
      } else if (c >= 0x80) {
        size_t next = _index;
        if (!isUniAlpha(decode(_source, next))) {
          break;
        }
        advance();
      } else {
        break;
      }
    }
    return _index > start;
  }

  private Token readNumber(Position position) {
    const start = _index;
    auto kind = TokenKind.integer;
    void skipDigits() {
      while (isDigit(peek)) {
        _index++;
      }
    }

    skipDigits();
    if (peek == '.') {
      kind = TokenKind.decimal;
      _index++;
      skipDigits();
    }
    if (peek == 'e' || peek == 'E') {
      const sign = peek(1) == '+' || peek(1) == '-' ? 1 : 0;
      if (isDigit(peek(1 + sign))) {
        kind = TokenKind.floating;
        _index += 1 + sign;
        skipDigits();
      }
    }
    // 1.2.3 and 12abc are neither numbers nor two tokens
    if (peek == '.' || isAlpha(peek) || peek == '_') {
      while (peek == '.' || isAlpha(peek) || isDigit(peek) || peek == '_') {
        _index++;
      }
      _diagnostics.error(position, "Invalid number '" ~ _source[start .. _index] ~ "'");
      return Token(TokenKind.integer, "0", null, position);
    }
    return Token(kind, _source[start .. _index], null, position);
  }

  /// The quote is written twice inside of the text.
  private string readQuoted(char quote, Position position) {
    auto text = appender!string;
    _index++;
    size_t start = _index;
    while (_index < _source.length) {
      if (peek != quote) {
        advance();
        continue;
      }
      text ~= _source[start .. _index];
      _index++;
      if (peek != quote) {
        return text.data;
      }
      start = _index;
      _index++;
    }
    _diagnostics.error(position, "Missing closing quote");
    return text.data;
  }

  private size_t symbolLength() const {
    switch (peek) {
      case '<':
        return peek(1) == '=' || peek(1) == '>' ? 2 : 1;
      case '>':
        return peek(1) == '=' ? 2 : 1;
      case '!':
        return peek(1) == '=' ? 2 : 0;
      case '|':
        return peek(1) == '|' ? 2 : 0;
      case '+', '-', '*', '/', '%', '=', '(', ')', ',', ';', '.':
        return 1;
      default:
        return 0;
    }
  }
}

unittest {
  auto diagnostics = new DiagnosticBag;
  const tokens = Lexer("SELECT 'it''s', \"a b\" -- x\n/* ä\n */ ä.b >= 1.5e3", diagnostics).tokenize();
  assert(!diagnostics.hasErrors);
  assert(tokens[0].isWord("SELECT") && tokens[1].text == "it's" && tokens[3].text == "a b");
  assert(tokens[4].text == "ä" && tokens[4].position == Position(3, 5));
  assert(tokens[5].isSymbol(".") && tokens[5].position == Position(3, 6));
  assert(tokens[7].isSymbol(">=") && tokens[8].kind == TokenKind.floating);
  assert(tokens[$ - 1].kind == TokenKind.endOfFile);
}
