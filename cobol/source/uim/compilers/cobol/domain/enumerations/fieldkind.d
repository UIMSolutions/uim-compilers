module uim.compilers.cobol.domain.enumerations.fieldkind;

/// Category and representation of a data item.
enum FieldKind {
  group,
  alphanumeric,
  alphabetic,
  alphanumericEdited,
  numericEdited,
  display, /// Number with one character per digit
  binary,  /// COMP and INDEX: two's complement, one byte per character
  packed   /// COMP-3: two digits per character
}

/// Location of the sign in a number with one character per digit.
enum SignKind {
  none,
  trailing,         /// Part of the last digit: 'p' to 'y' stand for -0 to -9
  leading,          /// Part of the first digit
  trailingSeparate,
  leadingSeparate
}

bool isNumeric(FieldKind kind) @safe pure nothrow @nogc {
  return kind >= FieldKind.display;
}
