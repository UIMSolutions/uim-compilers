module uim.compilers.fortran.domain.enumerations.opcode;

/**
 * Instructions of the stack machine.
 *
 * `a`, `b` and `c` are the instruction operands, `c` holds every jump target.
 * Slots of arrays and loop variables are encoded as `slot` for globals and
 * `~slot` for locals. Element operations pop their subscripts first, the last
 * one is on top of the stack.
 */
enum Opcode : ubyte {
  pushConstant,     /// Push constants[a]
  loadGlobal,       /// Push global a
  loadLocal,        /// Push local a
  storeGlobal,      /// Pop into global a
  storeLocal,       /// Pop into local a
  drop,             /// Pop a value

  loadElement,      /// Pop b subscripts, push element of array a
  storeElement,     /// Pop b subscripts and a value, store into array a
  loadLinear,       /// Push the element of array a at the zero-based position in local b
  declareArray,     /// Pop b (lower, upper) pairs, allocate array a
  allocateArray,    /// Like declareArray, but fails if the array is allocated
  deallocateArray,  /// Free array a; b = 1: it may be unallocated
  viewArray,        /// Pop b (lower, upper) pairs, reshape the dummy array a; c = 1: last upper bound is open
  viewAssumed,      /// Pop b lower bounds, keep the extents of the dummy array a
  fillArray,        /// Pop a value into all elements of array a
  loadSection,      /// Pop b subscripts as `SubscriptKind` and three values, copy the part of array a into array c
  storeSection,     /// Pop b subscripts, store the list into this part of array a; c = array with the shape or noSlot
  fillSection,      /// Pop b subscripts and a value, store it into this part of array a
  conform,          /// Check that the arrays a and b have the same shape
  arraySize,        /// Push the size of array a
  arrayExtent,      /// Pop a dimension, push the size of array a in it
  arrayBound,       /// Pop a dimension, push the lower (b = 0) or upper (b = 1) bound
  isAllocated,      /// Push whether array a is allocated
  randomArray,      /// Fill array a with random numbers

  buildStart,       /// Start a new list of values
  buildAppend,      /// Pop a value and append it to the list
  buildArray,       /// Append all elements of array a
  buildStore,       /// Store the list into array a; b = 1: allocate if necessary; c = array with the shape or noSlot
  buildReduce,      /// Replace the list by a single value: Reduction a of DataType b

  toReal,           /// Integer to real
  toInteger,        /// Real to integer, truncates
  addInteger,
  subtractInteger,
  multiplyInteger,
  divideInteger,
  powerInteger,
  negateInteger,
  addReal,
  subtractReal,
  multiplyReal,
  divideReal,
  powerReal,
  powerRealInteger,
  negateReal,
  concat,
  not,
  compare,          /// Pop two values of DataType b, push the result of Comparison a
  substring,        /// Pop upper, lower and text, push the part
  replaceText,      /// Pop upper, lower, text and value, push the changed text
  fitText,          /// Pad or cut the text to a characters
  fitLike,          /// Pop a text, pad or cut the next one to its length
  intrinsic,        /// Call intrinsic function a with b arguments of DataType c

  jump,             /// Continue at c
  jumpIfFalse,      /// Pop, continue at c when false
  jumpIfTrue,       /// Pop, continue at c when true
  jumpCompare,      /// Pop two values of DataType b, continue at c if Comparison a holds
  doInit,           /// Pop step, end and start. Set variable b, trip count and step in the locals a and a + 1
  doNext,           /// Advance variable b, continue at c while the trip count in local a lasts

  pushArray,        /// Pass array a by reference to the next call
  call,             /// Call procedures[a]. The scalar arguments stay on the stack for copying back
  pushResult,       /// Push the result of the last function call
  leave,            /// Return from a procedure

  writeStart,       /// Start a record; a = 1: pop its format
  writeItem,        /// Pop a value of DataType a
  writeArray,       /// Write all elements of array a
  writeEnd,         /// Finish the record; a = WriteTarget
  readStart,        /// Start reading; a = 1: pop the source text; b = 1: whole lines
  readItem,         /// Push the next value of DataType a, or continue at c if there is none (c >= 0)
  readArray,        /// Read all elements of array a, or continue at c
  readEnd,          /// Finish reading; a = 1: keep errors for pushStatus
  pushStatus,       /// Push the IOSTAT value of the last READ

  random,           /// Push a random number
  randomSeed,       /// Start a new random sequence
  clock,            /// Push the seconds since midnight
  stop,             /// Pop a text; a = 1 for ERROR STOP
  end
}

/// Marks an absent array operand.
enum noSlot = int.max;

/// Meaning of the three values that describe one subscript of an array section.
enum SubscriptKind {
  index, /// Subscript, two unused values
  range, /// First, last and step. `long.min` marks an absent bound
  list   /// Encoded slot of an array with subscripts, two unused values
}

/// Destination of a finished record.
enum WriteTarget {
  line,       /// Print it as a line
  unfinished, /// Print it without a line ending (ADVANCE='NO')
  text        /// Push it (internal WRITE)
}

/// Functions that turn a list of values into one.
enum Reduction {
  sum,
  product,
  maxval,
  minval,
  count,
  any,
  all
}
