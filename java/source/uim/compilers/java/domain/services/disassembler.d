module uim.compilers.java.domain.services.disassembler;

import std.algorithm : sort;
import std.array : Appender, array;
import std.format : format, formattedWrite;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.services.texts;
import uim.compilers.java.domain.types;

@safe:

/// Human-readable listing of the methods of a compiled program, without the library.
string disassemble(Bytecode program) {
  Appender!string output;
  foreach (code; program.methods) {
    if (code.isLibrary || code.instructions.length == 0) {
      continue;
    }
    if (output.data.length) {
      output ~= "\n";
    }
    output.formattedWrite("%s:\n", code.name);
    uint line;
    foreach (address, instruction; code.instructions) {
      const isNewLine = code.lines[address] != line;
      line = code.lines[address];
      const operands = describe(program, code, instruction);
      output.formattedWrite("%5s  %04d  %s%s\n", isNewLine ? format("%s", line) : "", address,
        operands.length ? format("%-18s", instruction.opcode) : format("%s", instruction.opcode), operands);
    }
    foreach (handler; code.handlers) {
      output.formattedWrite("       catch %s in %04d-%04d at %04d\n", handler.type < 0 ? "everything"
          : program.classes[handler.type].name, handler.start, handler.end - 1, handler.address);
    }
  }
  return output.data;
}

private string describe(ref Bytecode program, const Code code, Instruction instruction) {
  const a = instruction.a;
  const b = instruction.b;
  switch (instruction.opcode) with (Opcode) {
    case pushConstant: return format("%s", code.constants[a].floating);
    case pushText: return quote(program.texts[a]);
    case pushInteger, loadField, storeField, concatenate: return format("%s", a);
    case loadLocal, storeLocal: return format("#%s", a);
    case incrementLocal: return format("#%s, %s", a, b);
    case loadStatic, storeStatic: return format("%s, %s", program.classes[b].name, a);
    case newArray, buildArray: return format("%s, %s", program.classes[a].name, b);
    case newObject, checkCast, instanceOf, classLiteral: return program.classes[a].name;
    case toText, box: return format("%s", cast(TypeKind) a);
    case compareInteger, compareDouble, compareReference: return format("%s", cast(Comparison) a);
    case jump, jumpIfFalse, jumpIfTrue: return format("%04d", a);
    case jumpInteger, jumpIntegerIf, jumpDouble, jumpDoubleIf, jumpReference, jumpReferenceIf:
      return format("%04d, %s", a, cast(Comparison) b);
    case switchInteger, switchText: return describe(program.tables[a]);
    case invokeStatic, invokeSpecial: return program.methods[a].name;
    case invokeVirtual: return program.selectors[a];
    default: return null;
  }
}

private string describe(const SwitchTable table) {
  string[] cases;
  foreach (key; table.integers.byKey.array.sort) {
    cases ~= format("%s: %04d", key, table.integers[key]);
  }
  foreach (key; table.texts.byKey.array.sort) {
    cases ~= format("%s: %04d", quote(key), table.texts[key]);
  }
  return format("%-(%s, %)%sdefault: %04d", cases, cases.length ? ", " : "", table.otherwise);
}

private string quote(const(wchar)[] text) {
  enum maxLength = 60;
  string result = "\"";
  foreach (c; (text.length > maxLength ? text[0 .. maxLength] : text).toUtf8) {
    switch (c) {
      case '\n': result ~= "\\n"; break;
      case '\t': result ~= "\\t"; break;
      case '\r': result ~= "\\r"; break;
      case '"': result ~= "\\\""; break;
      case '\\': result ~= "\\\\"; break;
      default: result ~= c; break;
    }
  }
  return result ~ (text.length > maxLength ? "...\"" : "\"");
}
