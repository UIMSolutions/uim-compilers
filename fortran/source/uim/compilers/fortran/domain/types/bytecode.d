module uim.compilers.fortran.domain.types.bytecode;

import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types.value;

@safe:

/// One instruction of the stack machine.
struct Instruction {
  Opcode opcode;
  int a;
  int b;
  int c;
}

/// Constant with its type, which is only needed to display it.
struct Constant {
  DataType type;
  Value value;
}

/// Static properties of an array variable.
struct ArrayLayout {
  DataType type;
  int textLength = -1; /// Characters of every element, -1 if not CHARACTER
}

/// Frame layout and entry point of a procedure. Index 0 is the main program.
struct Procedure {
  string name;
  int entry;
  int parameterCount;      /// Scalar parameters, stored in the first locals
  int arrayParameterCount; /// Array parameters, stored in the first local arrays
  int localCount;
  ArrayLayout[] arrays;
  int resultSlot = -1;     /// Local holding the result, -1 for a SUBROUTINE
}

/// Result of a successful compilation.
struct Bytecode {
  Instruction[] code;
  uint[] lines;            /// Source line of every instruction
  Constant[] constants;
  int globalCount;
  ArrayLayout[] globalArrays;
  Procedure[] procedures;
}
