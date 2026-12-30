module uim.compilers.python.domain.enumerations.operators;

/// Arithmetic and bitwise operators, encoded as instruction operands.
enum BinaryOperator {
  add,
  subtract,
  multiply,
  divide,
  floorDivide,
  modulo,
  power,
  matrixMultiply,
  shiftLeft,
  shiftRight,
  bitAnd,
  bitOr,
  bitXor
}

/// Prefix operators, encoded as instruction operands.
enum UnaryOperator {
  negate,
  plus,
  invert,
  not
}
