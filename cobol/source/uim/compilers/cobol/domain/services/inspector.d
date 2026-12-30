module uim.compilers.cobol.domain.services.inspector;

import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.services.texts;

@safe:

/// Phrase of an INSPECT statement with its evaluated operands.
struct InspectRule {
  InspectKind kind;
  const(dchar)[] pattern;     /// Not used for CHARACTERS
  const(dchar)[] replacement; /// As long as the pattern, or a single character that is repeated
  bool hasMark;
  bool isAfter;
  const(dchar)[] mark;
}

/// Part of a text that BEFORE or AFTER selects.
private struct Range {
  size_t start;
  size_t end;
}

private Range rangeOf(const(dchar)[] text, bool isAfter, const(dchar)[] mark) pure nothrow @nogc {
  if (mark.length > 0) {
    for (size_t i = 0; i + mark.length <= text.length; i++) {
      if (text[i .. $].startsWithText(mark)) {
        return isAfter ? Range(i + mark.length, text.length) : Range(0, i);
      }
    }
  }
  return isAfter ? Range(text.length, text.length) : Range(0, text.length);
}

/// Find all matches. At every position, the first matching rule wins.
private void scan(const(dchar)[] text, const InspectRule[] rules,
  scope void delegate(size_t rule, size_t position, size_t length) @safe pure nothrow onMatch) pure nothrow {
  auto ranges = new Range[rules.length];
  auto isDone = new bool[rules.length]; // LEADING was interrupted, or FIRST was found
  foreach (i, rule; rules) {
    ranges[i] = rule.hasMark ? rangeOf(text, rule.isAfter, rule.mark) : Range(0, text.length);
  }
  size_t position;
  while (position < text.length) {
    size_t step = 1;
    bool isMatched;
    foreach (i, rule; rules) {
      const range = ranges[i];
      if (isDone[i] || position < range.start || position >= range.end) {
        continue;
      }
      const length = rule.kind == InspectKind.characters ? 1 : rule.pattern.length;
      const matches = length > 0 && position + length <= range.end
        && (rule.kind == InspectKind.characters || text[position .. $].startsWithText(rule.pattern));
      if (matches && !isMatched) {
        isMatched = true;
        step = length;
        onMatch(i, position, length);
        isDone[i] = rule.kind == InspectKind.first;
      } else if (!matches && rule.kind == InspectKind.leading) {
        isDone[i] = true;
      }
    }
    position += step;
  }
}

/// Number of matches of every rule.
long[] tally(const(dchar)[] text, const InspectRule[] rules) pure nothrow {
  auto counts = new long[rules.length];
  scan(text, rules, (rule, position, length) { counts[rule]++; });
  return counts;
}

void replaceAll(dchar[] text, const InspectRule[] rules) pure nothrow {
  // The rules see the original text
  scan(text.idup, rules, (rule, position, length) {
    const replacement = rules[rule].replacement;
    foreach (i; 0 .. length) {
      text[position + i] = replacement[replacement.length == length ? i : 0];
    }
  });
}

/// Replace single characters. `to` is as long as `from`, or a single character that is repeated.
void convertAll(dchar[] text, const(dchar)[] from, const(dchar)[] to, bool hasMark, bool isAfter,
  const(dchar)[] mark) pure nothrow @nogc {
  const range = hasMark ? rangeOf(text, isAfter, mark) : Range(0, text.length);
  foreach (ref c; text[range.start .. range.end]) {
    foreach (i, candidate; from) {
      if (c == candidate) {
        c = to[to.length == from.length ? i : 0];
        break;
      }
    }
  }
}

unittest {
  alias Rule = InspectRule;
  alias Kind = InspectKind;
  assert(tally("aabxa"d, [Rule(Kind.all, "a"d), Rule(Kind.characters)]) == [3, 2]);
  assert(tally("aabxa"d, [Rule(Kind.leading, "a"d)]) == [2]);
  assert(tally("aaaa"d, [Rule(Kind.all, "aa"d)]) == [2]);
  assert(tally("ab.cd"d, [Rule(Kind.characters, null, null, true, false, "."d)]) == [2]);
  assert(tally("ab.cd"d, [Rule(Kind.characters, null, null, true, true, "."d)]) == [2]);
  assert(tally("abcd"d, [Rule(Kind.characters, null, null, true, true, "."d)]) == [0]);

  dstring replaced(dstring text, Rule[] rules) {
    auto copy = text.dup;
    replaceAll(copy, rules);
    return copy.idup;
  }

  assert(replaced("aabaa", [Rule(Kind.leading, "a"d, "x"d)]) == "xxbaa");
  assert(replaced("abab", [Rule(Kind.first, "ab"d, "xy"d)]) == "xyab");
  assert(replaced("abc", [Rule(Kind.all, "a"d, "b"d), Rule(Kind.all, "b"d, "c"d)]) == "bcc");
  auto text = "hello"d.dup;
  convertAll(text, "elo"d, "ELO"d, false, false, null);
  assert(text == "hELLO"d);
}
