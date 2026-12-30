module uim.compilers.python.domain.services.methods;

import std.algorithm : max, min;
import std.array : appender;
import std.conv : to;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.formatting;
import uim.compilers.python.domain.services.iterators;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.texts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Method of a built-in type, or null
NativeFunction methodOf(ValueKind kind, string name) {
  switch (kind) with (ValueKind) {
    case text: return textMethod(name);
    case list: return listMethod(name);
    case tuple: return name == "index" || name == "count" ? listMethod(name) : null;
    case dictionary: return dictionaryMethod(name);
    case set: return setMethod(name);
    case frozenSet: return isChangingMethod(name) ? null : setMethod(name);
    case iterator: return iteratorMethod(name);
    case range: return name == "index" || name == "count" ? rangeMethod(name) : null;
    case boolean, integer, bigInteger, floating: return numberMethod(kind, name);
    case property: return propertyMethod(name);
    default: return null;
  }
}

// Strings

private string textOf(Value value, string purpose) {
  if (!value.isText) {
    throw typeError(purpose ~ " must be str, not " ~ typeName(value));
  }
  return value.as!TextObject.text;
}

private NativeFunction textMethod(string name) {
  switch (name) {
    case "upper": return mapText!toUpperText;
    case "lower", "casefold": return mapText!toLowerText;
    case "title": return mapText!toTitle;
    case "capitalize": return mapText!capitalize;
    case "swapcase": return mapText!swapCase;
    case "strip": return &strip!(true, true);
    case "lstrip": return &strip!(true, false);
    case "rstrip": return &strip!(false, true);
    case "isdigit", "isdecimal": return testText!(text => allSymbols(text, &isDecimalDigit));
    case "isnumeric": return testText!(text => allSymbols(text, (symbol) { import std.uni : isNumber; return symbol.isNumber; }));
    case "isalpha": return testText!(text => allSymbols(text, &isLetter));
    case "isalnum": return testText!(text => allSymbols(text, &isLetterOrNumber));
    case "isspace": return testText!(text => allSymbols(text, &isSpace));
    case "isupper": return testText!(text => hasCase(text, true));
    case "islower": return testText!(text => hasCase(text, false));
    case "istitle": return testText!(text => text.length && text == toTitle(text) && toUpperText(text) != toLowerText(text));
    case "isascii": return testText!(text => text.length == countCodePoints(text));
    case "isidentifier": return testText!isIdentifier;
    case "find": return &searchText!(false, false);
    case "rfind": return &searchText!(true, false);
    case "index": return &searchText!(false, true);
    case "rindex": return &searchText!(true, true);
    case "count": return &countText;
    case "startswith": return &hasAffix!true;
    case "endswith": return &hasAffix!false;
    case "removeprefix": return &removeAffix!true;
    case "removesuffix": return &removeAffix!false;
    case "replace": return &replaceText;
    case "split": return &splitText!false;
    case "rsplit": return &splitText!true;
    case "splitlines": return &splitTextLines;
    case "partition": return &partition!false;
    case "rpartition": return &partition!true;
    case "join": return &joinTexts;
    case "center": return &alignMethod!'^';
    case "ljust": return &alignMethod!'<';
    case "rjust": return &alignMethod!'>';
    case "zfill": return &zeroFill;
    case "expandtabs": return &expandTabs;
    case "format": return (machine, a) => machine.text(machine.formatMethod(a.self.as!TextObject.text, a));
    default: return null;
  }
}

private string toUpperText(string text) {
  import std.uni : toUpper;

  return text.toUpper;
}

private string toLowerText(string text) {
  import std.uni : toLower;

  return text.toLower;
}

private string capitalize(string text) {
  import std.utf : stride;

  if (text.length == 0) {
    return text;
  }
  const first = stride(text, 0);
  return toUpperText(text[0 .. first]) ~ toLowerText(text[first .. $]);
}

private string swapCase(string text) {
  import std.uni : isUpper, toLower, toUpper;

  auto result = appender!string;
  foreach (dchar symbol; text) {
    result ~= symbol.isUpper ? symbol.toLower : symbol.toUpper;
  }
  return result.data;
}

