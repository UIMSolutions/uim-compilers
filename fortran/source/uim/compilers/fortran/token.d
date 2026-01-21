/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.fortran.token;

import uim.compilers.fortran;

mixin(ShowModule!());

@safe:

/// Fortran token types
enum TokenType {
    // Literals
    NUMBER,
    STRING,
    IDENTIFIER,
    TRUE,
    FALSE,
    
    // Keywords - Program structure
    PROGRAM,
    END,
    SUBROUTINE,
    FUNCTION,
    MODULE,
    CONTAINS,
    USE,
    IMPLICIT,
    NONE,
    
    // Keywords - Types
    INTEGER,
    REAL,
    DOUBLE,
    PRECISION,
    COMPLEX,
    CHARACTER,
    LOGICAL,
    DIMENSION,
    PARAMETER,
    INTENT,
    IN,
    OUT,
    INOUT,
    
    // Keywords - Control flow
    IF,
    THEN,
    ELSE,
    ELSEIF,
    ENDIF,
    DO,
    WHILE,
    ENDDO,
    CYCLE,
    EXIT,
    SELECT,
    CASE,
    DEFAULT,
    ENDSELECT,
    GOTO,
    
    // Keywords - I/O
    PRINT,
    WRITE,
    READ,
    OPEN,
    CLOSE,
    FORMAT,
    
    // Keywords - Other
    CALL,
    RETURN,
    STOP,
    ALLOCATE,
    DEALLOCATE,
    
    // Operators
    PLUS,           // +
    MINUS,          // -
    STAR,           // *
    SLASH,          // /
    POWER,          // **
    EQUAL,          // =
    EQUAL_EQUAL,    // ==
    SLASH_EQUAL,    // /=
    LESS,           // <
    LESS_EQUAL,     // <=
    GREATER,        // >
    GREATER_EQUAL,  // >=
    DOT_AND,        // .AND.
    DOT_OR,         // .OR.
    DOT_NOT,        // .NOT.
    DOT_EQ,         // .EQ.
    DOT_NE,         // .NE.
    DOT_LT,         // .LT.
    DOT_LE,         // .LE.
    DOT_GT,         // .GT.
    DOT_GE,         // .GE.
    DOUBLE_COLON,   // ::
    
    // Delimiters
    LPAREN,         // (
    RPAREN,         // )
    COMMA,          // ,
    COLON,          // :
    SEMICOLON,      // ;
    NEWLINE,
    
    // Special
    EOF,
    INVALID
}

/// Fortran token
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

/// Check if a string is a Fortran keyword
bool isKeyword(string word) {
    import std.string : toLower;
    word = word.toLower;
    
    switch (word) {
        case "program":
        case "end":
        case "subroutine":
        case "function":
        case "module":
        case "contains":
        case "use":
        case "implicit":
        case "none":
        case "integer":
        case "real":
        case "double":
        case "precision":
        case "complex":
        case "character":
        case "logical":
        case "dimension":
        case "parameter":
        case "intent":
        case "in":
        case "out":
        case "inout":
        case "if":
        case "then":
        case "else":
        case "elseif":
        case "endif":
        case "do":
        case "while":
        case "enddo":
        case "cycle":
        case "exit":
        case "select":
        case "case":
        case "default":
        case "endselect":
        case "goto":
        case "print":
        case "write":
        case "read":
        case "open":
        case "close":
        case "format":
        case "call":
        case "return":
        case "stop":
        case "allocate":
        case "deallocate":
        case "true":
        case "false":
            return true;
        default:
            return false;
    }
}

/// Get token type for a keyword
TokenType getKeywordType(string word) {
    import std.string : toLower;
    word = word.toLower;
    
    switch (word) {
        case "program": return TokenType.PROGRAM;
        case "end": return TokenType.END;
        case "subroutine": return TokenType.SUBROUTINE;
        case "function": return TokenType.FUNCTION;
        case "module": return TokenType.MODULE;
        case "contains": return TokenType.CONTAINS;
        case "use": return TokenType.USE;
        case "implicit": return TokenType.IMPLICIT;
        case "none": return TokenType.NONE;
        case "integer": return TokenType.INTEGER;
        case "real": return TokenType.REAL;
        case "double": return TokenType.DOUBLE;
        case "precision": return TokenType.PRECISION;
        case "complex": return TokenType.COMPLEX;
        case "character": return TokenType.CHARACTER;
        case "logical": return TokenType.LOGICAL;
        case "dimension": return TokenType.DIMENSION;
        case "parameter": return TokenType.PARAMETER;
        case "intent": return TokenType.INTENT;
        case "in": return TokenType.IN;
        case "out": return TokenType.OUT;
        case "inout": return TokenType.INOUT;
        case "if": return TokenType.IF;
        case "then": return TokenType.THEN;
        case "else": return TokenType.ELSE;
        case "elseif": return TokenType.ELSEIF;
        case "endif": return TokenType.ENDIF;
        case "do": return TokenType.DO;
        case "while": return TokenType.WHILE;
        case "enddo": return TokenType.ENDDO;
        case "cycle": return TokenType.CYCLE;
        case "exit": return TokenType.EXIT;
        case "select": return TokenType.SELECT;
        case "case": return TokenType.CASE;
        case "default": return TokenType.DEFAULT;
        case "endselect": return TokenType.ENDSELECT;
        case "goto": return TokenType.GOTO;
        case "print": return TokenType.PRINT;
        case "write": return TokenType.WRITE;
        case "read": return TokenType.READ;
        case "open": return TokenType.OPEN;
        case "close": return TokenType.CLOSE;
        case "format": return TokenType.FORMAT;
        case "call": return TokenType.CALL;
        case "return": return TokenType.RETURN;
        case "stop": return TokenType.STOP;
        case "allocate": return TokenType.ALLOCATE;
        case "deallocate": return TokenType.DEALLOCATE;
        case "true": return TokenType.TRUE;
        case "false": return TokenType.FALSE;
        default: return TokenType.IDENTIFIER;
    }
}
