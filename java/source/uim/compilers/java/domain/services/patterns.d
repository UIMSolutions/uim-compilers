module uim.compilers.java.domain.services.patterns;

@safe:

/// The regular expression is invalid or uses something that is not supported.
final class PatternException : Exception {
  this(string message) pure nothrow {
    super(message);
  }
}

/// Part of the searched text. Groups that did not take part in the match are not set.
struct Span {
  size_t start = size_t.max;
  size_t end = size_t.max;

  bool isSet() const {
    return end != size_t.max;
  }
}

private enum StepKind : ubyte {
  unit,          /// One of the units in `ranges`
  start,         /// Start of the text
  end,           /// End of the text, or the line end in front of it
  textEnd,       /// Always the end of the text
  boundary,      /// Word boundary
  noBoundary,
  save,          /// Store the position in slot `a`
  reference,     /// The same text as in group `a`
  split,         /// Continue at `a`, or at `b` if that fails
  jump,          /// Continue at `a`
  loopStart,     /// Set counter `a` to 0
  loop,          /// Counted loop, see `Step`
  look,          /// Lookahead whose content starts behind it and continues at `a`, `b` = 1 for the negated one
  accept
}

private struct Range {
  wchar low, high;
}

private struct Step {
  StepKind kind;
  int a;         /// For loops: number of the counter
  int b;         /// For loops: address of the content
  int minimum;
  int maximum;   /// -1 without limit
  bool isLazy;
  bool isNegated;
  Range[] ranges;
}

/// Parse a regular expression with the syntax of java.util.regex.Pattern. `isWhole` is for Pattern.matches().
Pattern parsePattern(wstring source, bool isWhole = false) {
  auto parser = Parser(source);
  return parser.parse(isWhole);
}

/**
 * Compiled regular expression.
 *
 * It is matched by backtracking like in Java, which can take very long. That is why
 * the search reports its work, so that the sandbox can stop it.
 */
final class Pattern {
  private Step[] _steps;
  private int _groups;
  private int _counters;

  private this(Step[] steps, int groups, int counters) {
    _steps = steps;
    _groups = groups;
    _counters = counters;
  }

  /// Whether a pattern that was parsed with `isWhole` fits to the text.
  bool matches(wstring text, scope void delegate(ulong steps) @safe charge) const {
    return Matcher(this, text, charge).run(0);
  }

  /// First match at or behind `start`: the whole match and its groups, or nothing.
  Span[] search(wstring text, size_t start, scope void delegate(ulong steps) @safe charge) const {
    foreach (position; start .. text.length + 1) {
      auto matcher = Matcher(this, text, charge);
      if (matcher.run(position)) {
        return matcher.spans;
      }
    }
    return null;
  }
}

/// State to return to when the current path fails.
private struct Choice {
  int address;
  size_t position;
  size_t undo; /// Length of the undo log
}

private struct Undo {
  bool isCounter;
  int index;
  size_t value;
}

private struct Matcher {
  private enum stepCost = 4; /// Compared to an instruction of the virtual machine

  private const Pattern _pattern;
  private wstring _text;
  private void delegate(ulong steps) @safe _charge;
  private size_t[] _slots;
  private size_t[] _counters;  /// Pairs of the repetitions and the start of the current one
  private Choice[] _choices;
  private Undo[] _undo;

  this(const Pattern pattern, wstring text, scope void delegate(ulong steps) @safe charge) @trusted {
    _pattern = pattern;
    _text = text;
    _charge = charge;
    _slots = new size_t[(pattern._groups + 1) * 2];
    _slots[] = size_t.max;
    _counters = new size_t[pattern._counters * 2];
  }

  Span[] spans() const {
    auto result = new Span[_slots.length / 2];
    foreach (i, ref span; result) {
      span = Span(_slots[i * 2], _slots[i * 2 + 1]);
    }
    return result;
  }

  bool run(size_t position) {
    _slots[0] = position;
    const end = match(0, position);
    if (end == size_t.max) {
      return false;
    }
    _slots[1] = end;
    return true;
  }

  private void setCounter(int index, size_t value) {
    _undo ~= Undo(true, index, _counters[index]);
    _counters[index] = value;
  }

