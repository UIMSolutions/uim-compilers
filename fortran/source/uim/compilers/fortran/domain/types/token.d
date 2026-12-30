module uim.compilers.fortran.domain.types.token;

import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.types.position;

@safe:

/// Smallest meaningful unit of a source program.
struct Token {
  TokenKind kind;
  string text;
  long integer;
  double real_ = 0;
  Position position;

  bool isName(string name) const pure nothrow @nogc {
    return kind == TokenKind.name && text == name;
  }

  bool isSymbol(string symbol) const pure nothrow @nogc {
    return kind == TokenKind.symbol && text == symbol;
  }
}