private bool isIdentifier(string text) {
  import std.ascii : isDigit;

  return text.length && !text[0].isDigit && allSymbols(text, (symbol) => symbol == '_' || isLetterOrNumber(symbol));
}

private NativeFunction mapText(alias change)() {
  return (machine, a) {
    a.expect(0, 0);
    const text = a.self.as!TextObject.text;
    machine.charge(text.length / 8);
    return machine.text(change(text));
  };
}

private NativeFunction testText(alias test)() {
  return (machine, a) {
    a.expect(0, 0);
    const text = a.self.as!TextObject.text;
    machine.charge(text.length / 8);
    return Value(test(text));
  };
}

private Value strip(bool atStart, bool atEnd)(VirtualMachine machine, Arguments a) {
  a.expect(0, 1);
  const text = a.self.as!TextObject.text;
  const(dchar)[] symbols;
  if (!a.get(0).isNone) {
    symbols = textOf(a[0], "strip arg").to!dstring;
    if (symbols.length == 0) {
      return a.self;
    }
  }
  const result = stripText(text, symbols, atStart, atEnd);
  machine.charge((text.length - result.length) * (1 + symbols.length) / 8);
  return machine.text(result);
}

/// Part of a text selected by optional start and end arguments
private struct Section {
  string text;
  size_t start; /// Code points before the section
  bool isValid;
}

private Section sectionOf(VirtualMachine machine, TextObject text, Arguments a) {
  if (a.count <= 1) {
    return Section(text.text, 0, true);
  }
  const length = cast(long) text.length;
  const bounds = machine.resolve(new SliceObject(a.get(1), a.get(2), Value.none), length);
  const isBehind = a.get(1).isInteger && a.get(1).integer > length;
  return Section(text.slice(bounds.start, bounds.start + bounds.count), bounds.start, !isBehind);
}

private Value searchText(bool fromEnd, bool isRequired)(VirtualMachine machine, Arguments a) {
  a.expect(1, 3);
  const needle = textOf(a[0], a.name ~ "() argument");
  const section = machine.sectionOf(a.self.as!TextObject, a);
  machine.charge(section.text.length / 16);
  ptrdiff_t found = -1;
  if (section.isValid) {
    static if (fromEnd) {
      if (needle.length <= section.text.length) {
        import std.algorithm : reverse;

        // Search the reversed bytes, so that the first match is the last one
        static string mirror(string text) @trusted {
          auto bytes = cast(ubyte[]) text.dup;
          reverse(bytes);
          return cast(string) bytes;
        }
        const mirrored = findText(mirror(section.text), mirror(needle));
        found = mirrored < 0 ? -1 : section.text.length - needle.length - mirrored;
      }
    } else {
      found = findText(section.text, needle);
    }
  }
  if (found < 0) {
    if (isRequired) {
      throw valueError("substring not found");
    }
    return Value(-1L);
  }
  return Value(long(section.start + countCodePoints(section.text[0 .. found])));
}

private Value countText(VirtualMachine machine, Arguments a) {
  a.expect(1, 3);
  const needle = textOf(a[0], "count() argument");
  const section = machine.sectionOf(a.self.as!TextObject, a);
  machine.charge(section.text.length / 16);
  if (!section.isValid) {
    return Value(0L);
  }
  return Value(long(needle.length ? findAll(section.text, needle).length : countCodePoints(section.text) + 1));
}

private bool matches(bool atStart)(string text, string affix) {
  return affix.length <= text.length && (atStart ? text[0 .. affix.length] : text[$ - affix.length .. $]) == affix;
}

private Value hasAffix(bool atStart)(VirtualMachine machine, Arguments a) {
  a.expect(1, 3);
  const section = machine.sectionOf(a.self.as!TextObject, a);
  if (a[0].kind == ValueKind.tuple) {
    foreach (item; a[0].as!TupleObject.items) {
      machine.charge(1);
      if (section.isValid && matches!atStart(section.text, textOf(item, a.name ~ " item"))) {
        return Value(true);
      }
    }
    return Value(false);
  }
  const affix = textOf(a[0], a.name ~ " first arg");
  return Value(section.isValid && matches!atStart(section.text, affix));
}

