module uim.compilers.python.domain.types.bytecode;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.types.value;

@safe:

/// One instruction of the stack machine.
struct Instruction {
  Opcode opcode;
  int a;
  int b;
}

/**
 * Compiled module, class body or function.
 *
 * Parameters are stored in the first locals: positional ones, keyword-only
 * ones, `*args` and `**kwargs`.
 */
final class Code {
  string name;
  Instruction[] instructions;
  uint[] lines; /// Source line of every instruction
  Value[] constants;
  string[] names;
  string[][] keywords;
  Code[] children;

  string[] locals;    /// Names, empty for internal variables
  string[] cells;     /// Names of the shared variables, own ones first
  int ownCells;
  int[] closure;      /// Cell of the surrounding code for every other cell
  int[2][] capturedParameters; /// Local and cell of parameters used by nested functions

  int positionalOnly;
  int positionalCount;
  int keywordOnlyCount;
  int[] defaultParameters; /// Parameters with a default value
  int restSlot = -1;       /// Local of `*args`
  int keywordSlot = -1;    /// Local of `**kwargs`

  bool isGenerator;
  bool isClassBody;

  int parameterCount() const {
    return positionalCount + keywordOnlyCount;
  }
}

/// Result of a successful compilation.
struct Bytecode {
  Code main;
  string[] globals;
}
