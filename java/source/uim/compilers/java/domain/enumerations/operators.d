module uim.compilers.java.domain.enumerations.operators;

enum BinaryOperator : ubyte {
  none, /// Plain assignment
  add,
  subtract,
  multiply,
  divide,
  remainder,
  shiftLeft,
  shiftRight,
  shiftRightUnsigned,
  and,
  or,
  xor,
  // From here on the result is boolean
  less,
  lessOrEqual,
  greater,
  greaterOrEqual,
  equal,
  notEqual,
  conditionalAnd,
  conditionalOr
}

enum UnaryOperator : ubyte {
  plus,
  negate,
  not,
  complement,
  preIncrement,
  preDecrement,
  postIncrement,
  postDecrement
}

/// Operators of the compare and jump instructions.
enum Comparison : ubyte {
  less,
  lessOrEqual,
  greater,
  greaterOrEqual,
  equal,
  notEqual
}

/// Source form of every binary operator.
immutable string[BinaryOperator.max + 1] binaryOperatorTexts = [
  "=", "+", "-", "*", "/", "%", "<<", ">>", ">>>", "&", "|", "^", "<", "<=", ">", ">=", "==", "!=", "&&", "||"
];

/// Source form of every unary operator.
immutable string[UnaryOperator.max + 1] unaryOperatorTexts = ["+", "-", "!", "~", "++", "--", "++", "--"];
