module uim.compilers.python.domain.enumerations.opcode;

/// Instructions of the stack machine. `a` and `b` are the instruction operands.
enum Opcode : ubyte {
  pushConstant,     /// Push constants[a]
  pop,
  duplicate,
  duplicatePair,    /// x y -> x y x y
  swap,
  rotateThree,      /// x y z -> z x y

  loadLocal,
  storeLocal,
  deleteLocal,
  loadCell,         /// Variables shared with nested functions
  storeCell,
  deleteCell,
  loadGlobal,       /// Falls back to the built-in names
  storeGlobal,
  deleteGlobal,
  loadNamespace,    /// Push names[a] of the class body and continue at b, or do nothing
  storeNamespace,
  deleteNamespace,

  loadAttribute,    /// Pop object, push its attribute names[a]
  storeAttribute,   /// Pop object and value
  deleteAttribute,
  loadIndex,
  storeIndex,       /// Pop index, object and value
  deleteIndex,
  buildSlice,

  binary,           /// a = BinaryOperator, b = 1 for augmented assignment
  unary,            /// a = UnaryOperator
  compare,          /// a = Comparison
  jump,
  jumpIfFalse,
  jumpIfTrue,
  jumpIfFalseOrPop,
  jumpIfTrueOrPop,
  jumpUnless,       /// Pop two values, continue at a unless Comparison b holds

  buildList,
  buildTuple,
  buildSet,
  buildDictionary,  /// From a pairs
  listAppend,       /// Pop value, append it to the list a entries below
  setAdd,
  dictionarySet,    /// Pop value and key
  listExtend,       /// Pop iterable, extend the list on top
  setUpdate,
  dictionaryUpdate, /// a = 1 for call arguments, which must be unique texts
  listToTuple,
  unpack,           /// Pop iterable, push a values with the first one on top
  unpackStar,       /// Like unpack with a values, a list and b values
  formatValue,      /// a = conversion character or 0, b = 1 pops a format
  buildText,        /// Join a texts

  makeFunction,     /// From children[a], pops its default values
  makeClass,        /// From children[a], pops the tuple of base classes
  call,             /// a arguments, the last ones are named by keywords[b]
  loadMethod,       /// Pop object, push function and receiver for callMethod
  callMethod,
  callSpread,       /// Pop keyword dictionary, argument list and function
  return_,
  yield_,

  getIterator,
  forNext,          /// Push the next item, or pop the iterator and continue at a
  iteratorResult,   /// Replace the exhausted iterator by the result of its generator

  raise,            /// a = 0: nothing active, 1: exception, 2: exception and cause
  reraise,
  raiseAssertion,   /// a = 1 pops the message
  matchException,   /// Pop type and exception, push whether they match
  setupTry,         /// Continue at a with the exception on the stack if one is raised
  endTry,
  pushAddress,      /// Where to continue after a finally block
  endFinally,       /// Pop an address or exception and continue with it
  withEnter,        /// Pop context manager into local a, push the result of __enter__
  withExit,         /// Leave the manager in local a, b continues after a suppressed exception
  importModule
}