private Value removeAffix(bool atStart)(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  const text = a.self.as!TextObject.text;
  const affix = textOf(a[0], a.name ~ "() argument");
  if (!matches!atStart(text, affix)) {
    return a.self;
  }
  return machine.text(atStart ? text[affix.length .. $] : text[0 .. $ - affix.length]);
}

private Value replaceText(VirtualMachine machine, Arguments a) {
  a.expect(2, 3);
  const text = a.self.as!TextObject.text;
  const old = textOf(a[0], "replace() argument 1");
  const replacement = textOf(a[1], "replace() argument 2");
  long maximum = a.count > 2 ? machine.toIndex(a[2]) : -1;
  if (maximum < 0) {
    maximum = long.max;
  }
  machine.charge(text.length / 16);

  size_t[] positions;
  if (old.length) {
    positions = findAll(text, old, maximum);
  } else {
    // Between all characters
    foreach (i, unit; text) {
      if ((unit & 0xC0) != 0x80 && positions.length < maximum) {
        positions ~= i;
      }
    }
    if (positions.length < maximum) {
      positions ~= text.length;
    }
  }
  if (positions.length == 0) {
    return a.self;
  }
  const size = text.length - positions.length * old.length + positions.length * replacement.length;
  machine.checkTextSize(size);
  machine.charge(size / 16 + positions.length / 4);
  auto result = appender!string;
  result.reserve(size);
  size_t start;
  foreach (position; positions) {
    result ~= text[start .. position];
    result ~= replacement;
    start = position + old.length;
  }
  result ~= text[start .. $];
  return machine.text(result.data);
}

private Value toTexts(VirtualMachine machine, string[] parts) {
  auto items = new Value[parts.length];
  machine.charge(parts.length);
  foreach (i, part; parts) {
    items[i] = machine.text(part);
  }
  return machine.list(items);
}

private Value splitText(bool fromEnd)(VirtualMachine machine, Arguments a) {
  a.expect(0, 2, "sep", "maxsplit");
  const text = a.self.as!TextObject.text;
  auto separator = a.either(0, "sep");
  auto limit = a.either(1, "maxsplit", Value(-1L));
  long maximum = machine.toIndex(limit);
  if (maximum < 0) {
    maximum = long.max;
  }
  machine.charge(text.length / 8);
  string[] parts;

  if (separator.isNone) {
    // Words between any amount of whitespace
    size_t[2][] words;
    ptrdiff_t start = -1;
    foreach (i, dchar symbol; text) {
      if (isSpace(symbol)) {
        if (start >= 0) {
          words ~= [cast(size_t) start, i];
          start = -1;
        }
      } else if (start < 0) {
        start = i;
      }
    }
    if (start >= 0) {
      words ~= [cast(size_t) start, text.length];
    }
    if (words.length <= maximum) {
      foreach (word; words) {
        parts ~= text[word[0] .. word[1]];
      }
    } else if (fromEnd) {
      const rest = words.length - cast(size_t) maximum;
      parts ~= stripText(text[0 .. words[rest - 1][1]], null, true, true);
      foreach (word; words[rest .. $]) {
        parts ~= text[word[0] .. word[1]];
      }
    } else {
      foreach (word; words[0 .. cast(size_t) maximum]) {
        parts ~= text[word[0] .. word[1]];
      }
      parts ~= stripText(text[words[cast(size_t) maximum][0] .. $], null, true, false);
    }
    return machine.toTexts(parts);
  }

  const mark = textOf(separator, "separator");
  if (mark.length == 0) {
    throw valueError("empty separator");
  }
  auto positions = findAll(text, mark, fromEnd ? long.max : maximum);
  if (positions.length > maximum) {
    positions = positions[$ - cast(size_t) maximum .. $];
  }
  size_t start;
  foreach (position; positions) {
    parts ~= text[start .. position];
    start = position + mark.length;
  }
  parts ~= text[start .. $];
  return machine.toTexts(parts);
}

