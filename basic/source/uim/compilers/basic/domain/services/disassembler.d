module uim.compilers.basic.domain.services.disassembler;

import std.array : appender;
import std.format : format, formattedWrite;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.services.builtins;
import uim.compilers.basic.domain.types;

@safe:

/// Human-readable listing of a compiled program.
string disassemble(const Bytecode program) {
  auto output = appender!string;
  uint line;
  foreach (address, instruction; program.code) {
    foreach (procedure; program.procedures[1 .. $]) {
      if (procedure.entry == address) {
        output.formattedWrite("\n%s:\n", procedure.name);
      }
    }
    const isNewLine = program.lines[address] != line;
    line = program.lines[address];
    const operands = describe(program, instruction);
    output.formattedWrite("%5s  %04d  %s%s\n", isNewLine ? format("%s", line) : "", address,
      operands.length ? format("%-15s", instruction.opcode) : format("%s", instruction.opcode), operands);
  }
  return output.data;
}

private string describe(const Bytecode program, Instruction instruction) {
  string array() {
    return instruction.a >= 0 ? format("global %s", instruction.a) : format("local %s", ~instruction.a);
  }

  switch (instruction.opcode) {
    case Opcode.pushNumber:
      return format("%.15g", program.numbers[instruction.a]);
    case Opcode.pushText, Opcode.lineInput:
      return format("%(%s%)", [program.texts[instruction.a]]);
    case Opcode.input:
      return format("%(%s, %)", [program.texts[instruction.a], program.texts[instruction.b]]);
    case Opcode.loadGlobal, Opcode.loadLocal, Opcode.storeGlobal, Opcode.storeLocal, Opcode.restore:
      return format("%s", instruction.a);
    case Opcode.loadElement, Opcode.storeElement, Opcode.dimArray, Opcode.redimArray:
      return format("%s, rank %s", array(), instruction.b);
    case Opcode.pushArray:
      return array();
    case Opcode.compareNumbers, Opcode.compareTexts:
      return format("%s", cast(Comparison) instruction.a);
    case Opcode.jump, Opcode.jumpIfFalse, Opcode.forTest, Opcode.gosub:
      return format("%04d", instruction.a);
    case Opcode.jumpUnless:
      return format("%04d, %s", instruction.a, cast(Comparison) instruction.b);
    case Opcode.onJump:
      return format("%(%04d, %)%s", program.jumpTables[instruction.a], instruction.b ? " gosub" : "");
    case Opcode.call:
      return program.procedures[instruction.a].name;
    case Opcode.builtin:
      return format("%s, %s", builtins[instruction.a].name, instruction.b);
    default:
      return null;
  }
}
