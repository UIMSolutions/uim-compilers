module uim.compilers.java.domain.services.natives;

import core.stdc.math;
import std.conv : to;
import std.format : format;
import std.uni : isAlpha, isLower, isNumber, isSpace, isUpper, toLower, toUpper;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.exceptions;
import uim.compilers.java.domain.services.dconversion;
import uim.compilers.java.domain.services.patterns;
import uim.compilers.java.domain.services.formatter;
import uim.compilers.java.domain.services.texts;
import uim.compilers.java.domain.services.virtualmachine;
import uim.compilers.java.domain.types;

@safe:

/// Implementation of a library method with the modifier `native`. The first argument is `this`, except for static ones.
alias Native = Value function(VirtualMachine machine, Value[] arguments) @safe;

/// Returns null for unknown names, which belong to D libraries. They have the form "Class.method".
Native findNative(string name) {
  static Native[string] table;
  if (table is null) {
    table = createTable();
  }
  auto result = name in table;
  return result is null ? null : *result;
}

private DTarget targetOf(Value value) {
  auto instance = cast(DInstance) value.object;
  return instance is null ? null : instance.target;
}

private Native[string] createTable() {
  Native[string] table = [
    "Object.getClass": (machine, arguments) => machine.classObject(arguments[0].object.type),
    "Object.hashCode": (machine, arguments) => number(machine.identityOf(arguments[0].object)),
    "DObject.toString": (machine, arguments) {
      auto target = targetOf(arguments[0]);
      return machine.text(target is null ? "null"w : guarded(machine, () => target.text.to!wstring));
    },
    "DObject.equals": (machine, arguments) {
      auto target = targetOf(arguments[0]);
      auto other = targetOf(arguments[1]);
      return boolean(target !is null && other !is null && guarded(machine, () => target.equals(other)));
    },
    "DObject.hashCode": (machine, arguments) {
      auto target = targetOf(arguments[0]);
      return number(target is null ? 0 : guarded(machine, () => target.hash));
    },
    "Class.getName": (machine, arguments) => machine.text(represented(arguments[0]).qualifiedName.to!wstring),
    "Class.getSimpleName": (machine, arguments) => machine.text(represented(arguments[0]).name.to!wstring),
    "Class.isInstance": (machine, arguments) => boolean(arguments[1].object !is null
        && machine.isInstance(arguments[1].object, represented(arguments[0]))),
    "Class.isInterface": (machine, arguments) => boolean(represented(arguments[0]).isInterface),

    "Enum.getDeclaringClass": (machine, arguments) {
      // Constants with a body belong to a subclass
      auto type = arguments[0].object.type;
      auto base = machine.classNumber(type.superclass);
      return machine.classObject(base.qualifiedName == "java.lang.Enum" ? type : base);
    },

    "String.copy": (machine, arguments) => machine.text(textOf(machine, arguments[0])),
    "String.fromCharacters": &fromCharacters,
    "String.formatted": &formatted,
    "String.length": (machine, arguments) => number(own(arguments).length),
    "String.charAt": &charAt,
    "String.codePointAt": &codePointAt,
    "String.hashCode": (machine, arguments) => number((cast(TextObject) arguments[0].object).hash),
    "String.equals": (machine, arguments) {
      auto other = cast(TextObject) arguments[1].object;
      if (other is null || other.text.length != own(arguments).length) {
        return boolean(false);
      }
      machine.charge(other.text.length / 16);
      return boolean(other.text == own(arguments));
    },
    "String.equalsIgnoreCase": &equalsIgnoreCase,
    "String.compareTo": &compareTexts,
    "String.cut": &cut,
    "String.find": &find,
    "String.findLast": &findLast,
    "String.startsWith": &startsWith,
    "String.replaceText": &replaceText,
    "String.replaceExpression": &replaceExpression,
    "String.matches": &matches,
    "String.splitBy": &splitBy,
    "String.toUpperCase": (machine, arguments) => changed(machine, own(arguments), own(arguments).toUpper),
    "String.toLowerCase": (machine, arguments) => changed(machine, own(arguments), own(arguments).toLower),
    "String.trim": (machine, arguments) => machine.text(strip!(c => c <= ' ')(own(arguments), true, true)),
    "String.strip": (machine, arguments) => machine.text(strip!isJavaSpace(own(arguments), true, true)),
    "String.stripLeading": (machine, arguments) => machine.text(strip!isJavaSpace(own(arguments), true, false)),
    "String.stripTrailing": (machine, arguments) => machine.text(strip!isJavaSpace(own(arguments), false, true)),
    "String.repeat": &repeat,
    "String.toCharArray": &toCharArray,
    "String.internal": (machine, arguments) => machine.intern(textOf(machine, arguments[0])),

    "StringBuilder.add": (machine, arguments) {
      auto text = cast(TextObject) arguments[1].object;
      append(machine, builder(arguments), text is null ? "null"w : text.text);
      return Value.init;
    },
    "StringBuilder.addCharacter": (machine, arguments) {
      const wchar[1] unit = cast(wchar) arguments[1].integer;
      append(machine, builder(arguments), unit[]);
      return Value.init;
    },
    "StringBuilder.length": (machine, arguments) => number(builder(arguments).length),
    "StringBuilder.charAt": (machine, arguments) {
      auto target = builder(arguments);
      return number(target.buffer[checkIndex(machine, arguments[1].integer, target.length)]);
    },
    "StringBuilder.toString": (machine, arguments) {
      machine.charge(builder(arguments).length / 16);
      return machine.text(builder(arguments).text.idup);
    },
    "StringBuilder.reverse": &reverse,
    "StringBuilder.setLength": &setLength,
    "StringBuilder.setCharAt": (machine, arguments) {
      auto target = builder(arguments);
      target.buffer[checkIndex(machine, arguments[1].integer, target.length)] = cast(wchar) arguments[2].integer;
      return Value.init;
    },
    "StringBuilder.replaceRange": &replaceRange,

    "Character.toString": &codePointToText,
    "Character.category": (machine, arguments) => number(category(arguments[0].integer)),
    "Character.convertCase": (machine, arguments) {
      const code = arguments[0].integer;
      if (code < 0 || code > dchar.max) {
        return arguments[0];
      }
      return number(arguments[1].integer ? toUpper(cast(dchar) code) : toLower(cast(dchar) code));
    },

    "Integer.parse": &parseInteger,
    "Long.unsignedText": &unsignedText,
    "Long.bitCount": (machine, arguments) {
      import core.bitop : popcnt;

      return number(popcnt(cast(ulong) arguments[0].integer));
    },
    "Long.numberOfLeadingZeros": (machine, arguments) {
      import core.bitop : bsr;

      return number(arguments[0].integer ? 63 - bsr(cast(ulong) arguments[0].integer) : 64);
    },
    "Long.numberOfTrailingZeros": (machine, arguments) {
      import core.bitop : bsf;

      return number(arguments[0].integer ? bsf(cast(ulong) arguments[0].integer) : 64);
    },
    "Float.floatToIntBits": (machine, arguments) {
      const value = arguments[0].floating;
      return number(value != value ? 0x7fc00000 : bitsOf(cast(float) value));
    },
    "Double.doubleToLongBits": (machine, arguments) {
      const value = arguments[0].floating;
      return number(value != value ? 0x7ff8000000000000L : arguments[0].integer);
    },
    "Double.longBitsToDouble": (machine, arguments) => arguments[0],
    "Double.parseDouble": &parseDouble,

    "Math.sqrt": &unary!sqrt,
    "Math.approximateCbrt": &unary!cbrt,
    "Math.exp": &unary!exp,
    "Math.log": &unary!log,
    "Math.log10": &unary!log10,
    "Math.sin": &unary!sin,
    "Math.cos": &unary!cos,
    "Math.tan": &unary!tan,
    "Math.asin": &unary!asin,
    "Math.acos": &unary!acos,
    "Math.atan": &unary!atan,
    "Math.sinh": &unary!sinh,
    "Math.cosh": &unary!cosh,
    "Math.tanh": &unary!tanh,
    "Math.floor": &unary!floor,
    "Math.ceil": &unary!ceil,
    "Math.rint": &unary!rint,
    "Math.atan2": (machine, arguments) => Value.of(call!atan2(arguments[0].floating, arguments[1].floating)),
    "Math.hypot": (machine, arguments) => Value.of(call!hypot(arguments[0].floating, arguments[1].floating)),
    "Math.pow": (machine, arguments) {
      const base = arguments[0].floating;
      const exponent = arguments[1].floating;
      // C gives 1 in these cases, Java does not
      if (exponent != exponent || ((base == 1 || base == -1) && (exponent == double.infinity || exponent == -double.infinity))) {
        return Value.of(double.nan);
      }
      return Value.of(call!pow(base, exponent));
    },
    "Math.random": (machine, arguments) {
      import std.random : uniform01;

      return Value.of(uniform01!double());
    },

    "System.currentTimeMillis": (machine, arguments) => number(cast(long)(machine.secondsSinceEpoch * 1000)),
    "System.nanoTime": (machine, arguments) => number(cast(long)(machine.secondsSinceEpoch * 1_000_000_000)),
    "System.exit": (machine, arguments) => exit(),
    "System.copy": &copyElements,
    "System.identityHashCode": (machine, arguments) => number(
      arguments[0].object is null ? 0 : machine.identityOf(arguments[0].object)),

    "PrintStream.write": (machine, arguments) {
      auto text = cast(TextObject) arguments[1].object;
      machine.print(text is null ? "null"w : text.text);
      if (arguments[2].integer) {
        machine.print("\n"w);
      }
      return Value.init;
    },
    "InputStream.readText": (machine, arguments) {
      string line;
      return machine.readLine(line) ? machine.text(line.to!wstring) : Value.init;
    },

    "Arrays.copyRange": &copyRange,
    "Arrays.sortRange": &sortRange,
    "Arrays.fillRange": &fillRange,
    "Arrays.equalElements": &equalElements,
    "Arrays.primitiveText": &arrayText,
  ];
  return table;
}

