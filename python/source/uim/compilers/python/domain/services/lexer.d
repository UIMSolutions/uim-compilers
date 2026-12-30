module uim.compilers.python.domain.services.lexer;

import std.ascii : isAlphaNum, isDigit, isHexDigit;
import std.string : indexOf, replace, toLower;
import std.uni : isAlpha, isNumber, isMark;
import std.utf : decode;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.fields;
import uim.compilers.python.domain.types;

@safe:

/// Is this a reserved word?
bool isKeyword(string word) pure nothrow @nogc {
  switch (word) {
    case "False", "None", "True", "and", "as", "assert", "async", "await", "break", "class", "continue", "def",
        "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda",
        "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield":
      return true;
    default:
      return false;
  }
}

/// Splits source text into tokens and turns the indentation into block tokens.
struct Lexer {
  private enum tabWidth = 8;

  private string _source;
  private DiagnosticBag _diagnostics;
  private bool _isEmbedded; /// Expression inside of an f-string
  private size_t _offset;
  private int _brackets;
  private int[] _indentation = [0];
  private Token[] _tokens;

  // The column is counted from the last known location, so that long lines stay fast
  private size_t _knownOffset;
  private Position _known;

  this(string source, DiagnosticBag diagnostics, Position start = Position(1, 1), bool isEmbedded = false) {
    _source = source;
    _diagnostics = diagnostics;
    _known = start;
    _isEmbedded = isEmbedded;
    _brackets = isEmbedded ? 1 : 0;
  }

  Token[] tokenize() {
    bool atLineStart = !_isEmbedded;
    while (_offset < _source.length && !_diagnostics.isFull) {
      if (atLineStart && _brackets == 0) {
        atLineStart = false;
        if (readIndentation()) {
          atLineStart = true;
          continue;
        }
      }
      const c = _source[_offset];
      if (c == ' ' || c == '\t' || c == '\f' || c == '\r') {
        _offset++;
      } else if (c == '#') {
        skipComment();
      } else if (c == '\n') {
        if (_brackets == 0) {
          add(TokenKind.newline, null, _offset);
          atLineStart = true;
        }
        _offset++;
      } else if (c == '\\') {
        if (peek(1) == '\n') {
          _offset += 2;
        } else {
          error(_offset, "Unexpected character after '\\'");
          _offset++;
        }
      } else if (c.isDigit || (c == '.' && peek(1).isDigit)) {
        readNumber();
      } else if (c == '"' || c == '\'') {
        readText(_offset, null);
      } else if (c == '_' || c.isAlphaNum || c >= 0x80) {
        readWord();
      } else {
        readSymbol();
      }
    }

    if (!_isEmbedded) {
      if (_tokens.length && _tokens[$ - 1].kind != TokenKind.newline) {
        add(TokenKind.newline, null, _source.length);
      }
      foreach (_; _indentation[1 .. $]) {
        add(TokenKind.dedent, null, _source.length);
      }
    }
    add(TokenKind.eof, null, _source.length);
    return _tokens;
  }

  /// Returns true if the line is empty and was skipped.
  private bool readIndentation() {
    int width;
    size_t end = _offset;
    for (; end < _source.length; end++) {
      const c = _source[end];
      if (c == ' ') {
        width++;
      } else if (c == '\t') {
        width = (width / tabWidth + 1) * tabWidth;
      } else if (c == '\f') {
        width = 0;
      } else {
        break;
      }
    }
    const start = _offset;
    _offset = end;
    if (end < _source.length && _source[end] == '#') {
      skipComment();
    }
    if (_offset >= _source.length) {
      return true;
    }
    if (_source[_offset] == '\n') {
      _offset++;
      return true;
    }

    if (width > _indentation[$ - 1]) {
      _indentation ~= width;
      add(TokenKind.indent, null, end);
    } else {
      while (width < _indentation[$ - 1]) {
        _indentation = _indentation[0 .. $ - 1];
        add(TokenKind.dedent, null, end);
      }
      if (width != _indentation[$ - 1]) {
        error(start, "The indentation does not match any outer block");
        _indentation ~= width;
        add(TokenKind.indent, null, end);
      }
    }
    return false;
  }

  private void skipComment() {
    while (_offset < _source.length && _source[_offset] != '\n') {
      _offset++;
    }
  }

