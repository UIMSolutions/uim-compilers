module uim.compilers.python.domain.enumerations.comparison;

/// Relational operators, encoded as instruction operands.
enum Comparison {
  equal,
  notEqual,
  less,
  lessEqual,
  greater,
  greaterEqual,
  identical,    /// `is`
  notIdentical, /// `is not`
  contained,    /// `in`
  notContained  /// `not in`
}
