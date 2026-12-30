module uim.compilers.cobol.domain.enumerations.comparison;

@safe:

/// Relational operators, encoded as instruction operands.
enum Comparison {
  equal,
  notEqual,
  less,
  greaterEqual,
  greater,
  lessEqual
}

/// Evaluate a comparison for the order of two values: negative, 0 or positive.
bool holds(Comparison comparison, int order) pure nothrow @nogc {
  final switch (comparison) {
    case Comparison.equal: return order == 0;
    case Comparison.notEqual: return order != 0;
    case Comparison.less: return order < 0;
    case Comparison.greaterEqual: return order >= 0;
    case Comparison.greater: return order > 0;
    case Comparison.lessEqual: return order <= 0;
  }
}

/// The comparison that holds in exactly the other cases.
Comparison negated(Comparison comparison) pure nothrow @nogc {
  return cast(Comparison)(comparison ^ 1);
}

/// The comparison with exchanged operands.
Comparison mirrored(Comparison comparison) pure nothrow @nogc {
  final switch (comparison) {
    case Comparison.equal, Comparison.notEqual: return comparison;
    case Comparison.less: return Comparison.greater;
    case Comparison.greater: return Comparison.less;
    case Comparison.lessEqual: return Comparison.greaterEqual;
    case Comparison.greaterEqual: return Comparison.lessEqual;
  }
}

unittest {
  import std.traits : EnumMembers;

  foreach (comparison; EnumMembers!Comparison) {
    foreach (order; -1 .. 2) {
      assert(holds(comparison, order) != holds(negated(comparison), order));
      assert(holds(comparison, order) == holds(mirrored(comparison), -order));
    }
  }
}