/// Finding the shortest decimal number is much work compared to an instruction.
enum floatTextCost = 150;

// Conversions

private Value number(long value) {
  return Value.of(value);
}

private Value boolean(bool value) {
  return Value.of(cast(long) value);
}

private RuntimeClass represented(Value value) {
  return (cast(ClassObject) value.object).represented;
}

/// Text of `this`, which is never null.
private wstring own(Value[] arguments) {
  return (cast(TextObject) arguments[0].object).text;
}

private wstring textOf(VirtualMachine machine, Value value) {
  auto result = cast(TextObject) value.object;
  if (result is null) {
    if (value.object !is null) {
      // Possible with String.compareTo() and raw types
      throw machine.raised("ClassCastException", "class " ~ value.object.type.qualifiedName
          ~ " cannot be cast to class java.lang.String");
    }
    throw machine.raised("NullPointerException", "Cannot use the string because the value is null");
  }
  return result.text;
}

private HeapObject arrayOf(VirtualMachine machine, Value value) {
  if (value.object is null) {
    throw machine.raised("NullPointerException", "Cannot use the array because the value is null");
  }
  return value.object;
}

private TextBuilderObject builder(Value[] arguments) {
  return cast(TextBuilderObject) arguments[0].object;
}

private size_t checkIndex(VirtualMachine machine, long index, size_t length) {
  if (index < 0 || index >= length) {
    throw machine.raised("StringIndexOutOfBoundsException", "Index " ~ index.to!string
        ~ " out of bounds for length " ~ length.to!string);
  }
  return cast(size_t) index;
}

