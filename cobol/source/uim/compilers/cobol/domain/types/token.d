module uim.compilers.cobol.domain.types.token;

import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.types.decimal;
import uim.compilers.cobol.domain.types.position;

@safe:

/// Smallest meaningful unit of a source program.
struct Token {
  TokenKind kind;
  string text;          /// Words are in upper case
  Decimal number;
  Position position;
  bool afterSeparator;  /// A comma or semicolon precedes, which ends an expression

  bool isWord(string word) const pure nothrow @nogc {
    return kind == TokenKind.word && text == word;
  }

  bool isSymbol(string symbol) const pure nothrow @nogc {
    return kind == TokenKind.symbol && text == symbol;
  }

  /// Description for messages.
  string toString() const pure {
    final switch (kind) {
      case TokenKind.eof: return "the end of the program";
      case TokenKind.period: return "'.'";
      case TokenKind.text: return "a text literal";
      case TokenKind.word, TokenKind.number, TokenKind.symbol, TokenKind.picture: return "'" ~ text ~ "'";
    }
  }
}
