module uim.compilers.basic.domain.services.lexer;

import std.ascii : isAlpha, isAlphaNum, isDigit, isWhite;
import std.string : stripRight, toUpper;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.services.texts;
import uim.compilers.basic.domain.types;

@safe:

/// Splits source text into tokens.
struct Lexer {
  private string _source;
  private DiagnosticBag _diagnostics;
  private Token[] _tokens;
  private size_t _offset;
  private size_t _counted;    /// Offset up to which `_column` is counted
  private uint _column = 1;
  private uint _line = 1;

  this(string source, DiagnosticBag diagnostics) {
    _source = source;
    _diagnostics = diagnostics;
    if (source.length > 2 && source[0 .. 3] == "\uFEFF") {
      _offset = _counted = 3;
    }
  }

  /// Tokenize the whole source. The result always ends with `eol` and `eof`.
  Token[] tokenize() {
    while (_offset < _source.length) {
      next();
    }
    add(TokenKind.eol, null);
    add(TokenKind.eof, null);
    return _tokens;
  }

  private void next() {
    const c = _source[_offset];
    if (c == '\n' || c == '\r') {
      add(TokenKind.eol, null);
      _offset += c == '\r' && peek(1) == '\n' ? 2 : 1;
      _line++;
      _counted = _offset;
      _column = 1;
    } else if (isWhite(c)) {
      _offset++;
    } else if (c == '\'') {
      skipLine();
    } else if (c == '"') {
      lexText();
    } else if (isAlpha(c)) {
      lexWord();
    } else if (isDigit(c) || c == '.' || c == '&') {
      lexNumber();
    } else {
      lexSymbol();
    }
  }

  private char peek(size_t distance) const {
    return _offset + distance < _source.length ? _source[_offset + distance] : '\0';
  }

  /// Counts only the characters since the last call, long lines stay linear.
  private Position position() {
    _column += cast(uint) characterCount(_source[_counted .. _offset]);
    _counted = _offset;
    return Position(_line, _column);
  }

  private void add(TokenKind kind, string text, double number = 0) {
    _tokens ~= Token(kind, text, number, position);
  }

  private void skipLine() {
    while (_offset < _source.length && _source[_offset] != '\n' && _source[_offset] != '\r') {
      _offset++;
    }
  }

  private void lexText() {
    size_t end = _offset + 1;
    while (end < _source.length && _source[end] != '"' && _source[end] != '\n' && _source[end] != '\r') {
      end++;
    }
    add(TokenKind.text, _source[_offset + 1 .. end]);
    if (end < _source.length && _source[end] == '"') {
      end++;
    } else {
      _diagnostics.error(position, "Missing closing quote");
    }
    _offset = end;
  }

  private void lexWord() {
    size_t end = _offset;
    while (end < _source.length && (isAlphaNum(_source[end]) || _source[end] == '_')) {
      end++;
    }
    auto word = _source[_offset .. end].toUpper;

    if (word == "REM") {
      skipLine();
      return;
    }
    // STRING$ is a function, STRING is a type name
    const isFunctionName = end < _source.length && _source[end] == '$';
    if (!isFunctionName && isReserved(word)) {
      add(TokenKind.keyword, word);
      _offset = end;
      if (word == "DATA") {
        lexData();
      }
      return;
    }

    if (end < _source.length) {
      switch (_source[end]) {
        case '$', '%', '&':
          word ~= _source[end];
          end++;
          break;
        case '!', '#': // the default type needs no suffix
          end++;
          break;
        default:
      }
    }
    add(TokenKind.identifier, word);
    _offset = end;
  }

  /// DATA items may be unquoted, so the usual rules do not apply.
  private void lexData() {
    while (true) {
      while (peek(0) == ' ' || peek(0) == '\t') {
        _offset++;
      }
      if (peek(0) == '"') {
        lexText();
      } else {
        size_t end = _offset;
        while (end < _source.length && _source[end] != ',' && _source[end] != ':'
          && _source[end] != '\n' && _source[end] != '\r') {
          end++;
        }
        add(TokenKind.dataItem, _source[_offset .. end].stripRight);
        _offset = end;
      }
      while (peek(0) == ' ' || peek(0) == '\t') {
        _offset++;
      }
      if (peek(0) != ',') {
        return;
      }
      add(TokenKind.symbol, ",");
      _offset++;
    }
  }

  private void lexNumber() {
    const length = numberLength(_source[_offset .. $]);
    if (length == 0) {
      _diagnostics.error(position, "Unexpected character '" ~ _source[_offset] ~ "'");
      _offset++;
      return;
    }
    const literal = _source[_offset .. _offset + length];
    double value;
    if (!toNumber(literal, value)) {
      _diagnostics.error(position, "Number out of range: " ~ literal);
      value = 0;
    }
    add(TokenKind.number, literal, value);
    _offset += length;
    if (peek(0) == '%' || peek(0) == '&' || peek(0) == '!' || peek(0) == '#') {
      _offset++;
    }
  }

  private void lexSymbol() {
    import std.utf : stride;

    const pair = _source[_offset .. _offset + 2 <= $ ? _offset + 2 : $];
    switch (pair) {
      case "<>", "<=", ">=":
        add(TokenKind.symbol, pair);
        _offset += 2;
        return;
      case "=<":
        add(TokenKind.symbol, "<=");
        _offset += 2;
        return;
      case "=>":
        add(TokenKind.symbol, ">=");
        _offset += 2;
        return;
      default:
    }

    switch (_source[_offset]) {
      case '+', '-', '*', '/', '\\', '^', '=', '<', '>', '(', ')', ',', ';', ':':
        add(TokenKind.symbol, _source[_offset .. _offset + 1]);
        _offset++;
        break;
      case '?':
        add(TokenKind.keyword, "PRINT");
        _offset++;
        break;
      default:
        const length = stride(_source, _offset);
        _diagnostics.error(position, "Unexpected character '" ~ _source[_offset .. _offset + length] ~ "'");
        _offset += length;
    }
  }

  private static bool isReserved(string word) {
    switch (word) {
      case "AND", "AS", "CALL", "CASE", "CONST", "DATA", "DIM", "DO", "DOUBLE", "ELSE", "ELSEIF", "END",
        "ENDIF", "EXIT", "FOR", "FUNCTION", "GOSUB", "GOTO", "IF", "INPUT", "INTEGER", "IS", "LET", "LINE",
        "LONG", "LOOP", "MOD", "NEXT", "NOT", "ON", "OR", "PRINT", "RANDOMIZE", "READ", "REDIM", "RESTORE",
        "RETURN", "SELECT", "SHARED", "SINGLE", "SPC", "STEP", "STOP", "STRING", "SUB", "SWAP", "TAB",
        "THEN", "TO", "UNTIL", "WEND", "WHILE", "XOR":
        return true;
      default:
        return false;
    }
  }
}
