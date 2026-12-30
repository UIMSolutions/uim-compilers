module uim.compilers.basic.domain.types.bytecode;

import uim.compilers.basic.domain.enumerations;

@safe:

/// One instruction of the stack machine.
struct Instruction {
  Opcode opcode;
  int a;
  int b;
}

/// Item of a DATA statement.
struct DataItem {
  string text;
  bool quoted;
}

/// Frame layout and entry point of a SUB or FUNCTION. Index 0 is the main program.
struct Procedure {
  string name;
  int entry;
  int parameterCount;      /// Scalar parameters, stored in the first locals
  int arrayParameterCount; /// Array parameters, stored in the first local arrays
  int localCount;
  int arrayCount;
  int resultSlot = -1;     /// Local holding the result, -1 for a SUB
}

/// Result of a successful compilation.
struct Bytecode {
  Instruction[] code;
  uint[] lines; /// Source line of every instruction
  double[] numbers;
  string[] texts;
  int[][] jumpTables;
  DataItem[] data;
  Procedure[] procedures;
}
