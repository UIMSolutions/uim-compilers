module uim.compilers.cobol.domain.services.lexer;

import std.algorithm : all, among, any, canFind, startsWith;
import std.array : appender, array, replicate, split;
import std.ascii : isAlpha, isAlphaNum, isDigit, isHexDigit;
import std.conv : ConvException, to;
import std.string : lineSplitter, strip, stripLeft, stripRight;
import std.uni : toUpper;
import std.utf : stride;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types;

@safe:

/**
 * Splits COBOL source text into tokens.
 *
 * Fixed format has a sequence number in columns 1 to 6, an indicator in column 7
 * and ignores everything after column 72. It is assumed if all lines look like
 * that. A `>>SOURCE FORMAT` directive overrides this.
 */
struct Lexer {
  private enum firstColumn = 7;  /// Zero-based start of the text in fixed format
  private enum lastColumn = 72;

  private string[] _lines;
  private DiagnosticBag _diagnostics;
  private Token[] _tokens;
  private bool _isFixed;
  private bool _warnedAboutColumns;
  private size_t _number;        /// Index of the current line
  private string _line;
  private size_t _column;
  private bool _afterSeparator;
  private bool _expectsPicture;

  this(string source, DiagnosticBag diagnostics) {
    _lines = source.lineSplitter.array;
    _diagnostics = diagnostics;
    _isFixed = looksFixed(_lines);
  }

  Token[] tokenize() {
    for (_number = 0; _number < _lines.length && !_diagnostics.isFull; _number++) {
      if (startLine()) {
        scanLine();
      }
    }
    if (_number >= _lines.length) {
      _number = _lines.length ? _lines.length - 1 : 0;
      _column = _lines.length ? _lines[$ - 1].length : 0;
    }
    add(TokenKind.eof, null, here);
    return _tokens;
  }

  private static bool looksFixed(string[] lines) pure {
    bool hasText;
    foreach (line; lines) {
      const text = line.stripRight;
      if (text.length == 0 || text.stripLeft.startsWith(">>")) {
        continue;
      }
      hasText = true;
      const prefix = text[0 .. text.length < 6 ? text.length : 6];
      if (!prefix.all!(c => c == ' ' || isDigit(c)) || text.length > 80
          || (text.length > 6 && !text[6].among(' ', '*', '-', '/', 'D', 'd'))) {
        return false;
      }
    }
    return hasText;
  }

  /// Prepare the current line. Returns false if there is nothing to scan.
  private bool startLine() {
    _line = _lines[_number];
    _column = 0;
    const text = _line.strip;
    if (text.startsWith(">>")) {
      directive(text[2 .. $].toUpper.split);
      return false;
    }
    if (_isFixed) {
      cutLine();
      if (_line.length <= 6 || _line[6].among('*', '/', 'D', 'd')) {
        return false;
      }
      if (_line[6] == '-') {
        _diagnostics.error(here, "Only text literals can be continued on the next line");
        return false;
      }
      _column = firstColumn;
      return true;
    }
    // Classic comment lines are common in free format as well
    return !(_line.length > 6 && _line[6] == '*' && _line[0 .. 6].all!(c => c == ' ' || isDigit(c)));
  }

  /// Remove the identification area.
  private void cutLine() {
    if (_line.length > lastColumn) {
      size_t end = lastColumn;
      while (end > 0 && (_line[end] & 0xC0) == 0x80) {
        end--;
      }
      if (_line[end .. $].strip.length && !_warnedAboutColumns) {
        _warnedAboutColumns = true;
        _diagnostics.warning(Position(cast(uint)(_number + 1), lastColumn + 1),
          "Text after column 72 is ignored in fixed format. Use >>SOURCE FORMAT IS FREE for longer lines");
      }
      _line = _line[0 .. end];
    }
  }

  private void directive(string[] words) {
    if (words.canFind("SOURCE") || words.canFind("SET")) {
      if (words.canFind("FREE")) {
        _isFixed = false;
        return;
      }
      if (words.canFind("FIXED")) {
        _isFixed = true;
        return;
      }
    }
    _diagnostics.warning(Position(cast(uint)(_number + 1), 1), "This compiler directive is ignored");
  }