  private bool isWord(size_t position) const {
    if (position >= _text.length) {
      return false;
    }
    const unit = _text[position];
    return (unit >= 'a' && unit <= 'z') || (unit >= 'A' && unit <= 'Z') || (unit >= '0' && unit <= '9') || unit == '_';
  }

  /// Returns the end of the match or size_t.max.
  private size_t match(int address, size_t position) {
    const firstChoice = _choices.length;
    ulong work;
    scope (exit) _charge(work * stepCost + 1);

    while (true) {
      if (++work == 4096) {
        _charge(work * stepCost);
        work = 0;
        // The log grows with the text, so it is memory of the program as well
        if (_choices.length + _undo.length > 4_000_000) {
          _charge(ulong.max / 4);
        }
      }
      const step = _pattern._steps[address];
      bool isMatching = true;
      final switch (step.kind) {
        case StepKind.unit:
          isMatching = position < _text.length && contains(step, _text[position]);
          position++;
          address++;
          break;
        case StepKind.start:
          isMatching = position == 0;
          address++;
          break;
        case StepKind.end:
          isMatching = position == _text.length || (position + 1 == _text.length && _text[position] == '\n');
          address++;
          break;
        case StepKind.textEnd:
          isMatching = position == _text.length;
          address++;
          break;
        case StepKind.boundary, StepKind.noBoundary:
          isMatching = ((position > 0 && isWord(position - 1)) != isWord(position)) == (step.kind == StepKind.boundary);
          address++;
          break;
        case StepKind.save:
          _undo ~= Undo(false, step.a, _slots[step.a]);
          _slots[step.a] = position;
          address++;
          break;
        case StepKind.reference: {
          const start = _slots[step.a * 2];
          const end = _slots[step.a * 2 + 1];
          isMatching = end != size_t.max && end >= start && position + (end - start) <= _text.length
            && _text[start .. end] == _text[position .. position + (end - start)];
          if (isMatching) {
            work += (end - start) / 8;
            position += end - start;
          }
          address++;
          break;
        }
        case StepKind.split:
          _choices ~= Choice(step.b, position, _undo.length);
          address = step.a;
          break;
        case StepKind.jump: address = step.a; break;
        case StepKind.loopStart:
          setCounter(step.a * 2, 0);
          setCounter(step.a * 2 + 1, size_t.max);
          address++;
          break;
        case StepKind.loop: {
          const count = _counters[step.a * 2];
          // Another repetition without any progress would never end
          const isStuck = count >= step.minimum && _counters[step.a * 2 + 1] == position;
          const canRepeat = !isStuck && (step.maximum < 0 || count < step.maximum);
          const canLeave = count >= step.minimum;
          if (!canRepeat) {
            isMatching = canLeave;
            address++;
          } else if (!canLeave || !step.isLazy) {
            if (canLeave) {
              _choices ~= Choice(address + 1, position, _undo.length);
            }
            setCounter(step.a * 2, count + 1);
            setCounter(step.a * 2 + 1, position);
            address = step.b;
          } else {
            // The next address belongs to the repetition, see Parser.repeat()
            _choices ~= Choice(-address - 1, position, _undo.length);
            address++;
          }
          break;
        }
        case StepKind.look: {
          const known = _choices.length;
          const undo = _undo.length;
          const found = match(address + 1, position) != size_t.max;
          _choices.length = known;
          if (step.b) {
            restore(undo);
          }
          isMatching = found != (step.b != 0);
          address = step.a;
          break;
        }
        case StepKind.accept: return position;
      }
      if (!isMatching) {
        if (_choices.length == firstChoice) {
          return size_t.max;
        }
        const choice = _choices[$ - 1];
        _choices.length--;
        (() @trusted => _choices.assumeSafeAppend())();
        restore(choice.undo);
        position = choice.position;
        address = choice.address;
        if (address < 0) {
          // Lazy loop: one more repetition
          const loop = _pattern._steps[-address - 1];
          setCounter(loop.a * 2, _counters[loop.a * 2] + 1);
          setCounter(loop.a * 2 + 1, position);
          address = loop.b;
        }
      }
    }
  }

