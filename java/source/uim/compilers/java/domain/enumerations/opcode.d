module uim.compilers.java.domain.enumerations.opcode;

/**
 * Instructions of the stack machine. `a` and `b` are the instruction operands.
 *
 * All integral types are kept sign-extended (char: zero-extended) in 64 bits,
 * so many instructions serve several types and widening costs nothing.
 */
enum Opcode : ubyte {
  pushConstant,      /// Push constants[a]
  pushInteger,       /// Push a, 0 also serves as null
  pushText,          /// Push the text constant a
  pop,
  duplicate,
  duplicatePair,     /// x y -> x y x y
  duplicateBelow,    /// x y -> y x y
  duplicateBelowTwo, /// x y z -> z x y z
  swap,

  loadLocal,
  storeLocal,
  incrementLocal,    /// Add b to the int in local a
  loadField,         /// Pop object, push its field a
  storeField,        /// Pop value and object
  loadStatic,        /// Push static a of class b, which is initialized first
  storeStatic,

  newArray,          /// Pop b sizes, create an array of class a
  buildArray,        /// Pop b elements, create an array of class a
  arrayLength,
  cloneArray,
  loadElement,       /// Pop index and array
  storeElement,      /// Pop value, index and array
  storeReference,    /// Like storeElement, but checks the type of the value

  addInt,
  subtractInt,
  multiplyInt,
  divideInt,
  remainderInt,
  negateInt,
  shiftLeftInt,
  shiftRightInt,
  shiftRightUnsignedInt,
  addLong,
  subtractLong,
  multiplyLong,
  divideLong,
  remainderLong,
  negateLong,
  shiftLeftLong,
  shiftRightLong,
  shiftRightUnsignedLong,
  and,
  or,
  xor,
  not,               /// Negate a boolean
  addDouble,
  subtractDouble,
  multiplyDouble,
  divideDouble,
  remainderDouble,
  negateDouble,

  toByte,
  toShort,
  toChar,
  toInt,
  longToFloat,
  longToDouble,
  doubleToFloat,
  doubleToInt,
  doubleToLong,
  toText,            /// Convert a primitive value of TypeKind a into a text
  concatenate,       /// Join a texts, null becomes "null"

  compareInteger,    /// a = Comparison
  compareDouble,
  compareReference,
  jump,              /// Continue at a
  jumpIfFalse,
  jumpIfTrue,
  jumpInteger,       /// Pop two values, continue at a if Comparison b gives false
  jumpIntegerIf,     /// The same if it gives true
  jumpDouble,
  jumpDoubleIf,
  jumpReference,
  jumpReferenceIf,
  switchInteger,     /// Continue at the address in tables[a]
  switchText,

  newObject,         /// Create an object of class a
  box,               /// Box a value of TypeKind a
  unbox,             /// Unbox a value, b = 1 widens it to double
  checkCast,         /// Throw unless the reference on top is null or a class a
  instanceOf,
  classLiteral,      /// Push the Class object of class a
  invokeStatic,      /// Call methods[a]
  invokeSpecial,     /// Call methods[a] without dispatch, for constructors, private methods and super
  invokeVirtual,     /// Call the implementation of selector a, the receiver is below b arguments
  return_,
  returnValue,
  throw_,
  checkNull          /// Throw if the reference on top is null
}