  private Position here() const pure nothrow @nogc {
    return Position(cast(uint)(_number + 1), cast(uint)(_column + 1));
  }

  private char peek(size_t distance = 0) const pure nothrow @nogc {
    return _column + distance < _line.length ? _line[_column + distance] : '\0';
  }

  private void add(TokenKind kind, string text, Position position, Decimal number = Decimal.init) {
    _tokens ~= Token(kind, text, number, position, _afterSeparator);
    _afterSeparator = false;
  }

  private void scanLine() {
    while (_column < _line.length) {
      const c = peek;
      if (c == ' ' || c == '\t') {
        _column++;
      } else if (c == '*' && peek(1) == '>') {
        return;
      } else if (_expectsPicture) {
        scanPicture();
      } else if (isAlphaNum(c)) {
        if (!scanWord()) {
          return;
        }
      } else if (c == '"' || c == '\'') {
        scanText();
      } else if (c == '.' && isDigit(peek(1))) {
        scanNumber();
      } else {
        scanSymbol();
      }
    }
  }

  private static bool isWordCharacter(char c) pure nothrow @nogc {
    return isAlphaNum(c) || c == '-' || c == '_';
  }

  /// Word or number. Returns false if the rest of the line is a comment.
  private bool scanWord() {
    const position = here;
    size_t end = _column;
    while (end < _line.length && isWordCharacter(_line[end])) {
      end++;
    }
    while (_line[end - 1] == '-') {
      end--;
    }
    if (!_line[_column .. end].any!isAlpha) {
      scanNumber();
      return true;
    }

    const word = _line[_column .. end].toUpper;
    _column = end;
    if (word == "X" && (peek == '"' || peek == '\'')) {
      scanHexadecimal(position);
      return true;
    }
    add(TokenKind.word, word, position);
    if (word == "PIC" || word == "PICTURE") {
      _expectsPicture = true;
    }
    return !word.among("AUTHOR", "INSTALLATION", "DATE-WRITTEN", "DATE-COMPILED", "SECURITY", "REMARKS")
      || peek != '.';
  }

  private void scanNumber() {
    const position = here;
    const start = _column;
    int decimals;
    while (isDigit(peek)) {
      _column++;
    }
    if (peek == '.' && isDigit(peek(1))) {
      _column++;
      while (isDigit(peek)) {
        _column++;
        decimals++;
      }
    }
    const text = _line[start .. _column];
    Decimal number;
    if (text.length > Decimal.maxDigits) {
      _diagnostics.error(position, "The number has too many digits");
    } else {
      foreach (c; text) {
        if (c != '.') {
          number.value = number.value * 10L + long(c - '0');
        }
      }
      number.scale = decimals;
    }
    add(TokenKind.number, text, position, number);
  }

  private void scanPicture() {
    const position = here;
    size_t end = _column;
    while (end < _line.length && _line[end] != ' ' && _line[end] != '\t') {
      end++;
    }
    auto text = _line[_column .. end].toUpper;
    if (text == "IS") {
      _column = end;
      return;
    }
    _expectsPicture = false;
    // A final period ends the entry
    while (text.length && text[$ - 1].among('.', ',', ';')) {
      text = text[0 .. $ - 1];
      end--;
    }
    _column = end;
    add(TokenKind.picture, text, position);
  }

  private void scanText() {
    const position = here;
    const quote = peek;
    _column++;
    auto text = appender!string;
    while (true) {
      const start = _column;
      while (_column < _line.length && _line[_column] != quote) {
        _column++;
      }
      text ~= _line[start .. _column];
      if (_column == _line.length) {
        if (continueText(quote, text)) {
          continue;
        }
        _diagnostics.error(position, "The closing quote is missing");
        break;
      }
      _column++;
      if (peek != quote) {
        break;
      }
      text ~= quote;
      _column++;
    }
    add(TokenKind.text, text.data, position);
  }