private int bitsOf(float value) @trusted {
  return *cast(int*)&value;
}

private Value exit() {
  throw new ExitException;
}

// Strings

private Value fromCharacters(VirtualMachine machine, Value[] arguments) {
  auto array = arrayOf(machine, arguments[0]);
  const start = arguments[1].integer;
  const count = arguments[2].integer;
  if (start < 0 || count < 0 || start + count > array.slots.length) {
    throw machine.raised("StringIndexOutOfBoundsException", "Range [" ~ start.to!string ~ ", " ~ start.to!string ~ " + "
        ~ count.to!string ~ ") out of bounds for length " ~ array.slots.length.to!string);
  }
  machine.checkTextLength(cast(size_t) count);
  machine.charge(count / 16);
  auto result = new wchar[cast(size_t) count];
  foreach (i, ref unit; result) {
    unit = cast(wchar) array.slots[cast(size_t) start + i].integer;
  }
  return machine.text(result.idup);
}

private Value charAt(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const index = arguments[1].integer;
  if (index < 0 || index >= text.length) {
    throw machine.raised("StringIndexOutOfBoundsException",
      "Index " ~ index.to!string ~ " out of bounds for length " ~ text.length.to!string);
  }
  return number(text[cast(size_t) index]);
}

private Value codePointAt(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const first = charAt(machine, arguments).integer;
  const next = cast(size_t) arguments[1].integer + 1;
  if (first >= 0xD800 && first < 0xDC00 && next < text.length && text[next] >= 0xDC00 && text[next] <= 0xDFFF) {
    return number(((first - 0xD800) << 10) + (text[next] - 0xDC00) + 0x10000);
  }
  return number(first);
}

private Value codePointToText(VirtualMachine machine, Value[] arguments) {
  const code = arguments[0].integer;
  if (code < 0 || code > dchar.max) {
    throw machine.raised("IllegalArgumentException", format("Not a valid Unicode code point: 0x%X", cast(int) code));
  }
  if (code < 0x10000) {
    return machine.text([cast(wchar) code]);
  }
  return machine.text([cast(wchar)(0xD800 + ((code - 0x10000) >> 10)), cast(wchar)(0xDC00 + ((code - 0x10000) & 0x3FF))]);
}

/// Keep the old object if nothing was changed.
private Value changed(VirtualMachine machine, wstring before, wstring after) {
  machine.charge(before.length * 4);
  return machine.text(after);
}

private Value equalsIgnoreCase(VirtualMachine machine, Value[] arguments) {
  auto other = cast(TextObject) arguments[1].object;
  const text = own(arguments);
  if (other is null || other.text.length != text.length) {
    return boolean(false);
  }
  machine.charge(text.length / 4);
  foreach (i, unit; text) {
    const dchar x = unit;
    const dchar y = other.text[i];
    if (x != y && toUpper(x) != toUpper(y) && toLower(toUpper(x)) != toLower(toUpper(y))) {
      return boolean(false);
    }
  }
  return boolean(true);
}

