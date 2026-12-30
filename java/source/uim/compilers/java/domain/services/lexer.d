module uim.compilers.java.domain.services.lexer;

import std.algorithm : canFind;
import std.ascii : isDigit, isHexDigit;
import std.conv : ConvException, to;
import std.uni : isAlpha;
import std.utf : decode, encode;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.texts;
import uim.compilers.java.domain.types;

@safe:

private immutable bool[string] keywords;

shared static this() {
  bool[string] table;
  foreach (word; ["abstract", "assert", "boolean", "break", "byte", "case", "catch", "char", "class", "const",
      "continue", "default", "do", "double", "else", "enum", "extends", "final", "finally", "float", "for", "goto",
      "if", "implements", "import", "instanceof", "int", "interface", "long", "native", "new", "package", "private",
      "protected", "public", "return", "short", "static", "strictfp", "super", "switch", "synchronized", "this",
      "throw", "throws", "transient", "try", "void", "volatile", "while", "null", "_"]) {
    table[word] = true;
  }
  keywords = (() @trusted => cast(immutable) table)();
}

/// Longest operators first. `>>` and `>>>` are left to the parser, because of `List<List<String>>`.
private immutable string[] operators = [
  "<<=", "...", "->", "::", "++", "--", "&&", "||", "==", "!=", "<=", "+=", "-=", "*=", "/=", "&=", "|=", "^=",
  "%=", "<<", "(", ")", "{", "}", "[", "]", ";", ",", ".", "@", "=", ">", "<", "!", "~", "?", ":", "+", "-", "*",
  "/", "&", "|", "^", "%"
];

/// Splits source text, which has to be valid UTF-8, into tokens.
struct Lexer {
  private string _source;
  private DiagnosticBag _diagnostics;
  private size_t _index;
  private uint _line = 1;
  private size_t _lineStart;
  private Token[] _tokens;

  this(string source, DiagnosticBag diagnostics) {
    _source = source;
    _diagnostics = diagnostics;
  }

  /// All tokens. The last one has the kind `end`.
  Token[] tokenize() {
    while (skipSpace()) {
      const start = _index;
      auto token = next();
      if (_tokens.length) {
        // Set in hindsight, because only now it is known what follows
        _tokens[$ - 1].isAdjacent = _tokenEnd == start;
      }
      _tokenEnd = _index;
      if (token.text.length) {
        _tokens ~= token;
      }
    }
    _tokens ~= Token(TokenKind.end, "end of file", here);
    return _tokens;
  }

  private size_t _tokenEnd;

  private Position here() {
    import std.utf : count;

    // Lines can be long, so continue behind the characters that were already counted
    if (_countedIndex < _lineStart || _countedIndex > _index) {
      _countedIndex = _lineStart;
      _countedColumns = 0;
    }
    _countedColumns += count(_source[_countedIndex .. _index]);
    _countedIndex = _index;
    return Position(_line, cast(uint) _countedColumns + 1);
  }

  private size_t _countedIndex;
  private size_t _countedColumns;

  private char peek(size_t offset = 0) const {
    return _index + offset < _source.length ? _source[_index + offset] : '\0';
  }

  private bool startsWith(string text) const {
    return _source.length - _index >= text.length && _source[_index .. _index + text.length] == text;
  }

  private void newLine() {
    _index++;
    _line++;
    _lineStart = _index;
  }

  /// Returns false at the end of the source.
  private bool skipSpace() {
    while (_index < _source.length) {
      const c = _source[_index];
      if (c == '\n') {
        newLine();
      } else if (c == ' ' || c == '\t' || c == '\r' || c == '\f') {
        _index++;
      } else if (startsWith("//")) {
        while (_index < _source.length && _source[_index] != '\n') {
          _index++;
        }
      } else if (startsWith("/*")) {
        const start = here;
        _index += 2;
        while (!startsWith("*/")) {
          if (_index >= _source.length) {
            _diagnostics.error(start, "The comment is not closed");
            return false;
          }
          if (_source[_index] == '\n') {
            newLine();
          } else {
            _index++;
          }
        }
        _index += 2;
      } else {
        return true;
      }
    }
    return false;
  }