  private void readNumber() {
    const start = _offset;
    TokenKind kind = TokenKind.integer;
    const second = peek(1) | 0x20;
    if (_source[_offset] == '0' && (second == 'x' || second == 'o' || second == 'b')) {
      _offset += 2;
    } else {
      skipDigits();
      if (peek(0) == '.') {
        kind = TokenKind.floating;
        _offset++;
        skipDigits();
      }
      if ((peek(0) | 0x20) == 'e') {
        const signed = peek(1) == '+' || peek(1) == '-';
        if (peek(signed ? 2 : 1).isDigit) {
          kind = TokenKind.floating;
          _offset += signed ? 2 : 1;
          skipDigits();
        }
      }
    }
    while (_offset < _source.length && (_source[_offset].isAlphaNum || _source[_offset] == '_')) {
      _offset++;
    }
    const text = _source[start .. _offset];
    if (!isValidNumber(text, kind)) {
      error(start, "Invalid number '" ~ (text.length > 40 ? text[0 .. 40] ~ "..." : text) ~ "'");
    }
    add(kind, text.replace("_", "").toLower, start);
  }

  private void skipDigits() {
    while (_offset < _source.length && (_source[_offset].isDigit || _source[_offset] == '_')) {
      _offset++;
    }
  }

  private static bool isValidNumber(string text, TokenKind kind) {
    if (text[$ - 1] == '_' || text.indexOf("__") >= 0 || text.indexOf("_.") >= 0 || text.indexOf("._") >= 0) {
      return false;
    }
    const prefix = text.length > 1 && text[0] == '0' ? text[1] | 0x20 : 0;
    if (prefix == 'x' || prefix == 'o' || prefix == 'b') {
      foreach (c; text[2 .. $]) {
        if (c != '_' && !(prefix == 'x' ? c.isHexDigit : prefix == 'o' ? c >= '0' && c <= '7' : c == '0' || c == '1')) {
          return false;
        }
      }
      return text.length > 2;
    }
    bool onlyZeros = true;
    foreach (i, c; text) {
      if (c.isDigit || c == '_') {
        onlyZeros = onlyZeros && (c == '0' || c == '_');
      } else if (kind == TokenKind.integer || !(c == '.' || (c | 0x20) == 'e' || c == '+' || c == '-')) {
        return false;
      }
    }
    // 012 would be octal in other languages
    return kind == TokenKind.floating || text[0] != '0' || onlyZeros;
  }

  private void readWord() {
    const start = _offset;
    while (_offset < _source.length) {
      const c = _source[_offset];
      if (c == '_' || c.isAlphaNum) {
        _offset++;
      } else if (c >= 0x80) {
        size_t next = _offset;
        const symbol = decode(_source, next);
        if (!symbol.isAlpha && !symbol.isNumber && !symbol.isMark) {
          break;
        }
        _offset = next;
      } else {
        break;
      }
    }
    if (_offset == start) {
      size_t next = start;
      decode(_source, next);
      error(start, "Unexpected character '" ~ _source[start .. next] ~ "'");
      _offset = next;
      return;
    }
    const word = _source[start .. _offset];
    if (word.length <= 2 && (peek(0) == '"' || peek(0) == '\'') && isPrefix(word.toLower)) {
      readText(start, word.toLower);
      return;
    }
    add(word.isKeyword ? TokenKind.keyword : TokenKind.identifier, word, start);
  }

  private static bool isPrefix(string word) pure nothrow @nogc {
    switch (word) {
      case "r", "u", "b", "f", "rb", "br", "rf", "fr": return true;
      default: return false;
    }
  }

  private void readText(size_t start, string prefix) {
    const isRaw = prefix.indexOf('r') >= 0;
    const isFormat = prefix.indexOf('f') >= 0;
    if (prefix.indexOf('b') >= 0) {
      error(start, "Bytes literals are not supported");
    }
    const open = _offset;
    if (auto message = skipQuoted(_source, _offset, isFormat)) {
      error(start, message);
      // Continue with the next line, the rest of this one would only cause follow-up errors
      _offset = open;
      while (_offset < _source.length && _source[_offset] != '\n') {
        _offset++;
      }
      add(TokenKind.text, "", start);
      return;
    }
    const width = _offset - open >= 6 && _source[open + 1] == _source[open] && _source[open + 2] == _source[open] ? 3 : 1;
    const content = _source[open + width .. _offset - width];
    if (isFormat) {
      add(TokenKind.formatText, content, open + width);
      _tokens[$ - 1].isRaw = isRaw;
      return;
    }
    string message;
    const text = isRaw ? content : resolveEscapes(content, message);
    if (message.length) {
      error(start, message);
    }
    add(TokenKind.text, text, start);
  }