  /// Move to the continuation line of an open literal, which exists in fixed format only.
  private bool continueText(Output)(char quote, ref Output text) {
    if (!_isFixed || _number + 1 >= _lines.length) {
      return false;
    }
    const next = _lines[_number + 1];
    if (next.length <= firstColumn || next[6] != '-') {
      return false;
    }
    const body_ = next[firstColumn .. $].stripLeft;
    if (body_.length == 0 || body_[0] != quote) {
      return false;
    }
    // The literal extends up to column 72
    text ~= " ".replicate(lastColumn - _line.length);
    _number++;
    _line = next;
    cutLine();
    _column = next.length - body_.length + 1;
    return true;
  }

  private void scanHexadecimal(Position position) {
    const quote = peek;
    size_t end = _column + 1;
    while (end < _line.length && _line[end] != quote) {
      end++;
    }
    const digits = _line[_column + 1 .. end];
    _column = end < _line.length ? end + 1 : end;
    if (end == _line.length || digits.length == 0 || digits.length % 2 || !digits.all!isHexDigit) {
      _diagnostics.error(position, "A hexadecimal literal needs pairs of digits in quotes");
    }
    auto text = appender!string;
    for (size_t i = 0; i + 1 < digits.length && digits.all!isHexDigit; i += 2) {
      text ~= cast(dchar) digits[i .. i + 2].to!ubyte(16);
    }
    add(TokenKind.text, text.data, position);
  }

  private void scanSymbol() {
    const position = here;
    const c = peek;
    const next = peek(1);
    if (c == '.') {
      _column++;
      add(TokenKind.period, ".", position);
      return;
    }
    if (c == ',' || c == ';') {
      _column++;
      _afterSeparator = true;
      return;
    }
    size_t length = 1;
    if ((c == '*' && next == '*') || (c == '<' && next.among('=', '>')) || (c == '>' && next == '=')) {
      length = 2;
    } else if (!c.among('(', ')', '+', '-', '*', '/', '=', '<', '>', ':')) {
      length = stride(_line, _column);
      _diagnostics.error(position, "Unexpected character '" ~ _line[_column .. _column + length] ~ "'");
      _column += length;
      return;
    }
    add(TokenKind.symbol, _line[_column .. _column + length], position);
    _column += length;
  }
}

unittest {
  import std.algorithm : map;
  import std.array : join;

  string tokens(string source) {
    auto bag = new DiagnosticBag;
    const result = Lexer(source, bag).tokenize().map!(t => t.text).join("|");
    return bag.items.length ? bag.items[0].toString : result;
  }

  // Free format
  assert(tokens("move 1.5 to a-b. *> comment") == "MOVE|1.5|TO|A-B|.|");
  assert(tokens("01 X PIC IS $$,$$9.99.") == "01|X|PIC|$$,$$9.99|.|");
  assert(tokens("01 X PIC 9(3)V99 VALUE 1.") == "01|X|PIC|9(3)V99|VALUE|1|.|");
  assert(tokens("1000-MAIN. A ** 2 <= .5") == "1000-MAIN|.|A|**|2|<=|.5|");
  assert(tokens(`DISPLAY "a""b" 'c"' X"4142"`) == `DISPLAY|a"b|c"|AB|`);
  assert(tokens("AUTHOR. Ann's \"team\nDATE") == "AUTHOR|DATE|");
  assert(tokens("DISPLAY \"a") == "1:9: error: The closing quote is missing");
  assert(tokens("DISPLAY ä") == "1:9: error: Unexpected character 'ä'");

  // Fixed format
  assert(tokens("000100 MOVE A\n      * comment\n000200     TO B.") == "MOVE|A|TO|B|.|");
  assert(tokens("       DISPLAY \"" ~ "x".replicate(50) ~ "\n      -    \"y\".") == "DISPLAY|" ~ "x".replicate(50)
      ~ "      y|.|");
  assert(tokens("       A" ~ " ".replicate(64) ~ "ID000001").startsWith("1:73: warning"));
  assert(tokens(">>SOURCE FORMAT IS FREE\n       A" ~ " ".replicate(64) ~ "B") == "A|B|");
}
