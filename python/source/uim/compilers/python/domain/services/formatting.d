module uim.compilers.python.domain.services.formatting;

import std.array : appender, replicate;
import std.conv : to;
import std.format : format;
import std.math : isInfinity, isNaN, signbit;
import std.string : indexOf, toUpper;
import std.utf : decode;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.attributes;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.natives;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.subscripts;
import uim.compilers.python.domain.services.texts;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Parsed form of [[fill]align][sign][#][0][width][grouping][.precision][type]
private struct Specification {
  dchar fill = ' ';
  char alignment = 0;
  char sign = '-';
  bool isAlternate;
  size_t width;
  char grouping = 0;
  int precision = -1;
  size_t minimumDigits; /// Precision of integers in the old notation
  char type = 0;
}

private Specification parseSpecification(VirtualMachine machine, string text, Value value) {
  Specification result;
  size_t position;
  bool isAlignment(size_t at) {
    return at < text.length && (text[at] == '<' || text[at] == '>' || text[at] == '=' || text[at] == '^');
  }
  size_t number() {
    size_t parsed;
    while (position < text.length && text[position] >= '0' && text[position] <= '9') {
      parsed = parsed * 10 + (text[position++] - '0');
      machine.checkTextSize(parsed);
    }
    return parsed;
  }

  bool hasFill;
  if (text.length) {
    size_t next;
    const first = decode(text, next);
    if (isAlignment(next)) {
      result.fill = first;
      hasFill = true;
      result.alignment = text[next];
      position = next + 1;
    } else if (isAlignment(0)) {
      result.alignment = text[0];
      position = 1;
    }
  }
  if (position < text.length && (text[position] == '+' || text[position] == '-' || text[position] == ' ')) {
    result.sign = text[position++];
  }
  if (position < text.length && text[position] == '#') {
    result.isAlternate = true;
    position++;
  }
  if (position < text.length && text[position] == '0') {
    if (!hasFill) {
      result.fill = '0';
    }
    if (result.alignment == 0) {
      result.alignment = value.isText ? '<' : '=';
    }
    position++;
  }
  result.width = number();
  if (position < text.length && (text[position] == ',' || text[position] == '_')) {
    result.grouping = text[position++];
  }
  if (position < text.length && text[position] == '.') {
    position++;
    const start = position;
    const precision = number();
    if (position == start) {
      throw valueError("Format specifier missing precision");
    }
    result.precision = cast(int) precision;
  }
  if (position < text.length) {
    result.type = text[position++];
  }
  if (position < text.length) {
    throw valueError("Invalid format specifier '" ~ text ~ "' for object of type '" ~ typeName(value) ~ "'");
  }
  return result;
}

/// format(value, specification)
string formatValue(VirtualMachine machine, Value value, string specification) {
  if (value.kind == ValueKind.instance) {
    auto special = findSpecial(value, "__format__");
    if (!special.isUndefined) {
      return machine.toText(machine.callSpecial(value, special, machine.text(specification)));
    }
  }
  if (specification.length == 0) {
    return machine.toText(value);
  }
  if (!value.isText && !value.isNumber) {
    throw typeError("unsupported format string passed to " ~ typeName(value) ~ ".__format__");
  }

  auto options = machine.parseSpecification(specification, value);
  RaisedException unknown() {
    return valueError("Unknown format code '" ~ options.type ~ "' for object of type '" ~ typeName(value) ~ "'");
  }
  if (value.isText) {
    if (options.type != 0 && options.type != 's') {
      throw unknown();
    }
    if (options.alignment == '=') {
      throw valueError("'=' alignment not allowed in string format specifier");
    }
    auto text = value.as!TextObject;
    const content = options.precision >= 0 && options.precision < text.length ? text.slice(0, options.precision) : text.text;
    return pad(content, options, '<');
  }

  switch (options.type) {
    case 0:
      if (value.kind == ValueKind.boolean && options.grouping == 0 && options.precision < 0) {
        return pad(machine.toText(value), options, '<');
      }
      break;
    case 'e', 'E', 'f', 'F', 'g', 'G', '%':
      value = Value(toFloat(value));
      break;
    case 'd', 'b', 'o', 'x', 'X', 'c', 'n':
      if (value.kind == ValueKind.floating && options.type != 'n') {
        throw unknown();
      }
      break;
    default:
      throw unknown();
  }
  return value.kind == ValueKind.floating ? machine.formatFloat(value.floating, options) : machine.formatInteger(value, options);
}

private string formatInteger(VirtualMachine machine, Value value, Specification options) {
  if (options.precision >= 0) {
    throw valueError("Precision not allowed in integer format specifier");
  }
  if (options.type == 'c') {
    return pad(symbolText(value), options, '<');
  }
  if (options.grouping == ',' && options.type != 0 && options.type != 'd') {
    throw valueError("Cannot specify ',' with '" ~ options.type ~ "'.");
  }
  const base = options.type == 'b' ? 2 : options.type == 'o' ? 8 : options.type == 'x' || options.type == 'X' ? 16 : 10;
  if (value.kind == ValueKind.bigInteger) {
    machine.charge(costOf(value, value) * 8);
  }
  string digits = integerToText(value, base);
  const isNegative = digits[0] == '-';
  if (isNegative) {
    digits = digits[1 .. $];
  }
  if (digits.length < options.minimumDigits) {
    digits = "0".replicate(options.minimumDigits - digits.length) ~ digits;
  }
  string prefix;
  if (options.isAlternate && base != 10) {
    prefix = "0" ~ options.type;
  }
  if (options.type == 'X') {
    digits = digits.toUpper;
  }
  return assemble(isNegative, prefix, digits, null, base == 10 ? 3 : 4, options);
}

private string formatFloat(VirtualMachine machine, double value, Specification options) {
  const isNegative = signbit(value) && !isNaN(value);
  if (isNegative) {
    value = -value;
  }
  if (options.precision > 1100) {
    // More digits are always zero, but writing them takes time
    machine.charge(options.precision / 8);
  }
  string text;
  const isUpper = options.type == 'E' || options.type == 'F' || options.type == 'G';
  const type = options.type | 0x20;
  if (isNaN(value) || isInfinity(value)) {
    text = isNaN(value) ? "nan" : "inf";
  } else if (options.type == 0 && options.precision < 0) {
    text = floatToText(value);
  } else if (options.type == 0) {
    text = formatShort(value, options.precision == 0 ? 1 : options.precision, options.isAlternate);
  } else if (options.type == '%') {
    text = format("%.*f", options.precision < 0 ? 6 : options.precision, value * 100);
  } else if (type == 'f') {
    text = format("%.*f", options.precision < 0 ? 6 : options.precision, value);
  } else if (type == 'e') {
    text = format("%.*e", options.precision < 0 ? 6 : options.precision, value);
  } else {
    text = formatGeneral(value, options.precision < 0 ? 6 : options.precision == 0 ? 1 : options.precision, options.isAlternate);
  }
  if (options.isAlternate && text.indexOf('.') < 0 && !isNaN(value) && !isInfinity(value)) {
    const exponent = text.indexOf('e');
    text = exponent < 0 ? text ~ "." : text[0 .. exponent] ~ "." ~ text[exponent .. $];
  }
  if (isUpper) {
    text = text.toUpper;
  }

  size_t integral;
  while (integral < text.length && text[integral] >= '0' && text[integral] <= '9') {
    integral++;
  }
  return assemble(isNegative, null, text[0 .. integral], text[integral .. $] ~ (options.type == '%' ? "%" : ""), 3, options);
}

/// Without a type, at least one digit follows the point unless an exponent is used.
private string formatShort(double value, int precision, bool keepZeros) {
  const exponent = value == 0 ? 0 : exponentOf(value, precision);
  if (exponent < -4 || exponent >= precision - 1) {
    const text = format("%.*e", precision - 1, value);
    return keepZeros ? text : trimZeros(text);
  }
  const text = formatGeneral(value, precision, keepZeros);
  return text.indexOf('.') < 0 ? text ~ ".0" : text;
}

private int exponentOf(double value, int precision) {
  const text = format("%.*e", precision - 1, value);
  return text[text.indexOf('e') + 1 .. $].to!int;
}

/// Notation of `%g`
private string formatGeneral(double value, int precision, bool keepZeros) {
  const exponent = value == 0 ? 0 : exponentOf(value, precision);
  const text = exponent < -4 || exponent >= precision ? format("%.*e", precision - 1, value)
    : format("%.*f", precision - 1 - exponent, value);
  return keepZeros ? text : trimZeros(text);
}

private string trimZeros(string text) {
  import std.string : stripRight;

  const split = text.indexOf('e');
  const mantissa = split < 0 ? text : text[0 .. split];
  if (mantissa.indexOf('.') < 0) {
    return text;
  }
  return mantissa.stripRight("0").stripRight(".") ~ (split < 0 ? "" : text[split .. $]);
}

/// Combine sign, digits and separators, then fill up to the width.
private string assemble(bool isNegative, string prefix, string digits, string rest, int groupSize, Specification options) {
  const sign = isNegative ? "-" : options.sign == '-' ? "" : options.sign == '+' ? "+" : " ";
  const isZeroFilled = options.fill == '0' && options.alignment == '=';
  if (options.grouping) {
    if (isZeroFilled) {
      // The zeros are grouped as well
      const available = cast(long) options.width - cast(long)(sign.length + prefix.length + rest.length);
      size_t count = digits.length;
      while (cast(long)(count + (count - 1) / groupSize) < available) {
        count++;
      }
      digits = "0".replicate(count - digits.length) ~ digits;
    }
    auto grouped = appender!string;
    foreach (i, digit; digits) {
      if (i > 0 && (digits.length - i) % groupSize == 0) {
        grouped ~= options.grouping;
      }
      grouped ~= digit;
    }
    digits = grouped.data;
  }
  const body = digits ~ rest;
  if (options.alignment == '=') {
    const length = sign.length + prefix.length + body.length;
    return sign ~ prefix ~ filling(options.fill, options.width > length ? options.width - length : 0) ~ body;
  }
  return pad(sign ~ prefix ~ body, options, '>');
}

private string pad(string text, Specification options, char fallback) {
  return alignText(text, options.width, options.fill, options.alignment ? options.alignment : fallback);
}

/// Fill a text up to the given width. The alignment is one of `<`, `>` and `^`.
string alignText(string text, size_t width, dchar fill, char alignment) {
  const length = countCodePoints(text);
  if (length >= width) {
    return text;
  }
  const missing = width - length;
  const before = alignment == '<' ? 0 : alignment == '^' ? missing / 2 : missing;
  return filling(fill, before) ~ text ~ filling(fill, missing - before);
}

private string filling(dchar fill, size_t count) {
  return [fill].to!string.replicate(count);
}

/// One character text with the given code point
string symbolText(Value code) {
  import std.utf : isValidDchar;

  if (!code.isInteger || code.integer < 0 || code.integer > 0x10FFFF) {
    throw valueError("chr() arg not in range(0x110000)");
  }
  if (!isValidDchar(cast(dchar) code.integer)) {
    throw valueError("Surrogate characters are not supported");
  }
  return [cast(dchar) code.integer].to!string;
}

/// text % arguments
string formatPercent(VirtualMachine machine, string text, Value arguments) {
  auto output = appender!string;
  Value[] values = arguments.kind == ValueKind.tuple ? arguments.as!TupleObject.items : [arguments];
  size_t used;
  bool usesNames;
  Value next() {
    if (used >= values.length) {
      throw typeError("not enough arguments for format string");
    }
    return values[used++];
  }

  size_t position;
  while (position < text.length) {
    const mark = text.indexOf('%', position);
    if (mark < 0) {
      output ~= text[position .. $];
      break;
    }
    output ~= text[position .. mark];
    position = mark + 1;

    Value value;
    if (position < text.length && text[position] == '(') {
      const end = text.indexOf(')', position);
      if (end < 0) {
        throw valueError("incomplete format key");
      }
      if (arguments.kind != ValueKind.dictionary) {
        throw typeError("format requires a mapping");
      }
      value = machine.getItem(arguments, machine.text(text[position + 1 .. end]));
      usesNames = true;
      position = end + 1;
    }
    Specification options;
    options.alignment = '>';
    for (; position < text.length; position++) {
      const flag = text[position];
      if (flag == '-') {
        options.alignment = '<';
      } else if (flag == '0' && options.alignment != '<') {
        options.fill = '0';
        options.alignment = '=';
      } else if (flag == '+' || (flag == ' ' && options.sign != '+')) {
        options.sign = flag;
      } else if (flag == '#') {
        options.isAlternate = true;
      } else if (flag != ' ' && flag != '0') {
        break;
      }
    }
    if (options.alignment == '<') {
      options.fill = ' ';
    }
    long number() {
      long parsed;
      if (position < text.length && text[position] == '*') {
        position++;
        parsed = machine.toIndex(next());
        machine.checkTextSize(parsed < 0 ? -parsed : parsed);
        return parsed;
      }
      while (position < text.length && text[position] >= '0' && text[position] <= '9') {
        parsed = parsed * 10 + (text[position++] - '0');
        machine.checkTextSize(parsed);
      }
      return parsed;
    }
    const width = number();
    if (width < 0) {
      options.alignment = '<';
      options.fill = ' ';
    }
    options.width = width < 0 ? -width : width;
    if (position < text.length && text[position] == '.') {
      position++;
      const precision = number();
      options.precision = precision < 0 ? 0 : cast(int) precision;
    }
    if (position >= text.length) {
      throw valueError("incomplete format");
    }
    const type = text[position++];
    if (type == '%') {
      output ~= '%';
      continue;
    }
    if (value.isUndefined) {
      value = next();
    }
    options.type = type;
    switch (type) {
      case 's', 'r', 'a':
        string content = type == 's' ? machine.toText(value) : machine.represent(value);
        if (type == 'a') {
          content = escapeNonAscii(content);
        }
        if (options.precision >= 0) {
          auto object = new TextObject(content);
          content = object.length > options.precision ? object.slice(0, options.precision) : content;
        }
        output ~= alignText(content, options.width, ' ', options.alignment == '<' ? '<' : '>');
        break;
      case 'c':
        output ~= alignText(value.isText ? value.as!TextObject.text : symbolText(value), options.width, ' ',
          options.alignment == '<' ? '<' : '>');
        break;
      case 'd', 'i', 'u', 'x', 'X', 'o':
        if (!value.isNumber || (value.kind == ValueKind.floating && (type == 'x' || type == 'X' || type == 'o'))) {
          throw typeError("%" ~ type ~ " format: a real number is required, not " ~ typeName(value));
        }
        if (value.kind == ValueKind.floating) {
          value = truncate(value.floating);
        }
        if (type == 'i' || type == 'u') {
          options.type = 'd';
        }
        options.minimumDigits = options.precision < 0 ? 0 : options.precision;
        options.precision = -1;
        output ~= machine.formatInteger(value, options);
        break;
      case 'e', 'E', 'f', 'F', 'g', 'G':
        if (!value.isNumber) {
          throw typeError("must be real number, not " ~ typeName(value));
        }
        output ~= machine.formatFloat(toFloat(value), options);
        break;
      default:
        throw valueError("unsupported format character '" ~ type ~ "'");
    }
    machine.checkTextSize(output.data.length);
  }
  if (used < values.length && !usesNames && arguments.kind != ValueKind.dictionary) {
    throw typeError("not all arguments converted during string formatting");
  }
  return output.data;
}

/// text.format(...)
string formatMethod(VirtualMachine machine, string text, Arguments arguments, int depth = 0) {
  size_t automatic;
  return machine.formatFields(text, arguments, automatic, 0);
}

private string formatFields(VirtualMachine machine, string text, Arguments arguments, ref size_t automatic, int depth) {
  if (depth > 1) {
    throw valueError("Max string recursion exceeded");
  }
  auto output = appender!string;
  size_t position;
  while (position < text.length) {
    const c = text[position];
    if (c != '{' && c != '}') {
      size_t end = position;
      while (end < text.length && text[end] != '{' && text[end] != '}') {
        end++;
      }
      output ~= text[position .. end];
      position = end;
      continue;
    }
    if (position + 1 < text.length && text[position + 1] == c) {
      output ~= c;
      position += 2;
      continue;
    }
    if (c == '}') {
      throw valueError("Single '}' encountered in format string");
    }

    int braces = 1;
    size_t end = position + 1;
    while (end < text.length && braces > 0) {
      braces += text[end] == '{' ? 1 : text[end] == '}' ? -1 : 0;
      end++;
    }
    if (braces > 0) {
      throw valueError(end == position + 1 ? "Single '{' encountered in format string" : "expected '}' before end of string");
    }
    string field = text[position + 1 .. end - 1];
    position = end;

    string specification;
    const colon = field.indexOf(':');
    if (colon >= 0) {
      specification = field[colon + 1 .. $];
      field = field[0 .. colon];
    }
    char conversion = 0;
    if (field.length >= 2 && field[$ - 2] == '!') {
      conversion = field[$ - 1];
      field = field[0 .. $ - 2];
    }
    auto value = machine.findField(field, arguments, automatic);
    if (specification.indexOf('{') >= 0) {
      specification = machine.formatFields(specification, arguments, automatic, depth + 1);
    }
    switch (conversion) {
      case 0: break;
      case 's': value = machine.text(machine.toText(value)); break;
      case 'r': value = machine.text(machine.represent(value)); break;
      case 'a': value = machine.text(escapeNonAscii(machine.represent(value))); break;
      default: throw valueError("Unknown conversion specifier '" ~ conversion ~ "'");
    }
    output ~= machine.formatValue(value, specification);
    machine.checkTextSize(output.data.length);
  }
  return output.data;
}

/// Evaluate a field name such as `0.name[key]`.
private Value findField(VirtualMachine machine, string field, Arguments arguments, ref size_t automatic) {
  import std.algorithm : all;
  import std.ascii : isDigit;

  size_t end;
  while (end < field.length && field[end] != '.' && field[end] != '[') {
    end++;
  }
  const name = field[0 .. end];
  Value value;
  if (name.length == 0 || name.all!isDigit) {
    if (name.length > 9) {
      throw valueError("Too many decimal digits in format string");
    }
    const index = name.length ? name.to!size_t : automatic++;
    if (index >= arguments.count) {
      throw indexError("Replacement index " ~ index.to!string ~ " out of range for positional args tuple");
    }
    value = arguments[index];
  } else {
    value = arguments.named(name, Value.init);
    if (value.isUndefined) {
      throw keyError(machine.text(name));
    }
  }
  while (end < field.length) {
    const isIndex = field[end] == '[';
    size_t next = end + 1;
    while (next < field.length && (isIndex ? field[next] != ']' : field[next] != '.' && field[next] != '[')) {
      next++;
    }
    const part = field[end + 1 .. next];
    if (part.length == 0 || (isIndex && next >= field.length)) {
      throw valueError("Empty attribute in format string");
    }
    if (isIndex) {
      value = machine.getItem(value, part.all!isDigit && part.length < 10 ? Value(part.to!long) : machine.text(part));
      next++;
    } else {
      auto found = machine.findAttribute(value, part);
      if (found.isUndefined) {
        throw missingAttribute(value, part);
      }
      value = found;
    }
    end = next;
  }
  return value;
}