private Value splitTextLines(VirtualMachine machine, Arguments a) {
  a.expect(0, 1, "keepends");
  const text = a.self.as!TextObject.text;
  machine.charge(text.length / 8);
  return machine.toTexts(splitLines(text, machine.truthOf(a.either(0, "keepends", Value(false)))));
}

private Value partition(bool fromEnd)(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  const text = a.self.as!TextObject.text;
  const mark = textOf(a[0], "separator");
  if (mark.length == 0) {
    throw valueError("empty separator");
  }
  machine.charge(text.length / 16);
  const positions = findAll(text, mark, fromEnd ? long.max : 1);
  if (positions.length == 0) {
    auto empty = machine.text("");
    return machine.tuple(fromEnd ? [empty, empty, a.self] : [a.self, empty, empty]);
  }
  const position = positions[$ - 1];
  return machine.tuple([machine.text(text[0 .. position]), a[0], machine.text(text[position + mark.length .. $])]);
}

private Value joinTexts(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  const separator = a.self.as!TextObject.text;
  auto result = appender!string;
  size_t index;
  machine.each(a[0], (Value item) {
    if (!item.isText) {
      throw typeError("sequence item " ~ index.to!string ~ ": expected str instance, " ~ typeName(item) ~ " found");
    }
    if (index++ > 0) {
      result ~= separator;
    }
    result ~= item.as!TextObject.text;
    machine.checkTextSize(result.data.length);
    return true;
  });
  machine.charge(result.data.length / 32);
  return machine.text(result.data);
}

private size_t widthOf(VirtualMachine machine, Value value) {
  const width = max(0, machine.toIndex(value));
  machine.checkTextSize(cast(size_t) width);
  machine.charge(width / 32);
  return cast(size_t) width;
}

private Value alignMethod(char alignment)(VirtualMachine machine, Arguments a) {
  a.expect(1, 2);
  dchar fill = ' ';
  if (a.count > 1) {
    const symbols = textOf(a[1], "The fill character").to!dstring;
    if (symbols.length != 1) {
      throw typeError("The fill character must be exactly one character long");
    }
    fill = symbols[0];
  }
  const width = machine.widthOf(a[0]);
  static if (alignment == '^') {
    // CPython puts the odd character on the left side if the width is odd
    const text = a.self.as!TextObject.text;
    const length = a.self.as!TextObject.length;
    if (width > length) {
      const missing = width - length;
      const before = missing / 2 + (missing & width & 1);
      return machine.text(alignText(alignText(text, length + before, fill, '>'), width, fill, '<'));
    }
    return a.self;
  } else {
    return machine.text(alignText(a.self.as!TextObject.text, width, fill, alignment));
  }
}

private Value zeroFill(VirtualMachine machine, Arguments a) {
  a.expect(1, 1);
  const text = a.self.as!TextObject.text;
  const width = machine.widthOf(a[0]);
  if (text.length && (text[0] == '-' || text[0] == '+') && width > 0) {
    return machine.text(text[0 .. 1] ~ alignText(text[1 .. $], width - 1, '0', '>'));
  }
  return machine.text(alignText(text, width, '0', '>'));
}

private Value expandTabs(VirtualMachine machine, Arguments a) {
  import std.array : replicate;

  a.expect(0, 1, "tabsize");
  const size = machine.widthOf(a.either(0, "tabsize", Value(8L)));
  auto result = appender!string;
  size_t column;
  foreach (dchar symbol; a.self.as!TextObject.text) {
    machine.charge(1);
    if (symbol == '\t') {
      const count = size ? size - column % size : 0;
      result ~= " ".replicate(count);
      column += count;
      machine.checkTextSize(result.data.length);
    } else {
      result ~= symbol;
      column = symbol == '\n' || symbol == '\r' ? 0 : column + 1;
    }
  }
  return machine.text(result.data);
}

// Lists