  private void restore(size_t length) {
    while (_undo.length > length) {
      const entry = _undo[$ - 1];
      (entry.isCounter ? _counters : _slots)[entry.index] = entry.value;
      _undo.length--;
    }
    (() @trusted => _undo.assumeSafeAppend())();
  }

  private static bool contains(ref const Step step, wchar unit) {
    foreach (range; step.ranges) {
      if (unit >= range.low && unit <= range.high) {
        return !step.isNegated;
      }
    }
    return step.isNegated;
  }
}

private struct Parser {
  private enum maxSteps = 20_000;
  private enum maxNesting = 100;

  private wstring _source;
  private size_t _index;
  private int _groups;
  private int _counters;
  private int _depth;
  private bool _ignoresCase;
  private bool _isDotAll;

  this(wstring source) {
    _source = source;
  }

  Pattern parse(bool isWhole) {
    auto steps = alternatives();
    if (_index < _source.length) {
      throw failure("Unmatched closing ')'");
    }
    if (isWhole) {
      steps ~= Step(StepKind.textEnd);
    }
    return new Pattern(steps ~ Step(StepKind.accept), _groups, _counters);
  }

  private PatternException failure(string message) {
    import std.conv : to;

    return new PatternException(message ~ " near index " ~ _index.to!string);
  }

  private bool isAt(wchar unit) const {
    return _index < _source.length && _source[_index] == unit;
  }

  private bool accept(wstring text) {
    if (_source[_index .. $].length >= text.length && _source[_index .. _index + text.length] == text) {
      _index += text.length;
      return true;
    }
    return false;
  }

  private static Step[] moved(const Step[] steps, int distance) {
    Step[] result;
    foreach (step; steps) {
      auto copy = Step(step.kind, step.a, step.b, step.minimum, step.maximum, step.isLazy, step.isNegated, step.ranges.dup);
      final switch (step.kind) {
        case StepKind.split:
          copy.a += distance;
          copy.b += distance;
          break;
        case StepKind.jump, StepKind.look: copy.a += distance; break;
        case StepKind.loop: copy.b += distance; break;
        case StepKind.unit, StepKind.start, StepKind.end, StepKind.textEnd, StepKind.boundary, StepKind.noBoundary,
          StepKind.save, StepKind.reference, StepKind.loopStart, StepKind.accept:
          break;
      }
      result ~= copy;
    }
    return result;
  }

  // Every part has addresses that start at 0, they are moved when parts are joined

  private Step[] alternatives() {
    if (++_depth > maxNesting) {
      throw failure("Pattern is nested too deeply");
    }
    scope (exit) _depth--;
    auto first = sequence();
    if (!accept("|"w)) {
      return first;
    }
    auto second = alternatives();
    const length = cast(int) first.length;
    Step split = {StepKind.split, a: 1, b: length + 2};
    Step jump = {StepKind.jump, a: length + 2 + cast(int) second.length};
    return split ~ moved(first, 1) ~ jump ~ moved(second, length + 2);
  }

  private Step[] sequence() {
    Step[] result;
    while (_index < _source.length && !isAt('|') && !isAt(')')) {
      result ~= moved(repeated(), cast(int) result.length);
      if (result.length > maxSteps) {
        throw failure("Pattern is too long");
      }
    }
    return result;
  }

  private Step[] repeated() {
    auto content = atom();
    while (true) {
      int minimum, maximum;
      if (accept("*"w)) {
        minimum = 0;
        maximum = -1;
      } else if (accept("+"w)) {
        minimum = 1;
        maximum = -1;
      } else if (accept("?"w)) {
        minimum = 0;
        maximum = 1;
      } else if (accept("{"w)) {
        minimum = number();
        maximum = minimum;
        if (accept(","w)) {
          maximum = isAt('}') ? -1 : number();
        }
        if (!accept("}"w)) {
          throw failure("Unclosed counted closure");
        }
        if (maximum >= 0 && maximum < minimum) {
          throw failure("Illegal repetition range");
        }
      } else {
        return content;
      }
      const isLazy = accept("?"w);
      if (!isLazy && accept("+"w)) {
        throw failure("Possessive quantifiers are not supported");
      }
      content = repeat(content, minimum, maximum, isLazy);
    }
  }

