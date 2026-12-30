module uim.compilers.sql.domain.types.token;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.types.position;

@safe:

/// Smallest meaningful unit of a script.
struct Token {
  TokenKind kind;
  string text;     /// Without quotes
  string keyword;  /// Upper case text of words, otherwise empty
  Position position;

  /// Is this the given keyword? Keywords are written in upper case.
  bool isWord(string word) const pure nothrow @nogc {
    return kind == TokenKind.word && keyword == word;
  }

  /// Is this the given operator or punctuation?
  bool isSymbol(string symbol) const pure nothrow @nogc {
    return kind == TokenKind.symbol && text == symbol;
  }
}
