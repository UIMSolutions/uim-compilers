module uim.compilers.cobol.domain.types.bytecode;

import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;
import uim.compilers.cobol.domain.types.external;
import uim.compilers.cobol.domain.types.field;

@safe:

struct Instruction {
  Opcode opcode;
  int a;
  int b;
  int c;
}

/// Entry point and arguments of a program. Index 0 is the main program.
struct ProgramInfo {
  string name;
  int entry;
  int[] parameters; /// LINKAGE items of USING
}

/// Operands of a SORT statement.
struct SortInfo {
  int table;
  TableKey[] keys;
}

/// Paragraph or section, only needed for the listing.
struct ProcedureInfo {
  string name;
  int entry;
}

/// Result of a successful compilation.
struct Bytecode {
  Instruction[] code;
  uint[] lines;      /// Source line of every instruction
  Decimal[] numbers;
  dstring[] texts;
  Field[] fields;
  int[] records;     /// Top-level fields with their own storage
  int storageLength;
  int argumentCount;
  int slotCount;
  int textSlotCount;
  ProgramInfo[] programs;
  ProcedureInfo[] procedures;
  SortInfo[] sorts;
  ExternalFunction[] externals;
}
