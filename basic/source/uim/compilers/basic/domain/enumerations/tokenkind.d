module uim.compilers.basic.domain.enumerations.tokenkind;

/// Lexical category of a token.
enum TokenKind {
  eof,
  eol,        /// End of a source line
  number,
  text,       /// Quoted string literal
  dataItem,   /// Unquoted item of a DATA statement
  identifier, /// Name including its type suffix, upper-cased
  keyword,    /// Reserved word, upper-cased
  symbol      /// Operator or punctuation
}
