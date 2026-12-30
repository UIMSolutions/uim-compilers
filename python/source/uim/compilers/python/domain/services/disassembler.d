module uim.compilers.python.domain.services.disassembler;

import std.array : Appender, join;
import std.format : format, formattedWrite;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.conversions;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.types;

@safe:

/// Human-readable listing of a compiled program.
string disassemble(Bytecode program) {
  Appender!string output;
  list(program, program.main, null, output);
  return output.data;
}

private void list(Bytecode program, Code code, string prefix, ref Appender!string output) {
  uint line;
  foreach (address, instruction; code.instructions) {
    const isNewLine = code.lines[address] != line;
    line = code.lines[address];
    const operands = describe(program, code, instruction);
    output.formattedWrite("%5s  %04d  %s%s\n", isNewLine ? format("%s", line) : "", address,
      operands.length ? format("%-17s", instruction.opcode) : format("%s", instruction.opcode), operands);
  }
  foreach (child; code.children) {
    const name = prefix ~ child.name;
    output.formattedWrite("\n%s:\n", name);
    list(program, child, name ~ ".", output);
  }
}

private string describe(Bytecode program, Code code, Instruction instruction) {
  const a = instruction.a;
  const b = instruction.b;
  switch (instruction.opcode) with (Opcode) {
    case pushConstant: return describe(code.constants[a]);
    case loadLocal, storeLocal, deleteLocal, withEnter: return code.locals[a].length ? code.locals[a] : format("#%s", a);
    case loadCell, storeCell, deleteCell: return code.cells[a];
    case loadGlobal, storeGlobal, deleteGlobal: return program.globals[a];
    case loadNamespace: return format("%s, %04d", code.names[a], b);
    case storeNamespace, deleteNamespace, loadAttribute, storeAttribute, deleteAttribute, loadMethod, importModule:
      return code.names[a];
    case binary: return format("%s%s", cast(BinaryOperator) a, b ? ", in place" : "");
    case unary: return format("%s", cast(UnaryOperator) a);
    case compare: return format("%s", cast(Comparison) a);
    case jump, jumpIfFalse, jumpIfTrue, jumpIfFalseOrPop, jumpIfTrueOrPop, forNext, setupTry, pushAddress:
      return format("%04d", a);
    case jumpUnless: return format("%04d, %s", a, cast(Comparison) b);
    case withExit: return format("#%s, %04d", a, b);
    case buildList, buildTuple, buildSet, buildDictionary, buildText, listAppend, setAdd, dictionarySet, unpack, raise:
      return format("%s", a);
    case unpackStar: return format("%s, %s", a, b);
    case makeFunction, makeClass: return code.children[a].name;
    case call, callMethod: return b >= 0 ? format("%s, %s", a, code.keywords[b].join(" ")) : format("%s", a);
    default: return null;
  }
}

private string describe(Value value) {
  switch (value.kind) with (ValueKind) {
    case none: return "None";
    case ellipsis: return "Ellipsis";
    case boolean: return value.integer ? "True" : "False";
    case floating: return floatToText(value.floating);
    case text: return quote(value.as!TextObject.text);
    default: return integerToText(value);
  }
}