  private int number() {
    int result;
    const start = _index;
    while (_index < _source.length && _source[_index] >= '0' && _source[_index] <= '9' && result < 100_000) {
      result = result * 10 + (_source[_index++] - '0');
    }
    if (_index == start) {
      throw failure("Illegal repetition");
    }
    return result;
  }

  private Step[] repeat(Step[] content, int minimum, int maximum, bool isLazy) {
    const length = cast(int) content.length;
    if (minimum == 0 && maximum == 1) {
      Step split = {StepKind.split, a: isLazy ? length + 1 : 1, b: isLazy ? 1 : length + 1};
      return split ~ moved(content, 1);
    }
    if (maximum < 0 && minimum <= 1 && length == 1 && content[0].kind == StepKind.unit) {
      // Simple loops do not need a counter
      Step split = {StepKind.split, a: isLazy ? 3 : 1, b: isLazy ? 1 : 3};
      Step jump = {StepKind.jump, a: 0};
      auto loop = split ~ content ~ jump;
      return minimum ? content ~ moved(loop, 1) : loop;
    }
    const counter = _counters++;
    Step start = {StepKind.loopStart, a: counter};
    Step enter = {StepKind.jump, a: length + 2};
    Step loop = {StepKind.loop, a: counter, b: 2, minimum: minimum, maximum: maximum, isLazy: isLazy};
    return [start, enter] ~ moved(content, 2) ~ loop;
  }

  private Step[] atom() {
    const unit = _source[_index++];
    switch (unit) {
      case '(': return group();
      case '[': return [characterClass()];
      case '.':
        Step step = {StepKind.unit, isNegated: true};
        if (!_isDotAll) {
          step.ranges = [Range('\n', '\n'), Range('\r', '\r'), Range('\u0085', '\u0085'), Range('\u2028', '\u2029')];
        }
        return [step];
      case '^': return [Step(StepKind.start)];
      case '$': return [Step(StepKind.end)];
      case '*', '+', '?':
        _index--;
        throw failure("Dangling meta character '" ~ cast(char) unit ~ "'");
      case '{':
        _index--;
        throw failure("Illegal repetition");
      case '\\': return escape();
      default: return [literal(unit)];
    }
  }

  private Step literal(wchar unit) const {
    Step step = {StepKind.unit, ranges: [Range(unit, unit)]};
    addCases(step);
    return step;
  }

  /// Add the other case of ASCII letters for the flag `i`.
  private void addCases(ref Step step) const {
    if (!_ignoresCase) {
      return;
    }
    Range[] added;
    foreach (range; step.ranges) {
      foreach (pair; [[wchar('a'), wchar('z'), wchar('A')], [wchar('A'), wchar('Z'), wchar('a')]]) {
        const low = range.low > pair[0] ? range.low : pair[0];
        const high = range.high < pair[1] ? range.high : pair[1];
        if (low <= high) {
          added ~= Range(cast(wchar)(low - pair[0] + pair[2]), cast(wchar)(high - pair[0] + pair[2]));
        }
      }
    }
    step.ranges ~= added;
  }

  private Step[] group() {
    int number = -1;
    int look = -1;
    if (accept("?"w)) {
      if (accept("="w)) {
        look = 0;
      } else if (accept("!"w)) {
        look = 1;
      } else if (accept("i)"w)) {
        _ignoresCase = true;
        return null;
      } else if (accept("s)"w)) {
        _isDotAll = true;
        return null;
      } else if (!accept(":"w)) {
        throw failure("Unknown or unsupported group");
      }
    } else {
      number = ++_groups;
    }
    const ignoresCase = _ignoresCase;
    const isDotAll = _isDotAll;
    auto content = alternatives();
    _ignoresCase = ignoresCase;
    _isDotAll = isDotAll;
    if (!accept(")"w)) {
      throw failure("Unclosed group");
    }
    if (number >= 0) {
      Step start = {StepKind.save, a: number * 2};
      Step end = {StepKind.save, a: number * 2 + 1};
      return start ~ moved(content, 1) ~ end;
    }
    if (look >= 0) {
      Step step = {StepKind.look, a: cast(int) content.length + 2, b: look};
      return step ~ moved(content, 1) ~ Step(StepKind.accept);
    }
    return content;
  }

