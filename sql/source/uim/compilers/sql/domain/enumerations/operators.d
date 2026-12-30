module uim.compilers.sql.domain.enumerations.operators;

/// Binary operators.
enum Operator {
  or,
  and,
  equal,
  notEqual,
  less,
  lessEqual,
  greater,
  greaterEqual,
  distinctFrom,
  notDistinctFrom,
  add,
  subtract,
  concatenate,
  multiply,
  divide,
  modulo
}

@safe pure nothrow @nogc:

/// Spelling in SQL
string symbolOf(Operator operator) {
  final switch (operator) {
    case Operator.or: return "OR";
    case Operator.and: return "AND";
    case Operator.equal: return "=";
    case Operator.notEqual: return "<>";
    case Operator.less: return "<";
    case Operator.lessEqual: return "<=";
    case Operator.greater: return ">";
    case Operator.greaterEqual: return ">=";
    case Operator.distinctFrom: return "IS DISTINCT FROM";
    case Operator.notDistinctFrom: return "IS NOT DISTINCT FROM";
    case Operator.add: return "+";
    case Operator.subtract: return "-";
    case Operator.concatenate: return "||";
    case Operator.multiply: return "*";
    case Operator.divide: return "/";
    case Operator.modulo: return "%";
  }
}

bool isComparison(Operator operator) {
  return operator >= Operator.equal && operator <= Operator.greaterEqual;
}