private Value compareTexts(VirtualMachine machine, Value[] arguments) {
  const x = own(arguments);
  const y = textOf(machine, arguments[1]);
  const count = x.length < y.length ? x.length : y.length;
  machine.charge(count / 16);
  foreach (i; 0 .. count) {
    if (x[i] != y[i]) {
      return number(x[i] - y[i]);
    }
  }
  return number(cast(long) x.length - cast(long) y.length);
}

private Value cut(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const start = arguments[1].integer;
  const end = arguments[2].integer;
  if (start < 0 || start > end || end > text.length) {
    throw machine.raised("StringIndexOutOfBoundsException", "Range [" ~ start.to!string ~ ", " ~ end.to!string
        ~ ") out of bounds for length " ~ text.length.to!string);
  }
  if (start == 0 && end == text.length) {
    return arguments[0];
  }
  return machine.text(text[cast(size_t) start .. cast(size_t) end]);
}

private Value find(VirtualMachine machine, Value[] arguments) {
  import std.string : indexOf;

  const text = own(arguments);
  const searched = textOf(machine, arguments[1]);
  const start = arguments[2].integer < 0 ? 0 : arguments[2].integer;
  if (start > text.length) {
    return number(searched.length ? -1 : text.length);
  }
  const position = position(machine, text, searched, cast(size_t) start);
  return number(position == size_t.max ? -1 : position);
}

/// Naive search, which has to pay for bad cases.
private size_t position(VirtualMachine machine, wstring text, wstring searched, size_t start) {
  if (searched.length > text.length) {
    return size_t.max;
  }
  if (searched.length == 0) {
    return start;
  }
  size_t work;
  scope (exit) machine.charge(work / 4);
  for (size_t i = start; i + searched.length <= text.length; i++) {
    size_t matching;
    while (matching < searched.length && text[i + matching] == searched[matching]) {
      matching++;
    }
    work += matching + 1;
    if (work > 1_000_000) {
      machine.charge(work / 4);
      work = 0;
    }
    if (matching == searched.length) {
      return i;
    }
  }
  return size_t.max;
}

private Value findLast(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const searched = textOf(machine, arguments[1]);
  long start = cast(long) text.length - cast(long) searched.length;
  if (arguments[2].integer < start) {
    start = arguments[2].integer;
  }
  for (long i = start; i >= 0; i--) {
    machine.charge(1 + searched.length / 16);
    if (text[cast(size_t) i .. cast(size_t) i + searched.length] == searched) {
      return number(i);
    }
  }
  return number(-1);
}

private Value startsWith(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const prefix = textOf(machine, arguments[1]);
  const start = arguments[2].integer;
  machine.charge(prefix.length / 16);
  return boolean(start >= 0 && start + prefix.length <= text.length
      && text[cast(size_t) start .. cast(size_t) start + prefix.length] == prefix);
}

/// Collects a text that must not become too long.
private struct TextCollector {
  import std.array : Appender;

  private VirtualMachine _machine;
  private Appender!(wchar[]) _content;

  void put(const(wchar)[] text) {
    _content ~= text;
    _machine.charge(2 + text.length / 8);
    _machine.checkTextLength(_content.data.length);
  }

  Value finish() {
    _machine.charge(_content.data.length / 16);
    return _machine.text(_content.data.idup);
  }
}

private Value replaceText(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const target = textOf(machine, arguments[1]);
  const replacement = textOf(machine, arguments[2]);
  auto result = TextCollector(machine);
  if (target.length == 0) {
    foreach (i; 0 .. text.length) {
      result.put(replacement);
      result.put(text[i .. i + 1]);
    }
    result.put(replacement);
    return result.finish;
  }
  size_t start;
  while (true) {
    const next = position(machine, text, target, start);
    if (next == size_t.max) {
      break;
    }
    result.put(text[start .. next]);
    result.put(replacement);
    start = next + target.length;
  }
  if (start == 0) {
    return arguments[0];
  }
  result.put(text[start .. $]);
  return result.finish;
}

private Value matches(VirtualMachine machine, Value[] arguments) {
  const expression = compileExpression(machine, textOf(machine, arguments[1]), true);
  return boolean(expression.matches(own(arguments), (ulong steps) => machine.charge(steps)));
}

private const(Pattern) compileExpression(VirtualMachine machine, wstring source, bool isWhole = false) {
  try {
    return parsePattern(source, isWhole);
  } catch (PatternException error) {
    throw machine.raised("IllegalArgumentException", error.msg);
  }
}

private Span[] findExpression(VirtualMachine machine, const Pattern expression, wstring text, size_t start) {
  return expression.search(text, start, (ulong steps) => machine.charge(steps));
}

