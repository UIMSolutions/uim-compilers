module uim.compilers.fortran.domain.services.inputreader;

import std.algorithm : among;
import std.ascii : toLower;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.services.texts;
import uim.compilers.fortran.domain.types.value;

@safe:

/// Values of IOSTAT.
enum ReadStatus {
  success = 0,
  endOfFile = -1,
  invalidValue = 5010
}

/// Reads the values of one READ statement.
struct InputReader {
  private bool delegate(out string line) @safe _nextLine;
  private bool _readsLines;
  private string _line;
  private bool _hasLine;
  private bool _wasUsed;

  string invalidText; /// Input that caused `invalidValue`

  /// Params: readsLines = every value is a whole line
  this(bool delegate(out string line) @safe nextLine, bool readsLines) {
    _nextLine = nextLine;
    _readsLines = readsLines;
  }

  ReadStatus read(DataType type, out Value value) {
    if (_readsLines) {
      _wasUsed = true;
      return _nextLine(value.text) ? ReadStatus.success : ReadStatus.endOfFile;
    }
    string word;
    bool isQuoted;
    const status = readWord(word, isQuoted);
    if (status != ReadStatus.success) {
      return status;
    }
    if (type == DataType.text) {
      value.text = word;
      return ReadStatus.success;
    }
    if (!isQuoted && convert(word, type, value)) {
      return ReadStatus.success;
    }
    invalidText = word;
    return ReadStatus.invalidValue;
  }

  /// The rest of the current line is skipped. Without any items, a whole line is skipped.
  ReadStatus finish() {
    string ignored;
    return _wasUsed || _nextLine(ignored) ? ReadStatus.success : ReadStatus.endOfFile;
  }

  private void skipBlanks() {
    while (_line.length && _line[0].among(' ', '\t', '\r')) {
      _line = _line[1 .. $];
    }
  }

  private ReadStatus readWord(out string word, out bool isQuoted) {
    _wasUsed = true;
    while (true) {
      if (!_hasLine && !_nextLine(_line)) {
        return ReadStatus.endOfFile;
      }
      _hasLine = true;
      skipBlanks();
      if (_line.length) {
        break;
      }
      _hasLine = false;
    }

    if (_line[0] == '"' || _line[0] == '\'') {
      isQuoted = true;
      if (!readQuoted(word)) {
        return ReadStatus.invalidValue;
      }
    } else {
      size_t end;
      while (end < _line.length && !_line[end].among(' ', '\t', '\r', ',')) {
        end++;
      }
      word = _line[0 .. end];
      _line = _line[end .. $];
    }
    skipBlanks();
    if (_line.length && _line[0] == ',') {
      _line = _line[1 .. $];
    }
    return ReadStatus.success;
  }

  private bool readQuoted(ref string word) {
    const quote = _line[0];
    const all = _line;
    _line = _line[1 .. $];
    while (true) {
      size_t end;
      while (end < _line.length && _line[end] != quote) {
        end++;
      }
      word ~= _line[0 .. end];
      if (end == _line.length) {
        invalidText = all;
        return false;
      }
      _line = _line[end + 1 .. $];
      if (_line.length == 0 || _line[0] != quote) {
        return true;
      }
      word ~= quote;
      _line = _line[1 .. $];
    }
  }

  private static bool convert(string word, DataType type, ref Value value) {
    switch (type) {
      case DataType.integer:
        long number;
        const isValid = parseInteger(word, number);
        value = Value.of(number);
        return isValid;
      case DataType.real_:
        double number;
        const isValid = parseReal(word, number);
        value = Value.of(number);
        return isValid;
      default:
        const start = word.length > 1 && word[0] == '.' ? 1 : 0;
        const letter = word.length ? toLower(word[start]) : '\0';
        value = Value.of(letter == 't');
        return letter == 't' || letter == 'f';
    }
  }
}

unittest {
  auto lines = ["1, 2.5 'a b'", "", ".true. x"];
  bool next(out string line) {
    if (lines.length == 0) {
      return false;
    }
    line = lines[0];
    lines = lines[1 .. $];
    return true;
  }

  auto reader = InputReader(&next, false);
  Value value;
  assert(reader.read(DataType.integer, value) == ReadStatus.success && value.integer == 1);
  assert(reader.read(DataType.real_, value) == ReadStatus.success && value.real_ == 2.5);
  assert(reader.read(DataType.text, value) == ReadStatus.success && value.text == "a b");
  assert(reader.read(DataType.logical, value) == ReadStatus.success && value.integer == 1);
  assert(reader.read(DataType.integer, value) == ReadStatus.invalidValue && reader.invalidText == "x");
  assert(reader.read(DataType.integer, value) == ReadStatus.endOfFile);
}