private NativeFunction listMethod(string name) {
  switch (name) {
    case "append":
      return (machine, a) {
        a.expect(1, 1);
        machine.allocate(1);
        a.self.as!ListObject.items ~= a[0];
        return Value.none;
      };
    case "extend":
      return (machine, a) {
        a.expect(1, 1);
        auto items = machine.collect(a[0]);
        a.self.as!ListObject.items ~= items;
        return Value.none;
      };
    case "insert":
      return (machine, a) {
        a.expect(2, 2);
        auto list = a.self.as!ListObject;
        const length = cast(long) list.items.length;
        long position = machine.toIndex(a[0]);
        position = max(0, min(length, position < 0 ? position + length : position));
        machine.allocate(1);
        machine.charge((length - position) / 8);
        list.items ~= Value.init;
        foreach_reverse (i; position .. length) {
          list.items[i + 1] = list.items[i];
        }
        list.items[position] = a[1];
        return Value.none;
      };
    case "remove":
      return (machine, a) {
        a.expect(1, 1);
        auto list = a.self.as!ListObject;
        const position = machine.findItem(list, a[0], 0, long.max);
        if (position < 0 || position >= list.items.length) {
          throw valueError("list.remove(x): x not in list");
        }
        machine.removeAt(list, position);
        return Value.none;
      };
    case "pop":
      return (machine, a) {
        a.expect(0, 1);
        auto list = a.self.as!ListObject;
        if (list.items.length == 0) {
          throw indexError("pop from empty list");
        }
        const length = cast(long) list.items.length;
        long position = a.count ? machine.toIndex(a[0]) : -1;
        position += position < 0 ? length : 0;
        if (position < 0 || position >= length) {
          throw indexError("pop index out of range");
        }
        return machine.removeAt(list, position);
      };
    case "clear":
      return (machine, a) {
        a.expect(0, 0);
        a.self.as!ListObject.items = null;
        return Value.none;
      };
    case "copy":
      return (machine, a) {
        a.expect(0, 0);
        return machine.list(machine.collect(a.self));
      };
    case "reverse":
      return (machine, a) {
        import std.algorithm : reverse;

        a.expect(0, 0);
        auto items = a.self.as!ListObject.items;
        machine.charge(items.length / 8);
        reverse(items);
        return Value.none;
      };
    case "sort":
      return (machine, a) {
        a.expect(0, 0, "key", "reverse");
        auto list = a.self.as!ListObject;
        list.items = machine.sorted(list.items.dup, a.named("key"), machine.truthOf(a.named("reverse", Value(false))));
        return Value.none;
      };
    case "index":
      return (machine, a) {
        a.expect(1, 3);
        auto sequence = a.self.as!SequenceObject;
        const bounds = machine.resolve(new SliceObject(a.get(1), a.get(2), Value.none), sequence.items.length);
        const position = machine.findItem(sequence, a[0], bounds.start, bounds.start + bounds.count);
        if (position < 0) {
          throw valueError(machine.represent(a[0]) ~ " is not in " ~ typeName(a.self));
        }
        return Value(long(position));
      };
    case "count":
      return (machine, a) {
        a.expect(1, 1);
        long result;
        machine.each(a.self, (Value item) {
          result += item.isSame(a[0]) || machine.equals(item, a[0]);
          return true;
        });
        return Value(result);
      };
    default: return null;
  }
}

private ptrdiff_t findItem(VirtualMachine machine, SequenceObject sequence, Value item, long start, long end) {
  for (size_t i = start; i < sequence.items.length && i < end; i++) {
    if (sequence.items[i].isSame(item) || machine.equals(sequence.items[i], item)) {
      return i;
    }
  }
  return -1;
}

/// Stable merge sort. Works with any comparison, even if it is inconsistent or raises an exception.
Value[] sorted(VirtualMachine machine, Value[] items, Value key, bool isReversed) {
  import std.algorithm : reverse;

  struct Pair {
    Value key;
    Value item;
  }

  machine.allocate(items.length * 2);
  auto pairs = new Pair[items.length];
  foreach (i, item; items) {
    pairs[i] = Pair(key.isNone ? item : machine.call(key, [item]), item);
  }
  // Reversing twice keeps the order of equal items
  if (isReversed) {
    reverse(pairs);
  }
  auto other = new Pair[pairs.length];
  for (size_t width = 1; width < pairs.length; width *= 2) {
    for (size_t start = 0; start < pairs.length; start += width * 2) {
      const middle = min(start + width, pairs.length);
      const end = min(start + width * 2, pairs.length);
      // Often the input is sorted already
      if (middle >= end || !machine.isLess(pairs[middle].key, pairs[middle - 1].key)) {
        machine.charge((end - start) / 8);
        other[start .. end] = pairs[start .. end];
        continue;
      }
      size_t left = start;
      size_t right = middle;
      foreach (target; start .. end) {
        if (left < middle && (right >= end || !machine.isLess(pairs[right].key, pairs[left].key))) {
          other[target] = pairs[left++];
        } else {
          other[target] = pairs[right++];
        }
      }
    }
    auto swap = pairs;
    pairs = other;
    other = swap;
  }
  if (isReversed) {
    reverse(pairs);
  }
  foreach (i, pair; pairs) {
    items[i] = pair.item;
  }
  return items;
}

