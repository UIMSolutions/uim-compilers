module uim.compilers.java.domain.enumerations.typekind;

/// Kinds of static types. The numeric ones are ordered by their range.
enum TypeKind : ubyte {
  error,    /// Follow-up of a reported error, compatible with everything
  void_,
  null_,
  any,      /// Type argument that could not be inferred, compatible with every reference
  boolean,
  byte_,
  short_,
  char_,
  int_,
  long_,
  float_,
  double_,
  class_,
  array,
  variable, /// Type parameter of a class or method
  wildcard  /// `?` as a type argument
}