private Value replaceExpression(VirtualMachine machine, Value[] arguments) {
  const text = textOf(machine, arguments[0]);
  const expression = compileExpression(machine, textOf(machine, arguments[1]));
  const replacement = textOf(machine, arguments[2]);
  const isAll = arguments[3].integer != 0;
  auto result = TextCollector(machine);
  size_t copied;
  size_t start;
  while (start <= text.length) {
    const found = findExpression(machine, expression, text, start);
    if (found.length == 0) {
      break;
    }
    result.put(text[copied .. found[0].start]);
    for (size_t i = 0; i < replacement.length; i++) {
      if (replacement[i] == '\\') {
        if (++i == replacement.length) {
          throw machine.raised("IllegalArgumentException", "character to be escaped is missing");
        }
        result.put(replacement[i .. i + 1]);
      } else if (replacement[i] == '$') {
        if (++i == replacement.length || replacement[i] < '0' || replacement[i] > '9') {
          throw machine.raised("IllegalArgumentException", "Illegal group reference");
        }
        size_t group = replacement[i] - '0';
        if (group >= found.length) {
          throw machine.raised("IndexOutOfBoundsException", "No group " ~ group.to!string);
        }
        while (i + 1 < replacement.length && replacement[i + 1] >= '0' && replacement[i + 1] <= '9'
            && group * 10 + replacement[i + 1] - '0' < found.length) {
          group = group * 10 + replacement[++i] - '0';
        }
        if (found[group].isSet) {
          result.put(text[found[group].start .. found[group].end]);
        }
      } else {
        result.put(replacement[i .. i + 1]);
      }
    }
    copied = found[0].end;
    start = found[0].end > found[0].start ? copied : copied + 1;
    if (!isAll) {
      break;
    }
  }
  result.put(text[copied .. $]);
  return result.finish;
}

private Value splitBy(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const limit = arguments[2].integer;
  const expression = compileExpression(machine, textOf(machine, arguments[1]));
  wstring[] parts;
  size_t copied;
  size_t start;
  while (start <= text.length && (limit <= 0 || parts.length + 1 < limit)) {
    const found = findExpression(machine, expression, text, start);
    if (found.length == 0) {
      break;
    }
    const isEmpty = found[0].end == found[0].start;
    if (isEmpty && found[0].start >= text.length) {
      break;
    }
    // A match without characters gives no empty text at the start
    if (found[0].end > 0) {
      parts ~= text[copied .. found[0].start];
      copied = found[0].end;
      machine.allocate(1);
    }
    start = isEmpty ? found[0].end + 1 : found[0].end;
  }
  parts ~= text[copied .. $];
  if (limit == 0 && parts.length > 1) {
    while (parts.length && parts[$ - 1].length == 0) {
      parts = parts[0 .. $ - 1];
    }
  }
  auto result = machine.newArray(machine.textArrayClass, parts.length);
  foreach (i, part; parts) {
    result.object.slots[i] = machine.text(part);
  }
  return result;
}

private bool isJavaSpace(wchar unit) {
  return unit < 128 ? unit == ' ' || (unit >= 9 && unit <= 13) || (unit >= 28 && unit <= 31)
    : isSpace(unit) && unit != 0xA0 && unit != 0x2007 && unit != 0x202F;
}

private wstring strip(alias isRemoved)(wstring text, bool atStart, bool atEnd) {
  while (atStart && text.length && isRemoved(text[0])) {
    text = text[1 .. $];
  }
  while (atEnd && text.length && isRemoved(text[$ - 1])) {
    text = text[0 .. $ - 1];
  }
  return text;
}

private Value repeat(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  const count = arguments[1].integer;
  if (count < 0) {
    throw machine.raised("IllegalArgumentException", "count is negative: " ~ count.to!string);
  }
  machine.checkTextLength(cast(size_t) count * text.length);
  machine.charge(count * text.length / 16);
  auto result = new wchar[cast(size_t) count * text.length];
  for (size_t i = 0; i < result.length; i += text.length) {
    result[i .. i + text.length] = text[];
  }
  return machine.text(result.idup);
}

private Value toCharArray(VirtualMachine machine, Value[] arguments) {
  const text = own(arguments);
  auto result = machine.newArray(machine.characterArrayClass, text.length);
  foreach (i, unit; text) {
    result.object.slots[i].integer = unit;
  }
  return result;
}

