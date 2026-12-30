module uim.compilers.python.domain.enumerations.tokenkind;

/// Lexical category of a token.
enum TokenKind {
  eof,
  newline,    /// End of a logical line
  indent,
  dedent,
  integer,
  floating,
  text,       /// String literal with resolved escapes
  formatText, /// Unprocessed content of an f-string
  identifier,
  keyword,
  symbol      /// Operator or punctuation
}