private NativeFunction rangeMethod(string name) {
  if (name == "count") {
    return (machine, a) {
      a.expect(1, 1);
      return Value(machine.isContained(a[0], a.self) ? 1L : 0L);
    };
  }
  return (machine, a) {
    a.expect(1, 1);
    if (!a[0].isInteger || !machine.isContained(a[0], a.self)) {
      throw valueError(machine.represent(a[0]) ~ " is not in range");
    }
    auto range = a.self.as!RangeObject;
    return Value((a[0].integer - range.start) / range.step);
  };
}

// Dictionaries

private NativeFunction viewMethod(ViewMode mode)() {
  return (machine, a) {
    a.expect(0, 0);
    machine.allocate(4);
    return Value(new ViewObject(a.self.as!DictionaryObject, mode));
  };
}

private NativeFunction dictionaryMethod(string name) {
  switch (name) {
    case "keys": return viewMethod!(ViewMode.keys);
    case "values": return viewMethod!(ViewMode.values);
    case "items": return viewMethod!(ViewMode.items);
    case "get":
      return (machine, a) {
        a.expect(1, 2);
        auto value = machine.lookup(a.self.as!DictionaryObject, a[0]);
        return value.isUndefined ? a.get(1) : value;
      };
    case "setdefault":
      return (machine, a) {
        a.expect(1, 2);
        auto dictionary = a.self.as!DictionaryObject;
        auto value = machine.lookup(dictionary, a[0]);
        if (value.isUndefined) {
          value = a.get(1);
          machine.setItem(dictionary, a[0], value);
        }
        return value;
      };
    case "pop":
      return (machine, a) {
        a.expect(1, 2);
        auto value = machine.removeKey(a.self.as!DictionaryObject, a[0]);
        if (value.isUndefined) {
          if (a.count < 2) {
            throw keyError(a[0]);
          }
          return a[1];
        }
        return value;
      };
    case "popitem":
      return (machine, a) {
        a.expect(0, 0);
        auto table = &a.self.as!DictionaryObject.table;
        if (table.count == 0) {
          throw keyError(machine.text("popitem(): dictionary is empty"));
        }
        size_t position = table.entries.length - 1;
        while (table.entries[position].key.isUndefined) {
          position--;
        }
        auto entry = table.entries[position];
        table.removeAt(position);
        return machine.tuple([entry.key, entry.value]);
      };
    case "update":
      return (machine, a) {
        a.expect(0, 1, a.names);
        auto dictionary = a.self.as!DictionaryObject;
        if (a.count) {
          machine.fill(dictionary, a[0]);
        }
        foreach (i, given; a.names) {
          machine.setItem(dictionary, machine.text(given), a.values[a.count + i]);
        }
        return Value.none;
      };
    case "clear":
      return (machine, a) {
        a.expect(0, 0);
        a.self.as!DictionaryObject.table.clear();
        return Value.none;
      };
    case "copy":
      return (machine, a) {
        a.expect(0, 0);
        return Value(machine.copy(a.self.as!DictionaryObject));
      };
    default: return null;
  }
}

