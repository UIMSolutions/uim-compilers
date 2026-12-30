module uim.compilers.cobol.domain.services.disassembler;

import std.array : appender;
import std.conv : to;
import std.format : format, formattedWrite;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.services.functions;
import uim.compilers.cobol.domain.types;

@safe:

/// Human-readable listing of a compiled program.
string disassemble(const Bytecode program) {
  auto output = appender!string;
  uint line;
  size_t next;
  foreach (address, instruction; program.code) {
    while (next < program.procedures.length && program.procedures[next].entry == address) {
      output.formattedWrite("%s%s:\n", next ? "\n" : "", program.procedures[next].name);
      next++;
    }
    const isNewLine = program.lines[address] != line;
    line = program.lines[address];
    const operands = describe(program, instruction);
    output.formattedWrite("%5s  %04d  %s%s\n", isNewLine ? format("%s", line) : "", address,
      operands.length ? format("%-18s", instruction.opcode) : format("%s", instruction.opcode), operands);
  }
  return output.data;
}

private string nameOf(const Bytecode program, int field) {
  return field < 0 ? "text" : program.fields[field].name.length ? program.fields[field].name
    : format("#%s", field);
}

private string quote(const Bytecode program, int text) {
  return format("%(%s%)", [program.texts[text].to!string]);
}

private string describe(const Bytecode program, Instruction instruction) {
  const a = instruction.a;
  const b = instruction.b;
  const c = instruction.c;
  switch (instruction.opcode) {
    case Opcode.pushNumber:
      return program.numbers[a].toString;
    case Opcode.pushText, Opcode.fill:
      return quote(program, a);
    case Opcode.locate, Opcode.loadItem:
      return b ? format("%s + %s", nameOf(program, a), b) : nameOf(program, a);
    case Opcode.storeItem, Opcode.storeNumber:
      return format("%s%s%s", nameOf(program, a), b ? format(" + %s", b) : "", c ? ", rounded" : "");
    case Opcode.index, Opcode.loadNumber, Opcode.loadDigits, Opcode.loadDisplay, Opcode.moveNumber, Opcode.moveText,
      Opcode.initialize, Opcode.resetStorage, Opcode.tableSize:
      return nameOf(program, a);
    case Opcode.truncate, Opcode.loadSlot, Opcode.storeSlot, Opcode.loadTextSlot, Opcode.storeTextSlot,
      Opcode.display, Opcode.inspectTally, Opcode.inspectReplace:
      return format("%s", a);
    case Opcode.jump, Opcode.jumpIfFlag, Opcode.perform:
      return format("%04d", c);
    case Opcode.jumpNumbers, Opcode.jumpTexts:
      return format("%04d, %s", c, cast(Comparison) a);
    case Opcode.jumpFill:
      return format("%04d, %s, %s", c, cast(Comparison) a, quote(program, b));
    case Opcode.jumpClass, Opcode.jumpNoClass:
      return format("%04d, %s", c, cast(ClassKind) a);
    case Opcode.countDown:
      return format("%04d, %s", c, a);
    case Opcode.unstringNext:
      return format("%04d", c);
    case Opcode.accept:
      return c >= 0 ? format("%s, %04d", nameOf(program, a), c) : nameOf(program, a);
    case Opcode.acceptSystem:
      return format("%s", cast(SystemValue) a);
    case Opcode.call:
      return program.programs[a].name;
    case Opcode.callFunction:
      return format("%s, %s", functions[a].name, b);
    case Opcode.callExternal:
      return c >= 0 ? format("%s, %04d", program.externals[a].name, c) : program.externals[a].name;
    case Opcode.sort:
      return nameOf(program, program.sorts[a].table);
    case Opcode.inspectPhrase:
      return format("%s", cast(InspectKind) a);
    default:
      return null;
  }
}
