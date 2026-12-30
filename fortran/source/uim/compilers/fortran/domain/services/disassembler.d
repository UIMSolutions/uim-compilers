module uim.compilers.fortran.domain.services.disassembler;

import std.array : appender;
import std.format : format, formattedWrite;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.services.formatter;
import uim.compilers.fortran.domain.services.intrinsics;
import uim.compilers.fortran.domain.types;

@safe:

/// Human-readable listing of a compiled program.
string disassemble(const Bytecode program) {
  auto output = appender!string;
  uint line;
  size_t next = 1;
  foreach (address, instruction; program.code) {
    if (next < program.procedures.length && program.procedures[next].entry == address) {
      output.formattedWrite("\n%s:\n", program.procedures[next].name);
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

private string slotName(int slot) {
  return slot == noSlot ? "none" : slot >= 0 ? format("global %s", slot) : format("local %s", ~slot);
}

private string describe(const Bytecode program, Instruction instruction) {
  const a = instruction.a;
  const b = instruction.b;
  const c = instruction.c;
  switch (instruction.opcode) {
    case Opcode.pushConstant:
      const constant = program.constants[a];
      return constant.type == DataType.text ? format("%(%s%)", [constant.value.text]) : toText(constant);
    case Opcode.loadGlobal, Opcode.storeGlobal, Opcode.loadLocal, Opcode.storeLocal, Opcode.fitText:
      return format("%s", a);
    case Opcode.loadElement, Opcode.storeElement, Opcode.declareArray, Opcode.allocateArray, Opcode.viewArray,
      Opcode.viewAssumed:
      return format("%s, rank %s", slotName(a), b);
    case Opcode.loadSection:
      return format("%s, rank %s, into %s", slotName(a), b, slotName(c));
    case Opcode.storeSection:
      return format("%s, rank %s, shape of %s", slotName(a), b, slotName(c));
    case Opcode.fillSection:
      return format("%s, rank %s", slotName(a), b);
    case Opcode.loadLinear:
      return format("%s, index %s", slotName(a), b);
    case Opcode.deallocateArray, Opcode.fillArray, Opcode.arraySize, Opcode.arrayExtent, Opcode.isAllocated,
      Opcode.randomArray, Opcode.buildArray, Opcode.pushArray, Opcode.writeArray:
      return slotName(a);
    case Opcode.arrayBound:
      return format("%s, %s", slotName(a), b ? "upper" : "lower");
    case Opcode.conform:
      return format("%s, %s", slotName(a), slotName(b));
    case Opcode.buildStore:
      return format("%s, shape of %s", slotName(a), slotName(c));
    case Opcode.buildReduce:
      return format("%s", cast(Reduction) a);
    case Opcode.compare:
      return format("%s, %s", cast(Comparison) a, displayName(cast(DataType) b));
    case Opcode.intrinsic:
      return format("%s, %s", intrinsics[a].name, b);
    case Opcode.jump, Opcode.jumpIfFalse, Opcode.jumpIfTrue:
      return format("%04d", c);
    case Opcode.jumpCompare:
      return format("%04d, %s, %s", c, cast(Comparison) a, displayName(cast(DataType) b));
    case Opcode.doInit, Opcode.doNext:
      return format("%04d, %s", c, slotName(b));
    case Opcode.call:
      return program.procedures[a].name;
    case Opcode.writeStart, Opcode.readStart:
      return a ? "from stack" : null;
    case Opcode.writeItem, Opcode.readItem:
      return displayName(cast(DataType) a);
    case Opcode.writeEnd:
      return format("%s", cast(WriteTarget) a);
    default:
      return null;
  }
}
