module uim.compilers.cobol.domain.enumerations.opcode;

/**
 * Instructions of the virtual machine.
 *
 * There are separate stacks for numbers, texts and places. A place is a part of
 * the storage. `a`, `b` and `c` are the operands of an instruction, `c` holds
 * every jump target. "The flag" is set when a statement meets its exceptional
 * condition, such as SIZE ERROR or OVERFLOW.
 */
enum Opcode : ubyte {
  pushNumber,         /// Push numbers[a]
  pushText,           /// Push texts[a]

  locate,             /// Push the place of field a, moved by b characters
  index,              /// Pop a number, move the last place to this element of table a
  slice,              /// Pop a length (if a = 1) and a start, narrow the last place
  sliceText,          /// The same for the last text

  loadItem,           /// Push the number in field a, moved by b characters
  loadNumber,         /// Pop a place, push its number in the format of field a
  loadDigits,         /// Pop a place, push the digits of its number as text
  loadDisplay,        /// Pop a place, push the text that DISPLAY shows for field a
  loadText,           /// Pop a place, push its characters
  numberToText,       /// Pop a number, push it as text

  storeItem,          /// Pop a number into field a, moved by b; c = 1: rounded. May set the flag
  storeNumber,        /// Pop a place and a number, store the result of a calculation; c = 1: rounded
  moveNumber,         /// Pop a place and a number, store it in the format of field a
  moveText,           /// Pop a place and a text, store it in the format of field a
  moveRaw,            /// Pop a place and a text, store it without any conversion
  fill,               /// Pop a place, repeat texts[a] in it
  initialize,         /// Pop a place, INITIALIZE it as field a
  resetStorage,       /// Set field a to its VALUE

  add,
  subtract,
  multiply,
  divide,
  power,
  negate,
  truncate,           /// Drop all but a decimals

  begin,              /// Clear the flag; a = 1: calculations set it instead of failing
  finish,             /// Calculations fail again

  jump,               /// Continue at c
  jumpIfFlag,         /// Continue at c if the flag is set
  jumpNumbers,        /// Pop two numbers, continue at c if Comparison a holds
  jumpTexts,          /// Pop two texts, continue at c if Comparison a holds
  jumpFill,           /// Pop a text, compare it with repeated texts[b], continue at c if Comparison a holds
  jumpClass,          /// Pop a place, continue at c if field b belongs to ClassKind a
  jumpNoClass,        /// The opposite
  loadSlot,           /// Push helper variable a
  storeSlot,          /// Pop into helper variable a
  loadTextSlot,       /// Push helper text a
  storeTextSlot,      /// Pop into helper text a
  countDown,          /// Decrement helper variable a, continue at c if it was positive
  tableSize,          /// Push the current number of elements of table a

  perform,            /// Continue at c, return at the end of procedure a
  procedureEnd,       /// End of procedure a: return if it was performed
  passPlace,          /// Pop a place as argument of the next call
  call,               /// Call programs[a]
  leave,              /// Return from a called program
  stop,
  end,

  display,            /// Pop a texts and print them; b = 1: with a line ending
  accept,             /// Pop a place, read a line into field a. Continue at c at the end of the input (c >= 0)
  acceptSystem,       /// Push SystemValue a as text
  trimText,           /// Remove the trailing blanks of the last text
  callExternal,       /// Pop the arguments of D function a, push its result and the changed arguments.
                      /// Continue at c if it throws (c >= 0)
  callFunction,       /// Call function a with b arguments; c = 1: TRIM LEADING, 2: TRIM TRAILING
  sort,               /// Pop the place of the first element, sort by sorts[a]

  stringStart,        /// Pop a place and a number, start STRING at this position
  stringAppend,       /// Pop a delimiter (if a = 1) and a text, append it
  stringEnd,          /// Push the next position if a = 1

  unstringStart,      /// Pop a text and a number, start UNSTRING at this position
  unstringDelimiter,  /// Pop a text, add it as delimiter; a = 1: ALL
  unstringNext,       /// Push the next part, or continue at c. Without delimiters, it has a characters
  unstringDelimited,  /// Push the delimiter after the last part
  unstringCount,      /// Push the length of the last part
  unstringTally,      /// Push the number of parts
  unstringEnd,        /// Push the next position if a = 1; sets the flag if characters are left

  inspectPhrase,      /// Pop a start or end mark (if b != 0) and the operands of InspectKind a;
                      /// c = 1: with a replacement
  inspectTally,       /// Pop a place, count the a phrases, push the results in reverse order
  inspectReplace,     /// Pop a place, apply the phrases to it
  inspectConvert      /// Pop a place, apply CONVERTING. b != 0: with mark
}

/// Instructions that may continue at `c`.
bool hasTarget(Opcode opcode) @safe pure nothrow @nogc {
  switch (opcode) {
    case Opcode.jump, Opcode.jumpIfFlag, Opcode.jumpNumbers, Opcode.jumpTexts, Opcode.jumpFill, Opcode.jumpClass,
      Opcode.jumpNoClass, Opcode.countDown, Opcode.perform, Opcode.accept, Opcode.unstringNext,
      Opcode.callExternal:
      return true;
    default:
      return false;
  }
}
