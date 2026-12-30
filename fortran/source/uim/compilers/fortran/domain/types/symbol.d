module uim.compilers.fortran.domain.types.symbol;

import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types.ast;
import uim.compilers.fortran.domain.types.position;

@safe:

enum Intent {
  unspecified,
  in_,
  out_,
  inout_
}

/// Variable or named constant of a program unit.
final class Symbol {
  /// Special values of `textLength`
  enum assumedLength = -1;
  enum deferredLength = -2; /// Every assignment changes the length

  string name;
  Position position;
  DataType type;
  int textLength = 1;
  Bounds[] bounds;
  Intent intent;
  bool isTyped;      /// Has a type declaration
  bool isDummy;
  bool isAllocatable;
  bool isParameter;
  bool isSaved;
  Expression initial;
  Literal constant;  /// Value of a scalar PARAMETER

  bool isGlobal;
  int slot = -1;
  bool isAssigned;
  bool isUsed;
  Position firstUse;

  this(string name, Position position) {
    this.name = name;
    this.position = position;
  }

  int rank() const pure nothrow @nogc {
    return cast(int) bounds.length;
  }

  /// Slot as an instruction operand, see `Opcode`.
  int encodedSlot() const pure nothrow @nogc {
    return isGlobal ? slot : ~slot;
  }
}
