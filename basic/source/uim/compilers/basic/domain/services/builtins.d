module uim.compilers.basic.domain.services.builtins;

import uim.compilers.basic.domain.enumerations;

@safe:

/// Built-in functions, in the order of `builtins`.
enum Builtin {
  abs, asc, atn, chr, cint, cos, exp, fix, hex, instr, int_, lcase, left, len, log, ltrim, mid,
  oct, right, rnd, rtrim, sgn, sin, space, sqr, str, string_, tan, timer, trim, ucase, val
}

/// Signature of a built-in function.
struct BuiltinInfo {
  string name;
  string parameters;   /// N = number, S = string, X = either
  size_t minArguments;
  DataType type;
}

immutable BuiltinInfo[] builtins = [
  Builtin.abs: BuiltinInfo("ABS", "N", 1, DataType.number),
  Builtin.asc: BuiltinInfo("ASC", "S", 1, DataType.integer),
  Builtin.atn: BuiltinInfo("ATN", "N", 1, DataType.number),
  Builtin.chr: BuiltinInfo("CHR$", "N", 1, DataType.text),
  Builtin.cint: BuiltinInfo("CINT", "N", 1, DataType.integer),
  Builtin.cos: BuiltinInfo("COS", "N", 1, DataType.number),
  Builtin.exp: BuiltinInfo("EXP", "N", 1, DataType.number),
  Builtin.fix: BuiltinInfo("FIX", "N", 1, DataType.number),
  Builtin.hex: BuiltinInfo("HEX$", "N", 1, DataType.text),
  Builtin.instr: BuiltinInfo("INSTR", "XSS", 2, DataType.integer),
  Builtin.int_: BuiltinInfo("INT", "N", 1, DataType.number),
  Builtin.lcase: BuiltinInfo("LCASE$", "S", 1, DataType.text),
  Builtin.left: BuiltinInfo("LEFT$", "SN", 2, DataType.text),
  Builtin.len: BuiltinInfo("LEN", "S", 1, DataType.integer),
  Builtin.log: BuiltinInfo("LOG", "N", 1, DataType.number),
  Builtin.ltrim: BuiltinInfo("LTRIM$", "S", 1, DataType.text),
  Builtin.mid: BuiltinInfo("MID$", "SNN", 2, DataType.text),
  Builtin.oct: BuiltinInfo("OCT$", "N", 1, DataType.text),
  Builtin.right: BuiltinInfo("RIGHT$", "SN", 2, DataType.text),
  Builtin.rnd: BuiltinInfo("RND", "N", 0, DataType.number),
  Builtin.rtrim: BuiltinInfo("RTRIM$", "S", 1, DataType.text),
  Builtin.sgn: BuiltinInfo("SGN", "N", 1, DataType.integer),
  Builtin.sin: BuiltinInfo("SIN", "N", 1, DataType.number),
  Builtin.space: BuiltinInfo("SPACE$", "N", 1, DataType.text),
  Builtin.sqr: BuiltinInfo("SQR", "N", 1, DataType.number),
  Builtin.str: BuiltinInfo("STR$", "N", 1, DataType.text),
  Builtin.string_: BuiltinInfo("STRING$", "NX", 2, DataType.text),
  Builtin.tan: BuiltinInfo("TAN", "N", 1, DataType.number),
  Builtin.timer: BuiltinInfo("TIMER", "", 0, DataType.number),
  Builtin.trim: BuiltinInfo("TRIM$", "S", 1, DataType.text),
  Builtin.ucase: BuiltinInfo("UCASE$", "S", 1, DataType.text),
  Builtin.val: BuiltinInfo("VAL", "S", 1, DataType.number)
];

/// Index of a built-in function, -1 for other names.
int findBuiltin(string name) pure nothrow @nogc {
  foreach (i, ref info; builtins) {
    if (info.name == name) {
      return cast(int) i;
    }
  }
  return -1;
}

unittest {
  assert(findBuiltin("MID$") == Builtin.mid);
  assert(findBuiltin("VAL") == Builtin.val);
  assert(findBuiltin("NOPE") == -1);
}
