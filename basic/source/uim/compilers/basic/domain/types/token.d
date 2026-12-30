module uim.compilers.basic.domain.types.token;

import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.types.position;

@safe:

/// Smallest meaningful unit of a source program.
struct Token {
  TokenKind kind;
  string text;
  double number = 0;
  Position position;

  /// Is this the given keyword?
  bool isKeyword(string word) const pure nothrow @nogc {
    return kind == TokenKind.keyword && text == word;
  }

  /// Is this the given operator or punctuation?
  bool isSymbol(string symbol) const pure nothrow @nogc {
    return kind == TokenKind.symbol && text == symbol;
  }
}