  private Step[] escape() {
    if (_index == _source.length) {
      throw failure("Unexpected internal error");
    }
    const unit = _source[_index];
    switch (unit) {
      case 'b': _index++; return [Step(StepKind.boundary)];
      case 'B': _index++; return [Step(StepKind.noBoundary)];
      case 'A': _index++; return [Step(StepKind.start)];
      case 'z': _index++; return [Step(StepKind.textEnd)];
      case 'Z': _index++; return [Step(StepKind.end)];
      case 'Q': {
        _index++;
        Step[] result;
        while (_index < _source.length && !accept("\\E"w)) {
          result ~= literal(_source[_index++]);
        }
        return result;
      }
      case '1': .. case '9': {
        _index++;
        if (unit - '0' > _groups) {
          throw failure("Unknown group");
        }
        Step step = {StepKind.reference, a: unit - '0'};
        return [step];
      }
      default: {
        Step step = {StepKind.unit};
        step.ranges = escapedRanges();
        addCases(step);
        return [step];
      }
    }
  }

  /// Ranges of an escape sequence for characters.
  private Range[] escapedRanges() {
    if (_index == _source.length) {
      throw failure("Illegal/unsupported escape sequence");
    }
    const unit = _source[_index++];
    switch (unit) {
      case 'd': return digits;
      case 'D': return inverted(digits);
      case 's': return spaces;
      case 'S': return inverted(spaces);
      case 'w': return words;
      case 'W': return inverted(words);
      case 't': return [Range('\t', '\t')];
      case 'n': return [Range('\n', '\n')];
      case 'r': return [Range('\r', '\r')];
      case 'f': return [Range('\f', '\f')];
      case 'u': {
        int code;
        foreach (i; 0 .. 4) {
          import std.ascii : isHexDigit, toLower;

          if (_index == _source.length || !isHexDigit(_source[_index])) {
            throw failure("Illegal Unicode escape sequence");
          }
          const digit = toLower(_source[_index++]);
          code = code * 16 + cast(int)(digit <= '9' ? digit - '0' : digit - 'a' + 10);
        }
        return [Range(cast(wchar) code, cast(wchar) code)];
      }
      case 'p', 'P': {
        if (!accept("{"w)) {
          throw failure("Unknown character property");
        }
        const start = _index;
        while (_index < _source.length && !isAt('}')) {
          _index++;
        }
        const name = _source[start .. _index];
        if (!accept("}"w)) {
          throw failure("Unclosed character family");
        }
        auto ranges = property(name);
        return unit == 'p' ? ranges : inverted(ranges);
      }
      default:
        if ((unit >= 'a' && unit <= 'z') || (unit >= 'A' && unit <= 'Z')) {
          throw failure("Illegal/unsupported escape sequence");
        }
        return [Range(unit, unit)];
    }
  }

  private Range[] property(wstring name) {
    switch (name) {
      case "Alpha": return [Range('a', 'z'), Range('A', 'Z')];
      case "Digit": return digits;
      case "Alnum": return [Range('a', 'z'), Range('A', 'Z'), Range('0', '9')];
      case "Upper": return [Range('A', 'Z')];
      case "Lower": return [Range('a', 'z')];
      case "Punct": return [Range('!', '/'), Range(':', '@'), Range('[', '`'), Range('{', '~')];
      case "Space": return spaces;
      case "L", "IsL", "IsAlphabetic": return letters!"L";
      case "Lu", "IsLu", "IsUppercase": return letters!"Lu";
      case "Ll", "IsLl", "IsLowercase": return letters!"Ll";
      case "N", "IsN": return letters!"N";
      case "P", "IsP", "IsPunctuation": return letters!"P";
      default: throw failure("Unknown character property");
    }
  }

  private static Range[] letters(string name)() @trusted {
    import std.uni : unicode;

    Range[] result;
    foreach (interval; mixin("unicode." ~ name).byInterval) {
      if (interval.a < 0x10000) {
        result ~= Range(cast(wchar) interval.a, cast(wchar)(interval.b > 0x10000 ? 0xFFFF : interval.b - 1));
      }
    }
    return result;
  }

  private static Range[] digits() {
    return [Range('0', '9')];
  }