/// Add the entries of a dictionary, or key and value pairs.
void fill(VirtualMachine machine, DictionaryObject target, Value source) {
  if (source.kind == ValueKind.dictionary) {
    foreach (entry; source.as!DictionaryObject.table.entries) {
      if (!entry.key.isUndefined) {
        machine.setItem(target, entry.key, entry.value);
      }
    }
    return;
  }
  machine.each(source, (Value item) {
    auto pair = machine.collect(item);
    if (pair.length != 2) {
      throw valueError("dictionary update sequence element has length " ~ pair.length.to!string ~ "; 2 is required");
    }
    machine.setItem(target, pair[0], pair[1]);
    return true;
  });
}

/// dict.fromkeys(keys, value)
Value createFromKeys(VirtualMachine machine, Arguments a) {
  a.expect(1, 2);
  auto result = new DictionaryObject;
  machine.allocate(4);
  auto value = a.get(1);
  machine.each(a[0], (Value key) { machine.setItem(result, key, value); return true; });
  return Value(result);
}

// Sets

private bool isChangingMethod(string name) {
  switch (name) {
    case "add", "remove", "discard", "pop", "clear", "update", "intersection_update", "difference_update",
        "symmetric_difference_update":
      return true;
    default:
      return false;
  }
}

private NativeFunction setOperation(BinaryOperator operator, bool inPlace)() {
  return (machine, a) {
    a.expect(0, operator == BinaryOperator.bitXor ? 1 : size_t.max);
    auto target = a.self.as!SetObject;
    const isFrozen = a.self.kind == ValueKind.frozenSet;
    static if (operator == BinaryOperator.bitOr && inPlace) {
      // The usual way to add items should not copy the set
      foreach (other; a.positional) {
        auto items = machine.collect(other);
        foreach (item; items) {
          machine.addItem(target, item);
        }
      }
      return Value.none;
    } else {
      auto result = target;
      foreach (other; a.positional) {
        result = machine.combineSets(operator, Value(result), other, isFrozen);
      }
      static if (inPlace) {
        const revision = target.table.revision;
        target.table = result.table;
        target.table.revision = revision + 1;
        return Value.none;
      } else {
        return Value(result is target ? machine.copy(target, isFrozen) : result);
      }
    }
  };
}

private NativeFunction setMethod(string name) {
  switch (name) {
    case "union": return setOperation!(BinaryOperator.bitOr, false);
    case "intersection": return setOperation!(BinaryOperator.bitAnd, false);
    case "difference": return setOperation!(BinaryOperator.subtract, false);
    case "symmetric_difference": return setOperation!(BinaryOperator.bitXor, false);
    case "update": return setOperation!(BinaryOperator.bitOr, true);
    case "intersection_update": return setOperation!(BinaryOperator.bitAnd, true);
    case "difference_update": return setOperation!(BinaryOperator.subtract, true);
    case "symmetric_difference_update": return setOperation!(BinaryOperator.bitXor, true);
    case "add":
      return (machine, a) {
        a.expect(1, 1);
        machine.addItem(a.self.as!SetObject, a[0]);
        return Value.none;
      };
    case "discard":
      return (machine, a) {
        a.expect(1, 1);
        machine.removeKey(a.self.as!SetObject, a[0]);
        return Value.none;
      };
    case "remove":
      return (machine, a) {
        a.expect(1, 1);
        if (machine.removeKey(a.self.as!SetObject, a[0]).isUndefined) {
          throw keyError(a[0]);
        }
        return Value.none;
      };
    case "pop":
      return (machine, a) {
        a.expect(0, 0);
        auto set = a.self.as!SetObject;
        if (set.table.count == 0) {
          throw keyError(machine.text("pop from an empty set"));
        }
        size_t position = set.table.entries.length - 1;
        while (set.table.entries[position].key.isUndefined) {
          position--;
        }
        auto item = set.table.entries[position].key;
        set.table.removeAt(position);
        return item;
      };
    case "clear":
      return (machine, a) {
        a.expect(0, 0);
        a.self.as!SetObject.table.clear();
        return Value.none;
      };
    case "copy":
      return (machine, a) {
        a.expect(0, 0);
        return Value(machine.copy(a.self.as!SetObject, a.self.kind == ValueKind.frozenSet));
      };
    case "issubset":
      return (machine, a) {
        a.expect(1, 1);
        return Value(machine.isSubset(a.self, Value(machine.toSet(a[0]))));
      };
    case "issuperset":
      return (machine, a) {
        a.expect(1, 1);
        return Value(machine.isSubset(a[0], a.self));
      };
    case "isdisjoint":
      return (machine, a) {
        a.expect(1, 1);
        bool result = true;
        machine.each(a[0], (Value item) {
          result = !machine.contains(a.self.as!SetObject, item);
          return result;
        });
        return Value(result);
      };
    default: return null;
  }
}

