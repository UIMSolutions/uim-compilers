module uim.compilers.basic.domain.services.constantfolder;

import std.math : trunc;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.exceptions;
import uim.compilers.basic.domain.services.arithmetic;
import uim.compilers.basic.domain.types;

@safe:

/// Create a literal with the narrowest matching type.
NumberLiteral numberLiteral(Position position, double value) {
  auto literal = new NumberLiteral(position, value);
  literal.type = trunc(value) == value && value >= int.min && value <= int.max
    ? DataType.integer : DataType.number;
  return literal;
}

/**
 * Evaluate an operator at compile time if its operands are literals.
 *
 * The operands have to be typed and folded already. Expressions that would
 * fail are kept, so that the error is reported when the statement runs.
 */
Expression fold(Expression expression) {
  try {
    if (auto unary = cast(Unary) expression) {
      if (auto operand = cast(NumberLiteral) unary.operand) {
        return numberLiteral(unary.position,
          unary.operator == "-" ? -operand.value : ~toInteger(operand.value));
      }
    } else if (auto binary = cast(Binary) expression) {
      auto leftNumber = cast(NumberLiteral) binary.left;
      auto rightNumber = cast(NumberLiteral) binary.right;
      if (leftNumber !is null && rightNumber !is null) {
        return numberLiteral(binary.position,
          evaluate(binary.operator, leftNumber.value, rightNumber.value));
      }
      auto leftText = cast(TextLiteral) binary.left;
      auto rightText = cast(TextLiteral) binary.right;
      if (leftText !is null && rightText !is null) {
        Comparison comparison;
        if (toComparison(binary.operator, comparison)) {
          return numberLiteral(binary.position, truth(compare(comparison, leftText.value, rightText.value)));
        }
        // Limited, because nested constants could grow exponentially
        if (leftText.value.length + rightText.value.length <= 4096) {
          return new TextLiteral(binary.position, leftText.value ~ rightText.value);
        }
      }
    }
  } catch (BasicRuntimeException) {
  }
  return expression;
}

private double evaluate(string operator, double left, double right) {
  Comparison comparison;
  if (toComparison(operator, comparison)) {
    return truth(compare(comparison, left, right));
  }
  switch (operator) {
    case "+": return checked(left + right);
    case "-": return checked(left - right);
    case "*": return checked(left * right);
    case "/": return divide(left, right);
    case "\\": return integerDivide(left, right);
    case "MOD": return modulo(left, right);
    case "^": return power(left, right);
    case "AND": return toInteger(left) & toInteger(right);
    case "OR": return toInteger(left) | toInteger(right);
    case "XOR": return toInteger(left) ^ toInteger(right);
    default: assert(false, "Unknown operator " ~ operator);
  }
}
