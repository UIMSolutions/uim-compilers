module uim.compilers.cobol.domain.enumerations.tokenkind;

/// Lexical category of a token.
enum TokenKind {
  eof,
  period,  /// Period that ends a sentence or an entry
  word,    /// User-defined or reserved word in upper case
  number,
  text,    /// Quoted literal
  picture, /// Character string of a PICTURE clause
  symbol   /// Operator or parenthesis
}