private Value formatted(VirtualMachine machine, Value[] arguments) {
  const pattern = textOf(machine, arguments[0]);
  FormatArgument[] values;
  foreach (slot; arguments[1].object.slots) {
    FormatArgument value;
    if (slot.object !is null) {
      value.typeName = slot.object.type.qualifiedName;
      if (auto text = cast(TextObject) slot.object) {
        value.kind = FormatArgument.Kind.text;
        value.text = text.text;
        value.integer = text.hash;
      } else if (auto box = cast(BoxObject) slot.object) {
        value.integer = box.value.integer;
        switch (box.type.name) with (FormatArgument.Kind) {
          case "Boolean": value.kind = boolean; break;
          case "Character": value.kind = character; break;
          case "Double", "Float":
            value.kind = floating;
            value.floating = box.value.floating;
            value.isFloat = box.type.name == "Float";
            break;
          default:
            value.kind = integer;
            value.bits = box.type.name == "Byte" ? 8 : box.type.name == "Short" ? 16 : box.type.name == "Integer" ? 32 : 64;
            break;
        }
      }
    }
    values ~= value;
  }
  machine.charge(pattern.length);
  try {
    const result = formatText(pattern, values, machine.maxTextLength);
    machine.charge(result.length * 4);
    return machine.text(result);
  } catch (FormatException error) {
    if (error.msg is null) {
      throw new LimitExceededException("The string is too long");
    }
    throw machine.raised("IllegalFormatException", error.msg);
  }
}

// StringBuilder

private void reserve(VirtualMachine machine, TextBuilderObject target, size_t length) {
  if (length > target.buffer.length) {
    machine.checkTextLength(length);
    size_t size = target.buffer.length * 2 + 16;
    if (size < length) {
      size = length;
    }
    machine.allocate((size - target.buffer.length) / 8);
    machine.charge(size / 16);
    auto larger = new wchar[size];
    larger[0 .. target.length] = target.buffer[0 .. target.length];
    target.buffer = larger;
  }
}

private void append(VirtualMachine machine, TextBuilderObject target, const(wchar)[] text) {
  const end = target.length + text.length;
  reserve(machine, target, end);
  target.buffer[target.length .. end] = text[];
  target.length = end;
  machine.charge(text.length / 32);
}

private Value reverse(VirtualMachine machine, Value[] arguments) {
  auto target = builder(arguments);
  auto text = target.buffer[0 .. target.length];
  machine.charge(text.length / 16);
  foreach (i; 0 .. text.length / 2) {
    const unit = text[i];
    text[i] = text[$ - 1 - i];
    text[$ - 1 - i] = unit;
  }
  // Surrogate pairs keep their order
  for (size_t i = 0; i + 1 < text.length; i++) {
    if (text[i] >= 0xDC00 && text[i] <= 0xDFFF && text[i + 1] >= 0xD800 && text[i + 1] < 0xDC00) {
      const unit = text[i];
      text[i] = text[i + 1];
      text[++i] = unit;
    }
  }
  return arguments[0];
}

private Value setLength(VirtualMachine machine, Value[] arguments) {
  auto target = builder(arguments);
  const length = arguments[1].integer;
  if (length < 0) {
    throw machine.raised("StringIndexOutOfBoundsException", "String index out of range: " ~ length.to!string);
  }
  reserve(machine, target, cast(size_t) length);
  if (length > target.length) {
    target.buffer[target.length .. cast(size_t) length] = 0;
  }
  target.length = cast(size_t) length;
  return Value.init;
}

/// The library has already checked the range.
private Value replaceRange(VirtualMachine machine, Value[] arguments) {
  auto target = builder(arguments);
  const start = cast(size_t) arguments[1].integer;
  const end = cast(size_t) arguments[2].integer;
  const text = textOf(machine, arguments[3]);
  const length = target.length - (end - start) + text.length;
  reserve(machine, target, length);
  machine.charge((target.length - end) / 16);
  auto rest = target.buffer[end .. target.length].dup;
  target.buffer[start .. start + text.length] = text[];
  target.buffer[start + text.length .. length] = rest[];
  target.length = length;
  return Value.init;
}

// Numbers

private int category(long code) {
  if (code < 0 || code > dchar.max) {
    return 0;
  }
  const letter = cast(dchar) code;
  int result;
  if (isAlpha(letter)) {
    result |= 1;
  } else if (isNumber(letter)) {
    import std.uni : unicode;

    return (() @trusted => unicode.Nd[letter])() ? 2 : 0;
  }
  if (isUpper(letter)) {
    result |= 4;
  }
  if (isLower(letter)) {
    result |= 8;
  }
  if (letter < 0x10000 && isJavaSpace(cast(wchar) letter)) {
    result |= 16;
  }
  return result;
}

private Value parseInteger(VirtualMachine machine, Value[] arguments) {
  auto object = cast(TextObject) arguments[0].object;
  const radix = arguments[1].integer;
  const isLong = arguments[2].integer != 0;
  if (object is null) {
    throw machine.raised("NumberFormatException", "Cannot parse null string");
  }
  const text = object.text;

  RaisedException invalid() {
    return machine.raised("NumberFormatException", "For input string: \"" ~ text.toUtf8 ~ "\""
        ~ (radix == 10 ? "" : " under radix " ~ radix.to!string));
  }

  if (radix < 2 || radix > 36) {
    throw machine.raised("NumberFormatException", "radix " ~ radix.to!string ~ " is out of range");
  }
  const hasSign = text.length > 0 && (text[0] == '-' || text[0] == '+');
  const isNegative = hasSign && text[0] == '-';
  const digits = text[hasSign .. $];
  if (digits.length == 0) {
    throw invalid;
  }
  const ulong limit = (isLong ? cast(ulong) long.max : int.max) + isNegative;
  ulong value;
  foreach (unit; digits) {
    const digit = unit >= '0' && unit <= '9' ? unit - '0' : unit >= 'a' && unit <= 'z' ? unit - 'a' + 10
      : unit >= 'A' && unit <= 'Z' ? unit - 'A' + 10 : 99;
    if (digit >= radix || value > (limit - digit) / radix) {
      throw invalid;
    }
    value = value * radix + digit;
  }
  return number(isNegative ? 0 - value : value);
}

