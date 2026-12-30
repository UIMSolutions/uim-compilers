module uim.compilers.python.domain.services.fields;

@safe:

/// Replacement field of an f-string. The offsets refer to the scanned text.
struct Field {
  size_t start;      /// Behind the opening brace
  size_t expressionEnd;
  bool isDebug;      /// `{x=}`
  size_t debugEnd;   /// Behind the `=` and following spaces
  char conversion = 0;
  bool hasFormat;
  size_t formatStart;
  size_t formatEnd;
  size_t end;        /// Behind the closing brace
}

private enum maxNesting = 20;
private enum unterminated = "Missing closing quote";

/// Find the end of a replacement field that starts at `start`. Returns null or an error message.
string scanField(string text, size_t start, out Field field, int nesting = 0) {
  if (nesting > maxNesting) {
    return "The f-string is nested too deeply";
  }
  field.start = start;
  size_t position = start;
  int brackets;
  while (true) {
    if (position >= text.length) {
      return "Missing '}' in the f-string";
    }
    const c = text[position];
    const next = position + 1 < text.length ? text[position + 1] : '\0';
    if (c == '"' || c == '\'') {
      if (auto error = skipQuoted(text, position, isFormatPrefix(text, start, position), nesting + 1)) {
        // The quote was probably meant to end the f-string
        return error == unterminated ? "Missing '}' or closing quote in the f-string" : error;
      }
      continue;
    }
    if (c == '(' || c == '[' || c == '{') {
      brackets++;
    } else if (brackets > 0 && (c == ')' || c == ']' || c == '}')) {
      brackets--;
    } else if (brackets == 0) {
      if (c == '}' || c == ':' || (c == '!' && next != '=')) {
        break;
      }
      const previous = position > start ? text[position - 1] : '\0';
      if (c == '=' && next != '=' && previous != '=' && previous != '!' && previous != '<' && previous != '>') {
        break;
      }
    }
    position++;
  }

  field.expressionEnd = position;
  if (text[position] == '=') {
    field.isDebug = true;
    position++;
    while (position < text.length && text[position] == ' ') {
      position++;
    }
    field.debugEnd = position;
  }
  if (position < text.length && text[position] == '!') {
    position++;
    if (position >= text.length || (text[position] != 'r' && text[position] != 's' && text[position] != 'a')) {
      return "Expected 'r', 's' or 'a' after '!' in the f-string";
    }
    field.conversion = text[position++];
  }
  if (position < text.length && text[position] == ':') {
    field.hasFormat = true;
    field.formatStart = ++position;
    while (position < text.length && text[position] != '}') {
      if (text[position] == '{') {
        Field inner;
        if (auto error = scanField(text, position + 1, inner, nesting + 1)) {
          return error;
        }
        position = inner.end;
      } else {
        position++;
      }
    }
    field.formatEnd = position;
  }
  if (position >= text.length || text[position] != '}') {
    return "Missing '}' in the f-string";
  }
  field.end = position + 1;
  return null;
}

/**
 * Move behind the string literal at `position`.
 *
 * Params:
 *   isFormat = the literal is an f-string, whose fields may contain further quotes
 *
 * Returns: null or an error message
 */
string skipQuoted(string text, ref size_t position, bool isFormat, int nesting = 0) {
  const quote = text[position];
  const isTriple = position + 2 < text.length && text[position + 1] == quote && text[position + 2] == quote;
  position += isTriple ? 3 : 1;
  while (position < text.length) {
    const c = text[position];
    if (c == '\\') {
      position += 2;
    } else if (c == quote && !isTriple) {
      position++;
      return null;
    } else if (c == quote && position + 2 < text.length && text[position + 1] == quote && text[position + 2] == quote) {
      position += 3;
      return null;
    } else if (c == '\n' && !isTriple) {
      return unterminated;
    } else if (isFormat && c == '{') {
      if (position + 1 < text.length && text[position + 1] == '{') {
        position += 2;
        continue;
      }
      Field field;
      if (auto error = scanField(text, position + 1, field, nesting + 1)) {
        return error;
      }
      position = field.end;
    } else {
      position++;
    }
  }
  return unterminated;
}

/// Do the letters before a quote make it an f-string?
private bool isFormatPrefix(string text, size_t start, size_t quote) pure nothrow @nogc {
  size_t position = quote;
  bool result;
  while (position > start && quote - position < 2) {
    const c = text[position - 1] | 0x20;
    if (c != 'f' && c != 'r') {
      break;
    }
    result = result || c == 'f';
    position--;
  }
  return result;
}

unittest {
  Field field;
  const text = `d["}"]!r:>{w}}`;
  assert(scanField(text, 0, field) is null);
  assert(text[0 .. field.expressionEnd] == `d["}"]` && field.conversion == 'r');
  assert(text[field.formatStart .. field.formatEnd] == ">{w}" && field.end == text.length);
  assert(scanField("a", 0, field) !is null);
}
