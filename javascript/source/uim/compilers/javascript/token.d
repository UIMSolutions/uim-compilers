/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.javascript.token;

import uim.compilers.javascript;

mixin(ShowModule!());

@safe:

/// JavaScript token types
enum TokenType {
    // Literals
    NUMBER,
    STRING,
    IDENTIFIER,
    TRUE,
    FALSE,
    NULL,
    UNDEFINED,
    
    // Keywords
    VAR,
    LET,
    CONST,
    FUNCTION,
    RETURN,
    IF,
    ELSE,
    FOR,
    WHILE,
    DO,
    BREAK,
    CONTINUE,
    SWITCH,
    CASE,
    DEFAULT,
    NEW,
    THIS,
    TYPEOF,
    IN,
    OF,
    DELETE,
    VOID,
    TRY,
    CATCH,
    FINALLY,
    THROW,
    CLASS,
    EXTENDS,
    STATIC,
    ASYNC,
    AWAIT,
    
    // Operators
    PLUS,           // +
    MINUS,          // -
    STAR,           // *
    SLASH,          // /
    PERCENT,        // %
    EQUAL,          // =
    EQUAL_EQUAL,    // ==
    EQUAL_EQUAL_EQUAL, // ===
    NOT_EQUAL,      // !=
    NOT_EQUAL_EQUAL, // !==
    LESS,           // <
    LESS_EQUAL,     // <=
    GREATER,        // >
    GREATER_EQUAL,  // >=
    AND,            // &&
    OR,             // ||
    NOT,            // !
    BITWISE_AND,    // &
    BITWISE_OR,     // |
    BITWISE_XOR,    // ^
    BITWISE_NOT,    // ~
    LEFT_SHIFT,     // <<
    RIGHT_SHIFT,    // >>
    UNSIGNED_RIGHT_SHIFT, // >>>
    PLUS_PLUS,      // ++
    MINUS_MINUS,    // --
    PLUS_EQUAL,     // +=
    MINUS_EQUAL,    // -=
    STAR_EQUAL,     // *=
    SLASH_EQUAL,    // /=
    PERCENT_EQUAL,  // %=
    QUESTION,       // ?
    COLON,          // :
    ARROW,          // =>
    
    // Delimiters
    LPAREN,         // (
    RPAREN,         // )
    LBRACE,         // {
    RBRACE,         // }
    LBRACKET,       // [
    RBRACKET,       // ]
    SEMICOLON,      // ;
    COMMA,          // ,
    DOT,            // .
    SPREAD,         // ...
    
    // Special
    NEWLINE,
    EOF,
    INVALID
}

/// JavaScript token
struct Token {
    TokenType type;
    string value;
    size_t line;
    size_t column;
    
    this(TokenType type, string value, size_t line, size_t column) {
        this.type = type;
        this.value = value;
        this.line = line;
        this.column = column;
    }
    
    string toString() const {
        return "Token(" ~ type.to!string ~ ", \"" ~ value ~ "\", " ~ 
               line.to!string ~ ", " ~ column.to!string ~ ")";
    }
}

/// Exception thrown during tokenization
class LexerException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// Check if a string is a JavaScript keyword
bool isKeyword(string word) {
    switch (word) {
        case "var":
        case "let":
        case "const":
        case "function":
        case "return":
        case "if":
        case "else":
        case "for":
        case "while":
        case "do":
        case "break":
        case "continue":
        case "switch":
        case "case":
        case "default":
        case "new":
        case "this":
        case "typeof":
        case "in":
        case "of":
        case "delete":
        case "void":
        case "try":
        case "catch":
        case "finally":
        case "throw":
        case "class":
        case "extends":
        case "static":
        case "async":
        case "await":
        case "true":
        case "false":
        case "null":
        case "undefined":
            return true;
        default:
            return false;
    }
}

/// Get token type for a keyword
TokenType getKeywordType(string word) {
    switch (word) {
        case "var": return TokenType.VAR;
        case "let": return TokenType.LET;
        case "const": return TokenType.CONST;
        case "function": return TokenType.FUNCTION;
        case "return": return TokenType.RETURN;
        case "if": return TokenType.IF;
        case "else": return TokenType.ELSE;
        case "for": return TokenType.FOR;
        case "while": return TokenType.WHILE;
        case "do": return TokenType.DO;
        case "break": return TokenType.BREAK;
        case "continue": return TokenType.CONTINUE;
        case "switch": return TokenType.SWITCH;
        case "case": return TokenType.CASE;
        case "default": return TokenType.DEFAULT;
        case "new": return TokenType.NEW;
        case "this": return TokenType.THIS;
        case "typeof": return TokenType.TYPEOF;
        case "in": return TokenType.IN;
        case "of": return TokenType.OF;
        case "delete": return TokenType.DELETE;
        case "void": return TokenType.VOID;
        case "try": return TokenType.TRY;
        case "catch": return TokenType.CATCH;
        case "finally": return TokenType.FINALLY;
        case "throw": return TokenType.THROW;
        case "class": return TokenType.CLASS;
        case "extends": return TokenType.EXTENDS;
        case "static": return TokenType.STATIC;
        case "async": return TokenType.ASYNC;
        case "await": return TokenType.AWAIT;
        case "true": return TokenType.TRUE;
        case "false": return TokenType.FALSE;
        case "null": return TokenType.NULL;
        case "undefined": return TokenType.UNDEFINED;
        default: return TokenType.IDENTIFIER;
    }
}