// Other types

private NativeFunction iteratorMethod(string name) {
  static GeneratorObject generatorOf(Value value, string name) {
    auto generator = cast(GeneratorObject) value.object;
    if (generator is null) {
      throw attributeError("'iterator' object has no attribute '" ~ name ~ "'");
    }
    return generator;
  }

  switch (name) {
    case "__iter__":
      return (machine, a) => a.self;
    case "__next__":
      return (machine, a) {
        a.expect(0, 0);
        auto iterator = a.self.as!IteratorObject;
        Value value;
        if (!iterator.next(value)) {
          throw stopIteration(iterator);
        }
        return value;
      };
    case "send":
      return (machine, a) {
        a.expect(1, 1);
        auto generator = generatorOf(a.self, "send");
        Value value;
        if (!generator.resume(a[0], null, value)) {
          throw stopIteration(generator);
        }
        return value;
      };
    case "throw":
      return (machine, a) {
        a.expect(1, 1);
        auto generator = generatorOf(a.self, "throw");
        Value value;
        if (!generator.resume(Value.none, new RaisedException(machine.toException(a[0])), value)) {
          throw stopIteration(generator);
        }
        return value;
      };
    case "close":
      return (machine, a) {
        a.expect(0, 0);
        auto generator = generatorOf(a.self, "close");
        Value value;
        try {
          if (generator.resume(Value.none, raised("GeneratorExit", ""), value)) {
            throw runtimeError("generator ignored GeneratorExit");
          }
        } catch (RaisedException error) {
          if (error.value.type.name != "GeneratorExit" && error.value.type.name != "StopIteration") {
            throw error;
          }
        }
        return Value.none;
      };
    default: return null;
  }
}

/// Signals the end of an iterator, together with the result of a generator.
RaisedException stopIteration(IteratorObject iterator) {
  return new RaisedException(new ExceptionObject(builtinClass("StopIteration"),
      iterator.result.isNone ? null : [iterator.result]));
}

private NativeFunction numberMethod(ValueKind kind, string name) {
  switch (name) {
    case "bit_length":
      return kind == ValueKind.floating ? null : (machine, a) {
        a.expect(0, 0);
        return Value(long(bitLength(toBig(a.self))));
      };
    case "bit_count":
      return kind == ValueKind.floating ? null : (machine, a) {
        import core.bitop : popcnt;

        a.expect(0, 0);
        auto value = toBig(a.self);
        long result;
        foreach (i; 0 .. value.ulongLength) {
          result += popcnt(value.getDigit!ulong(i));
        }
        return Value(result);
      };
    case "is_integer":
      return (machine, a) {
        import std.math : isInfinity, trunc;

        a.expect(0, 0);
        const value = a.self;
        return Value(value.kind != ValueKind.floating || (value.floating == trunc(value.floating) && !isInfinity(value.floating)));
      };
    case "conjugate":
      return (machine, a) => a.self;
    default: return null;
  }
}

private NativeFunction propertyMethod(string name) {
  switch (name) {
    case "getter":
      return (machine, a) {
        a.expect(1, 1);
        auto self = a.self.as!PropertyObject;
        return Value(new PropertyObject(a[0], self.setter, self.deleter));
      };
    case "setter":
      return (machine, a) {
        a.expect(1, 1);
        auto self = a.self.as!PropertyObject;
        return Value(new PropertyObject(self.getter, a[0], self.deleter));
      };
    case "deleter":
      return (machine, a) {
        a.expect(1, 1);
        auto self = a.self.as!PropertyObject;
        return Value(new PropertyObject(self.getter, self.setter, a[0]));
      };
    default: return null;
  }
}
