module uim.compilers.fortran.domain.enumerations.tokenkind;

/// Lexical category of a token.
enum TokenKind {
  eof,
  eol,     /// End of a statement
  integer,
  real_,
  logical, /// .TRUE. or .FALSE.
  text,    /// Quoted string literal
  name,    /// Name or keyword in lower case. Fortran has no reserved words
  symbol   /// Operator or punctuation. `.EQ.` and similar are stored as `==`
}