  /// Returns a token without text after an error.
  private Token next() {
    const position = here;
    const start = _index;
    const c = peek;
    if (c.isDigit || (c == '.' && peek(1).isDigit)) {
      return number(position);
    }
    if (c == '"') {
      return startsWith(`"""`) ? textBlock(position) : text(position);
    }
    if (c == '\'') {
      return character(position);
    }
    if (skipIdentifier()) {
      const word = _source[start .. _index];
      if (word == "true" || word == "false") {
        auto token = Token(TokenKind.literal, word, position);
        token.value = Constant.of(word == "true");
        return token;
      }
      return Token(word in keywords ? TokenKind.keyword : TokenKind.identifier, word, position);
    }
    foreach (operator; operators) {
      if (startsWith(operator)) {
        _index += operator.length;
        return Token(TokenKind.operator, operator, position);
      }
    }
    const illegal = decode(_source, _index);
    _diagnostics.error(position, "Illegal character '" ~ illegal.to!string ~ "'");
    return Token.init;
  }

  private bool skipIdentifier() {
    const start = _index;
    while (_index < _source.length) {
      size_t next = _index;
      const c = decode(_source, next);
      const isValid = c < 0x80
        ? (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$' || (_index > start && c >= '0' && c <= '9')
        : isAlpha(c);
      if (!isValid) {
        break;
      }
      _index = next;
    }
    return _index > start;
  }

  private Token number(Position position) {
    const start = _index;
    uint radix = 10;
    if (peek == '0' && (peek(1) == 'x' || peek(1) == 'X')) {
      radix = 16;
    } else if (peek == '0' && (peek(1) == 'b' || peek(1) == 'B')) {
      radix = 2;
    }
    bool isFloating;
    if (radix != 10) {
      _index += 2;
      if (peek == '_') {
        _diagnostics.error(position, "A number must not start with an underscore");
      }
      while (peek.isHexDigit || peek == '_') {
        _index++;
      }
      if (radix == 16 && (peek == '.' || peek == 'p' || peek == 'P')) {
        isFloating = true;
        if (peek == '.') {
          _index++;
          while (peek.isHexDigit || peek == '_') {
            _index++;
          }
        }
        if (peek != 'p' && peek != 'P') {
          _diagnostics.error(position, "A hexadecimal floating-point number needs an exponent like 'p0'");
          return Token.init;
        }
        _index++;
        if (peek == '+' || peek == '-') {
          _index++;
        }
        skipDigits();
      }
    } else {
      skipDigits();
      if (peek == '.' && !(peek(1) == '.' || (peek(1) != 'e' && peek(1) != 'E' && peek(1) != 'f' && peek(1) != 'F'
          && peek(1) != 'd' && peek(1) != 'D' && isAlpha(peek(1))))) {
        isFloating = true;
        _index++;
        skipDigits();
      }
      if (peek == 'e' || peek == 'E') {
        isFloating = true;
        _index++;
        if (peek == '+' || peek == '-') {
          _index++;
        }
        if (!peek.isDigit) {
          _diagnostics.error(position, "The exponent of the number has no digits");
          return Token.init;
        }
        skipDigits();
      }
    }

    auto digits = _source[start .. _index];
    if (digits.canFind('_')) {
      import std.array : replace;

      if (digits[$ - 1] == '_') {
        _diagnostics.error(position, "A number must not end with an underscore");
      }
      digits = digits.replace("_", "");
    }
    const suffix = peek;
    auto token = Token(TokenKind.literal, _source[start .. _index], position);
    if (suffix == 'f' || suffix == 'F' || suffix == 'd' || suffix == 'D') {
      isFloating = true;
      _index++;
    } else if (!isFloating && (suffix == 'l' || suffix == 'L')) {
      _index++;
    }
    const end = _index;
    if (skipIdentifier()) {
      _diagnostics.error(position, "Invalid number " ~ _source[start .. _index]);
      _index = end;
      return Token.init;
    }

    if (isFloating) {
      const isFloat = suffix == 'f' || suffix == 'F';
      try {
        const value = parseFloating(digits, isFloat);
        if (value == double.infinity) {
          throw new ConvException("overflow");
        }
        token.value = Constant.of(isFloat ? TypeKind.float_ : TypeKind.double_, value);
      } catch (ConvException) {
        _diagnostics.error(position, "The floating-point number is out of range");
      }
      return token;
    }
    integer(token, digits, radix, suffix == 'l' || suffix == 'L');
    return token;
  }

  private void skipDigits() {
    while (peek.isDigit || peek == '_') {
      _index++;
    }
  }

  private void integer(ref Token token, string digits, uint radix, bool isLong) {
    if (radix != 10) {
      digits = digits[2 .. $];
    } else if (digits.length > 1 && digits[0] == '0') {
      radix = 8;
    }
    ulong value;
    try {
      value = digits.to!ulong(radix);
    } catch (ConvException) {
      _diagnostics.error(token.position, "Invalid or too large integer number");
      return;
    }
    if (radix == 10) {
      const limit = isLong ? 1UL << 63 : 1UL << 31;
      token.needsNegation = value == limit;
      if (value > limit) {
        _diagnostics.error(token.position, "The integer number is too large" ~ (isLong ? "" : " for the type int"));
      }
    } else if (!isLong && value > uint.max) {
      _diagnostics.error(token.position, "The integer number is too large for the type int");
    }
    token.value = isLong ? Constant.of(TypeKind.long_, cast(long) value)
      : Constant.of(TypeKind.int_, cast(long) cast(int) value);
  }

  private Token character(Position position) {
    const start = _index++;
    wstring value;
    if (peek == '\'' || peek == '\n' || peek == '\0') {
      _diagnostics.error(position, "Empty character literal");
      if (peek == '\'') {
        _index++;
      }
      return Token.init;
    }
    appendCharacter(value, false);
    if (peek != '\'') {
      _diagnostics.error(position, "The character literal is not closed or has more than one character");
      while (_index < _source.length && peek != '\'' && peek != '\n') {
        _index++;
      }
      if (peek == '\'') {
        _index++;
      }
      return Token.init;
    }
    _index++;
    if (value.length != 1) {
      _diagnostics.error(position, "The character does not fit into the type char");
      return Token.init;
    }
    auto token = Token(TokenKind.literal, _source[start .. _index], position);
    token.value = Constant.of(TypeKind.char_, cast(long) value[0]);
    return token;
  }

  private Token text(Position position) {
    const start = _index++;
    wstring value;
    while (peek != '"') {
      if (_index >= _source.length || peek == '\n') {
        _diagnostics.error(position, "The string is not closed");
        return Token.init;
      }
      appendCharacter(value, false);
    }
    _index++;
    auto token = Token(TokenKind.literal, _source[start .. _index], position);
    token.value = Constant.of(value);
    return token;
  }

  private Token textBlock(Position position) {
    import std.algorithm : min;
    import std.string : split, stripRight;

    const start = _index;
    _index += 3;
    while (peek == ' ' || peek == '\t' || peek == '\r') {
      _index++;
    }
    if (peek != '\n') {
      _diagnostics.error(position, `The opening """ has to be followed by a line break`);
      return Token.init;
    }
    newLine();
    const contentStart = _index;
    const contentLine = _line;
    while (!startsWith(`"""`)) {
      if (_index >= _source.length) {
        _diagnostics.error(position, "The text block is not closed");
        return Token.init;
      }
      if (peek == '\\' && peek(1) != '\n' && peek(1) != '\0') {
        _index += 2;
      } else if (peek == '\n') {
        newLine();
      } else {
        _index++;
      }
    }
    auto lines = _source[contentStart .. _index].split('\n');
    const end = _index + 3;
    const endLine = _line;
    const endLineStart = _lineStart;

    // Remove the common indentation, for which the line of the closing delimiter counts too
    static size_t indentationOf(string line) {
      size_t count;
      while (count < line.length && (line[count] == ' ' || line[count] == '\t')) {
        count++;
      }
      return count;
    }

    size_t indentation = size_t.max;
    foreach (i, line; lines) {
      if (i + 1 == lines.length || line.stripRight.length) {
        indentation = min(indentation, indentationOf(line));
      }
    }
    string content;
    foreach (i, line; lines) {
      const stripped = line.stripRight;
      content ~= (stripped.length > indentation ? stripped[indentation .. $] : "") ~ (i + 1 < lines.length ? "\n" : "");
    }

    // Escapes are handled at last, so that they can protect whitespace
    auto inner = Lexer(content, _diagnostics);
    inner._line = contentLine;
    wstring value;
    while (inner._index < content.length) {
      inner.appendCharacter(value, true);
    }
    _index = end;
    _line = endLine;
    _lineStart = endLineStart;
    auto token = Token(TokenKind.literal, _source[start .. _index], position);
    token.value = Constant.of(value);
    return token;
  }

  /// Append the next, possibly escaped, character.
  private void appendCharacter(ref wstring target, bool isBlock) {
    if (peek != '\\') {
      const isLineEnd = peek == '\n';
      wchar[2] buffer;
      const c = decode(_source, _index);
      const length = encode(buffer, c);
      target ~= buffer[0 .. length].idup;
      if (isLineEnd) {
        _line++;
      }
      return;
    }
    const position = here;
    _index++;
    const c = peek;
    if (_index < _source.length) {
      _index++;
    }
    switch (c) {
      case 'n': target ~= '\n'; break;
      case 't': target ~= '\t'; break;
      case 'r': target ~= '\r'; break;
      case 'b': target ~= '\b'; break;
      case 'f': target ~= '\f'; break;
      case 's': target ~= ' '; break;
      case '"': target ~= '"'; break;
      case '\'': target ~= '\''; break;
      case '\\': target ~= '\\'; break;
      case '0': .. case '7': {
        uint value = c - '0';
        const maxDigits = c <= '3' ? 2 : 1;
        foreach (_; 0 .. maxDigits) {
          if (peek < '0' || peek > '7') {
            break;
          }
          value = value * 8 + (peek - '0');
          _index++;
        }
        target ~= cast(wchar) value;
        break;
      }
      case 'u': {
        while (peek == 'u') {
          _index++;
        }
        uint value;
        foreach (_; 0 .. 4) {
          if (!peek.isHexDigit) {
            _diagnostics.error(position, "Invalid Unicode escape");
            return;
          }
          value = value * 16 + (peek.isDigit ? peek - '0' : (peek | 0x20) - 'a' + 10);
          _index++;
        }
        target ~= cast(wchar) value;
        break;
      }
      case '\n':
        if (isBlock) {
          _line++;
          break;
        }
        goto default;
      default:
        _diagnostics.error(position, "Invalid escape sequence");
    }
  }
}

unittest {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer("a>>=0x1F_FFL 1.5e3f 'ä' \"\\u0041\\n\" 077 .5 1..2", diagnostics).tokenize();
  assert(diagnostics.items.length == 0);
  assert(tokens[1].isOperator(">") && tokens[1].isAdjacent && tokens[2].isAdjacent && tokens[3].isOperator("="));
  assert(tokens[4].value == Constant.of(TypeKind.long_, 0x1FFFL));
  assert(tokens[5].value == Constant.of(TypeKind.float_, 1500.0));
  assert(tokens[6].value.integer == 'ä' && tokens[7].value.text == "A\n"w);
  assert(tokens[8].value.integer == 63 && tokens[9].value.floating == 0.5);
}

unittest {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer("\"\"\"\n    a\n      b \\\n    c\n    \"\"\" x", diagnostics).tokenize();
  assert(tokens[0].value.text == "a\n  b c\n"w, tokens[0].value.text.to!string);
  assert(tokens[1].position == Position(5, 9));
}

unittest {
  foreach (bad; ["\"abc", "'ab'", "''", "/* x", "#", "1e", "0x", "2147483649", "12abc", "'\\q'", "\"\"\"x\"\"\""]) {
    auto diagnostics = new DiagnosticBag;
    Lexer(bad, diagnostics).tokenize();
    assert(diagnostics.hasErrors, bad);
  }
}
