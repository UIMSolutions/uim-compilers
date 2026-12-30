module uim.compilers.python.domain.services.constantfolder;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services.numbers;
import uim.compilers.python.domain.types;

@safe:

/**
 * Calculate expressions that only consist of numbers.
 *
 * Returns: false if the expression is not constant, or if it fails and
 *          therefore has to fail when the program runs
 */
bool fold(Expression expression, out Value result) {
  if (auto constant = cast(ConstantExpression) expression) {
    result = constant.value;
    return result.isNumber && result.kind != ValueKind.bigInteger;
  }
  try {
    if (auto unary = cast(UnaryExpression) expression) {
      Value operand;
      if (unary.operator == UnaryOperator.not || !fold(unary.operand, operand) || operand.kind == ValueKind.boolean) {
        return false;
      }
      if (unary.operator == UnaryOperator.negate) {
        result = negate(operand);
        return true;
      }
      result = operand;
      return unary.operator == UnaryOperator.plus;
    }
    if (auto binary = cast(BinaryExpression) expression) {
      Value left;
      Value right;
      if (!fold(binary.left, left) || !fold(binary.right, right)) {
        return false;
      }
      const canExplode = binary.operator == BinaryOperator.power || binary.operator == BinaryOperator.shiftLeft;
      if (canExplode && right.isInteger && right.integer > 64) {
        return false;
      }
      result = calculate(binary.operator, left, right);
      return result.kind != ValueKind.bigInteger;
    }
  } catch (PythonException) {
    // Reported by the virtual machine, if the program gets there at all
  }
  return false;
}
