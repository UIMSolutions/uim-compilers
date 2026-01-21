module uim.compilers.cobol.token;

import uim.compilers.cobol;

mixin(ShowModule!());

@safe:

enum TokenType {
    // Literals
    IDENTIFIER,
    NUMBER,
    STRING_LITERAL,
    
    // COBOL Divisions
    IDENTIFICATION,
    DIVISION,
    PROGRAM_ID,
    ENVIRONMENT,
    DATA,
    PROCEDURE,
    
    // Data Division Keywords
    WORKING_STORAGE,
    SECTION,
    PIC,
    PICTURE,
    VALUE,
    
    // Procedure Division Keywords
    DISPLAY,
    ACCEPT,
    MOVE,
    TO,
    ADD,
    SUBTRACT,
    MULTIPLY,
    DIVIDE,
    BY,
    GIVING,
    COMPUTE,
    IF,
    THEN,
    ELSE,
    END_IF,
    PERFORM,
    UNTIL,
    TIMES,
    STOP,
    RUN,
    GO,
    GOBACK,
    EXIT,
    
    // Data Types
    COMP,
    COMP_3,
    
    // Operators
    EQUAL,          // =
    NOT_EQUAL,      // NOT =
    GREATER,        // >
    LESS,           // <
    GREATER_EQUAL,  // >=
    LESS_EQUAL,     // <=
    PLUS,           // +
    MINUS,          // -
    MULTIPLY_OP,    // *
    DIVIDE_OP,      // /
    
    // Logical
    AND,
    OR,
    NOT,
    
    // Punctuation
    DOT,            // .
    COMMA,          // ,
    LPAREN,         // (
    RPAREN,         // )
    HYPHEN,         // -
    
    // Level Numbers
    LEVEL_NUMBER,   // 01, 02, 77, 88, etc.
    
    // Special
    EOF,
    INVALID
}

struct Token {
    TokenType type;
    string value;
    size_t line;
    size_t column;
    
    this(TokenType type, string value, size_t line = 0, size_t column = 0) {
        this.type = type;
        this.value = value;
        this.line = line;
        this.column = column;
    }
    
    string toString() const {
        return "Token(" ~ type.to!string ~ ", \"" ~ value ~ "\", " ~ 
               line.to!string ~ ":" ~ column.to!string ~ ")";
    }
}
