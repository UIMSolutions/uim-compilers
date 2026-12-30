module uim.compilers.sql.domain.enumerations.tokenkind;

/// Category of a token.
enum TokenKind {
  word,       /// Keyword or name, depends on the context
  quotedName, /// "name" or `name`
  integer,
  decimal,
  floating,
  text,
  symbol,
  endOfFile
}
