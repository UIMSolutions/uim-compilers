module uim.compilers.java.domain.enumerations.tokenkind;

/// Kinds of tokens.
enum TokenKind : ubyte {
  end,
  identifier, /// Includes contextual keywords such as `var` and `record`
  keyword,
  operator,   /// Operators and separators
  literal     /// Number, character, text, `true`, `false`; `null` is a keyword
}
