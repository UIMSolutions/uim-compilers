module uim.compilers.basic.domain.enumerations.opcode;

/**
 * Instructions of the stack machine.
 *
 * `a` and `b` are the instruction operands. Array slots are encoded as
 * `slot` for globals and `~slot` for locals.
 */
enum Opcode : ubyte {
  pushNumber,      /// Push numbers[a]
  pushText,        /// Push texts[a]
  loadGlobal,      /// Push global a
  loadLocal,       /// Push local a
  storeGlobal,     /// Pop into global a
  storeLocal,      /// Pop into local a
  loadElement,     /// Pop b indexes, push element of array a
  storeElement,    /// Pop value and b indexes, store into array a
  dimArray,        /// Pop b (lower, upper) pairs, allocate array a
  redimArray,      /// Like dimArray, but replaces an existing allocation
  toInteger,       /// Round to a 32 bit integer
  add,
  subtract,
  multiply,
  divide,
  integerDivide,
  modulo,
  power,
  negate,
  concat,
  compareNumbers,  /// a = Comparison
  compareTexts,    /// a = Comparison
  bitAnd,
  bitOr,
  bitXor,
  bitNot,
  jump,            /// Continue at a
  jumpIfFalse,     /// Pop, continue at a when zero
  jumpUnless,      /// Pop two numbers, continue at a unless Comparison b holds
  forTest,         /// Pop step, limit and value, continue at a when finished
  gosub,           /// Call the subroutine at a
  gosubReturn,
  onJump,          /// Pop n, continue at jumpTables[a][n - 1]; b = 1 for GOSUB
  call,            /// Call procedures[a]
  pushArray,       /// Pass array a by reference to the next call
  leave,           /// Return from a procedure
  builtin,         /// Call built-in function a with b arguments
  printNumber,
  printText,
  printZone,       /// Advance to the next print zone
  printNewline,
  printTab,
  printSpaces,
  input,           /// Prompt texts[a], read fields described by texts[b]
  lineInput,       /// Prompt texts[a], push one line
  readNumber,      /// Push the next DATA item
  readText,        /// Push the next DATA item
  restore,         /// Continue reading DATA at item a
  randomize,       /// Pop the random seed
  stop,
  end
}
