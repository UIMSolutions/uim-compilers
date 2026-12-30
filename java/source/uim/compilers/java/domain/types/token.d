module uim.compilers.java.domain.types.token;

import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.types.constant;
import uim.compilers.java.domain.types.position;

@safe:

/// Smallest unit of the source text.
struct Token {
  TokenKind kind;
  string text;
  Position position;
  bool isAdjacent;     /// Directly followed by the next token, needed for `>>`
  bool needsNegation;  /// 2147483648 and its long counterpart are only valid after a minus
  Constant value;      /// Of literals

  bool isOperator(string expected) const {
    return kind == TokenKind.operator && text == expected;
  }

  bool isKeyword(string expected) const {
    return kind == TokenKind.keyword && text == expected;
  }

  bool isIdentifier(string expected) const {
    return kind == TokenKind.identifier && text == expected;
  }
}