  private void readSymbol() {
    static immutable symbols = [
      "**=", "//=", ">>=", "<<=", "...", "**", "//", ">>", "<<", "<=", ">=", "==", "!=", "->", "+=", "-=", "*=",
      "/=", "%=", "&=", "|=", "^=", "@=", ":=", "+", "-", "*", "/", "%", "@", "&", "|", "^", "~", "<", ">", "(",
      ")", "[", "]", "{", "}", ",", ":", ".", ";", "="
    ];
    const rest = _source[_offset .. $];
    foreach (symbol; symbols) {
      if (rest.length >= symbol.length && rest[0 .. symbol.length] == symbol) {
        if (symbol == "(" || symbol == "[" || symbol == "{") {
          _brackets++;
        } else if ((symbol == ")" || symbol == "]" || symbol == "}") && _brackets > (_isEmbedded ? 1 : 0)) {
          _brackets--;
        }
        add(TokenKind.symbol, symbol, _offset);
        _offset += symbol.length;
        return;
      }
    }
    error(_offset, "Unexpected character '" ~ _source[_offset .. _offset + 1] ~ "'");
    _offset++;
  }

  private char peek(size_t distance) const {
    return _offset + distance < _source.length ? _source[_offset + distance] : '\0';
  }

  private void add(TokenKind kind, string text, size_t offset) {
    _tokens ~= Token(kind, text, positionOf(offset));
  }

  private void error(size_t offset, string message) {
    _diagnostics.error(positionOf(offset), message);
  }

  private Position positionOf(size_t offset) {
    if (offset < _knownOffset) {
      // Only happens for short distances
      Position result = _known;
      foreach_reverse (i; offset .. _knownOffset) {
        if (_source[i] != '\n' && (_source[i] & 0xC0) != 0x80 && result.column > 1) {
          result.column--;
        }
      }
      return result;
    }
    _known = advance(_known, _source[_knownOffset .. offset]);
    _knownOffset = offset;
    return _known;
  }
}

/// Position behind the given text
Position advance(Position position, string text) pure nothrow @nogc {
  foreach (unit; text) {
    if (unit == '\n') {
      position.line++;
      position.column = 1;
    } else if ((unit & 0xC0) != 0x80) {
      position.column++;
    }
  }
  return position;
}

/// Replace the escape sequences of a string literal. Unknown ones stay as they are.
string resolveEscapes(string text, out string error) {
  import std.array : appender;
  import std.conv : parse;
  import std.utf : isValidDchar;

  if (text.indexOf('\\') < 0) {
    return text;
  }
  auto result = appender!string;
  size_t position;
  while (position < text.length) {
    const c = text[position++];
    if (c != '\\' || position >= text.length) {
      result ~= c;
      continue;
    }
    const code = text[position++];
    switch (code) {
      case '\n': break;
      case '\\': result ~= '\\'; break;
      case '\'': result ~= '\''; break;
      case '"': result ~= '"'; break;
      case 'a': result ~= '\a'; break;
      case 'b': result ~= '\b'; break;
      case 'f': result ~= '\f'; break;
      case 'n': result ~= '\n'; break;
      case 'r': result ~= '\r'; break;
      case 't': result ~= '\t'; break;
      case 'v': result ~= '\v'; break;
      case '0': .. case '7':
        uint octal = code - '0';
        foreach (_; 0 .. 2) {
          if (position < text.length && text[position] >= '0' && text[position] <= '7') {
            octal = octal * 8 + (text[position++] - '0');
          }
        }
        result ~= cast(dchar) octal;
        break;
      case 'x', 'u', 'U':
        const width = code == 'x' ? 2 : code == 'u' ? 4 : 8;
        uint symbol;
        size_t count;
        while (count < width && position < text.length && text[position].isHexDigit) {
          const digit = text[position++];
          symbol = symbol * 16 + (digit.isDigit ? digit - '0' : (digit | 0x20) - 'a' + 10);
          count++;
        }
        if (count < width || !isValidDchar(symbol)) {
          error = "Invalid escape sequence '\\" ~ code ~ "'";
          return null;
        }
        result ~= cast(dchar) symbol;
        break;
      case 'N':
        error = "Escape sequences with character names are not supported";
        return null;
      default:
        result ~= '\\';
        result ~= code;
    }
  }
  return result.data;
}

unittest {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer("if a:\n  b = f'{x[\"y\"]}' # c\n\nc", diagnostics).tokenize();
  TokenKind[] kinds;
  foreach (token; tokens) {
    kinds ~= token.kind;
  }
  with (TokenKind) {
    assert(kinds == [keyword, identifier, symbol, newline, indent, identifier, symbol, formatText, newline, dedent,
        identifier, newline, eof]);
  }
  assert(tokens[7].position == Position(2, 9));
  assert(!diagnostics.hasErrors);
}