private Value unsignedText(VirtualMachine machine, Value[] arguments) {
  auto value = cast(ulong) arguments[0].integer;
  const radix = cast(uint) arguments[1].integer;
  wchar[64] buffer;
  size_t start = buffer.length;
  do {
    buffer[--start] = "0123456789abcdefghijklmnopqrstuvwxyz"[cast(size_t)(value % radix)];
    value /= radix;
  } while (value);
  return machine.text(buffer[start .. $].idup);
}

private Value parseDouble(VirtualMachine machine, Value[] arguments) {
  const text = strip!(c => c <= ' ')(textOf(machine, arguments[0]), true, true);
  if (text.length == 0) {
    throw machine.raised("NumberFormatException", "empty String");
  }
  size_t index;
  const isNegative = text[0] == '-';
  if (text[0] == '-' || text[0] == '+') {
    index++;
  }
  if (text[index .. $] == "NaN"w) {
    return Value.of(double.nan);
  }
  if (text[index .. $] == "Infinity"w) {
    return Value.of(isNegative ? -double.infinity : double.infinity);
  }
  char[] plain;
  size_t digits() {
    const start = index;
    while (index < text.length && text[index] >= '0' && text[index] <= '9') {
      plain ~= cast(char) text[index++];
    }
    return index - start;
  }

  size_t count = digits();
  if (index < text.length && text[index] == '.') {
    plain ~= '.';
    index++;
    count += digits();
  }
  bool isValid = count > 0;
  if (isValid && index < text.length && (text[index] == 'e' || text[index] == 'E')) {
    plain ~= 'e';
    index++;
    if (index < text.length && (text[index] == '-' || text[index] == '+')) {
      plain ~= cast(char) text[index++];
    }
    isValid = digits() > 0;
  }
  if (index < text.length && (text[index] == 'd' || text[index] == 'D' || text[index] == 'f' || text[index] == 'F')) {
    index++;
  }
  if (!isValid || index < text.length) {
    throw machine.raised("NumberFormatException", "For input string: \"" ~ text.toUtf8 ~ "\"");
  }
  machine.charge(plain.length);
  const value = parseFloating(plain, false);
  return Value.of(isNegative ? -value : value);
}

private double call(alias operation, T...)(T values) @trusted {
  return operation(values);
}

private Value unary(alias operation)(VirtualMachine machine, Value[] arguments) {
  return Value.of(call!operation(arguments[0].floating));
}

// Arrays

private bool isPrimitiveArray(const HeapObject object) {
  return object.type.isArray && object.type.elementKind < TypeKind.class_;
}

private Value copyElements(VirtualMachine machine, Value[] arguments) {
  auto source = arrayOf(machine, arguments[0]);
  const from = arguments[1].integer;
  auto target = arrayOf(machine, arguments[2]);
  const to_ = arguments[3].integer;
  const count = arguments[4].integer;
  if (!source.type.isArray || !target.type.isArray) {
    throw machine.raised("ArrayStoreException", "arraycopy: " ~ (source.type.isArray ? "destination" : "source")
        ~ " type " ~ (source.type.isArray ? target : source).type.qualifiedName ~ " is not an array");
  }
  if ((isPrimitiveArray(source) || isPrimitiveArray(target)) && source.type !is target.type) {
    throw machine.raised("ArrayStoreException", "arraycopy: type mismatch: can not copy " ~ source.type.name ~ " into "
        ~ target.type.name);
  }

  void check(string name, long start, HeapObject array) {
    const kind = isPrimitiveArray(array) ? array.type.name[0 .. $ - 2] : "object array";
    const place = " out of bounds for " ~ kind ~ "[" ~ array.slots.length.to!string ~ "]";
    if (start < 0) {
      throw machine.raised("ArrayIndexOutOfBoundsException", "arraycopy: " ~ name ~ " index " ~ start.to!string ~ place);
    }
    if (count >= 0 && start + count > array.slots.length) {
      throw machine.raised("ArrayIndexOutOfBoundsException", "arraycopy: last " ~ name ~ " index "
          ~ (start + count).to!string ~ place);
    }
  }

  check("source", from, source);
  check("destination", to_, target);
  if (count < 0) {
    throw machine.raised("ArrayIndexOutOfBoundsException", "arraycopy: length " ~ count.to!string ~ " is negative");
  }
  machine.charge(count / 16);
  const start = cast(size_t) from;
  const position = cast(size_t) to_;
  if (source.type is target.type || isPrimitiveArray(source)) {
    if (source is target && position > start) {
      foreach_reverse (i; 0 .. cast(size_t) count) {
        target.slots[position + i] = source.slots[start + i];
      }
    } else {
      foreach (i; 0 .. cast(size_t) count) {
        target.slots[position + i] = source.slots[start + i];
      }
    }
    return Value.init;
  }
  auto element = machine.classNumber(target.type.element);
  foreach (i; 0 .. cast(size_t) count) {
    auto value = source.slots[start + i];
    if (value.object !is null && !machine.isInstance(value.object, element)) {
      throw machine.raised("ArrayStoreException", "arraycopy: element type mismatch: can not cast one of the elements of "
          ~ source.type.name ~ " to the type of the destination array, " ~ element.qualifiedName);
    }
    target.slots[position + i] = value;
  }
  return Value.init;
}