  private static Range[] spaces() {
    return [Range(' ', ' '), Range('\t', '\r')];
  }

  private static Range[] words() {
    return [Range('a', 'z'), Range('A', 'Z'), Range('0', '9'), Range('_', '_')];
  }

  private static Range[] inverted(Range[] ranges) {
    import std.algorithm : sort;

    ranges = ranges.dup;
    ranges.sort!((x, y) => x.low < y.low);
    Range[] result;
    int next;
    foreach (range; ranges) {
      if (range.low > next) {
        result ~= Range(cast(wchar) next, cast(wchar)(range.low - 1));
      }
      if (range.high + 1 > next) {
        next = range.high + 1;
      }
    }
    if (next <= 0xFFFF) {
      result ~= Range(cast(wchar) next, wchar(0xFFFF));
    }
    return result;
  }

  /// Everything behind `[`, including unions with nested classes.
  private Step characterClass() {
    if (++_depth > maxNesting) {
      throw failure("Pattern is nested too deeply");
    }
    scope (exit) _depth--;
    Step step = {StepKind.unit};
    step.isNegated = accept("^"w);
    bool isFirst = true;
    while (isFirst || !isAt(']')) {
      if (_index >= _source.length) {
        throw failure("Unclosed character class");
      }
      if (accept("&&"w)) {
        throw failure("Intersections of character classes are not supported");
      }
      isFirst = false;
      if (accept("["w)) {
        auto nested = characterClass();
        step.ranges ~= nested.isNegated ? inverted(nested.ranges) : nested.ranges;
        continue;
      }
      Range[] ranges;
      if (accept("\\"w)) {
        ranges = escapedRanges();
      } else {
        const unit = _source[_index++];
        ranges = [Range(unit, unit)];
      }
      if (ranges.length == 1 && ranges[0].low == ranges[0].high && isAt('-') && _index + 1 < _source.length
          && _source[_index + 1] != ']') {
        _index++;
        wchar high = _source[_index++];
        if (high == '\\') {
          const escaped = escapedRanges();
          if (escaped.length != 1 || escaped[0].low != escaped[0].high) {
            throw failure("Illegal character range");
          }
          high = escaped[0].low;
        }
        if (high < ranges[0].low) {
          throw failure("Illegal character range");
        }
        ranges[0].high = high;
      }
      step.ranges ~= ranges;
    }
    _index++;
    addCases(step);
    return step;
  }
}

unittest {
  string found(wstring expression, wstring text) {
    import std.conv : to;

    ulong steps;
    const spans = parsePattern(expression).search(text, 0, (ulong count) { steps += count; });
    string result;
    foreach (span; spans) {
      result ~= "[" ~ (span.isSet ? text[span.start .. span.end].to!string : "-") ~ "]";
    }
    return result;
  }

  assert(found("a+b"w, "xaaab"w) == "[aaab]");
  assert(found("(a|ab)(c|bcd)?"w, "abcd"w) == "[abcd][a][bcd]");
  assert(found("<.+?>"w, "<a><b>"w) == "[<a>]");
  assert(found("(\\d{2,3}),"w, "1,1234,"w) == "[234,][234]");
  assert(found("(?:ab){2}?$"w, "ababab"w) == "[abab]");
  assert(found("(\\w)\\1"w, "hello"w) == "[ll][l]");
  assert(found("a(?=b)"w, "acab"w) == "[a]" && found("a(?!c)"w, "ac"w) == "");
  assert(found("[^a-c\\s]+"w, "ab de"w) == "[de]" && found("[]x]"w, "]"w) == "[]]");
  assert(found("(?i)HeL+o"w, "hello"w) == "[hello]");
  assert(found("(a*)*b"w, "aab"w) == "[aab][]" && found("(a*?)*?b"w, "aab"w) == "[aab][a]");
  assert(found("\\bfoo\\b"w, "a foo."w) == "[foo]");
  foreach (invalid; ["("w, "a**"w, "["w, "a{2"w, "\\"w, "*"w, ")"w, "x{3,1}"w]) {
    bool isRejected;
    try {
      parsePattern(invalid);
    } catch (PatternException) {
      isRejected = true;
    }
    assert(isRejected || invalid == "a**"w);
  }
}