private Value copyRange(VirtualMachine machine, Value[] arguments) {
  auto source = arrayOf(machine, arguments[0]);
  const start = arguments[1].integer;
  const end = arguments[2].integer;
  if (start > end) {
    // copyOf() always starts at 0
    if (start == 0) {
      throw machine.raised("NegativeArraySizeException", end.to!string);
    }
    throw machine.raised("IllegalArgumentException", start.to!string ~ " > " ~ end.to!string);
  }
  if (start < 0 || start > source.slots.length) {
    throw machine.raised("ArrayIndexOutOfBoundsException", "Array index out of range: " ~ start.to!string);
  }
  auto result = machine.newArray(source.type, end - start);
  const last = end < source.slots.length ? cast(size_t) end : source.slots.length;
  const count = last - cast(size_t) start;
  result.object.slots[0 .. count] = source.slots[cast(size_t) start .. last];
  return result;
}

private Value sortRange(VirtualMachine machine, Value[] arguments) {
  import std.algorithm : sort;

  auto array = arrayOf(machine, arguments[0]);
  auto slots = array.slots[cast(size_t) arguments[1].integer .. cast(size_t) arguments[2].integer];
  size_t depth = 1;
  while (slots.length >> depth) {
    depth++;
  }
  machine.charge(slots.length * depth / 4);
  if (array.type.elementKind == TypeKind.float_ || array.type.elementKind == TypeKind.double_) {
    // -0.0 is smaller than 0.0, and NaN is the greatest number
    static bool isLess(Value x, Value y) {
      if (x.floating < y.floating) {
        return true;
      }
      if (x.floating > y.floating) {
        return false;
      }
      const isNumber = x.floating == x.floating;
      const isOtherNumber = y.floating == y.floating;
      return isNumber && isOtherNumber ? x.integer < y.integer : isNumber && !isOtherNumber;
    }

    slots.sort!isLess;
  } else {
    slots.sort!((x, y) => x.integer < y.integer);
  }
  return Value.init;
}

private Value fillRange(VirtualMachine machine, Value[] arguments) {
  auto array = arrayOf(machine, arguments[0]);
  const start = cast(size_t) arguments[1].integer;
  const end = cast(size_t) arguments[2].integer;
  auto value = arguments[3];
  if (isPrimitiveArray(array)) {
    value = (cast(BoxObject) value.object).value;
  } else if (value.object !is null && !machine.isInstance(value.object, machine.classNumber(array.type.element))) {
    throw machine.raised("ArrayStoreException", value.object.type.qualifiedName);
  }
  machine.charge((end - start) / 16);
  array.slots[start .. end] = value;
  return Value.init;
}

private Value equalElements(VirtualMachine machine, Value[] arguments) {
  auto x = arguments[0].object;
  auto y = arguments[1].object;
  if (x is y) {
    return boolean(true);
  }
  if (x is null || y is null || x.type !is y.type || !isPrimitiveArray(x) || x.slots.length != y.slots.length) {
    return boolean(false);
  }
  machine.charge(x.slots.length / 4);
  foreach (i, slot; x.slots) {
    if (slot.integer != y.slots[i].integer) {
      return boolean(false);
    }
  }
  return boolean(true);
}

private Value arrayText(VirtualMachine machine, Value[] arguments) {
  auto array = arrayOf(machine, arguments[0]);
  if (!isPrimitiveArray(array)) {
    return Value.init;
  }
  auto result = TextCollector(machine);
  result.put("["w);
  foreach (i, slot; array.slots) {
    if (i > 0) {
      result.put(", "w);
    }
    result.put(primitiveText(array.type.elementKind, slot.integer, slot.floating));
  }
  result.put("]"w);
  machine.charge(array.slots.length * (array.type.elementKind >= TypeKind.float_ ? floatTextCost : 2));
  return result.finish;
}
