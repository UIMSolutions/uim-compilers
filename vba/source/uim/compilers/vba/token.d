/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.vba.token;

import std.conv : to;

/// VBA token types
enum TokenType {
    // Literals
    NUMBER,
    STRING,
    IDENTIFIER,
    TRUE,
    FALSE,
    
    // Keywords - Declaration
    DIM,
    CONST,
    STATIC,
    PUBLIC,
    PRIVATE,
    GLOBAL,
    REDIM,
    PRESERVE,
    
    // Keywords - Types
    AS,
    INTEGER,
    LONG,
    SINGLE,
    DOUBLE,
    STRING_TYPE,
    BOOLEAN,
    VARIANT,
    OBJECT,
    BYTE,
    DATE,
    CURRENCY,
    
    // Keywords - Procedures
    SUB,
    END_SUB,
    FUNCTION,
    END_FUNCTION,
    CALL,
    EXIT,
    RETURN,
    BYVAL,
    BYREF,
    OPTIONAL,
    PARAMARRAY,
    
    // Keywords - Control Flow
    IF,
    THEN,
    ELSE,
    ELSEIF,
    END_IF,
    SELECT,
    CASE,
    END_SELECT,
    FOR,
    TO,
    STEP,
    NEXT,
    EACH,
    IN,
    DO,
    LOOP,
    WHILE,
    UNTIL,
    WEND,
    WITH,
    END_WITH,
    
    // Keywords - Object-Oriented
    CLASS,
    END_CLASS,
    PROPERTY,
    END_PROPERTY,
    GET,
    LET,
    SET,
    NEW,
    NOTHING,
    ME,
    
    // Keywords - Error Handling
    ON,
    ERROR,
    RESUME,
    GOTO,
    
    // Keywords - Logical
    AND,
    OR,
    NOT,
    XOR,
    EQV,
    IMP,
    IS,
    LIKE,
    
    // Keywords - Built-in Functions
    MSGBOX,
    INPUTBOX,
    LEN,
    MID,
    LEFT,
    RIGHT,
    UCASE,
    LCASE,
    TRIM,
    INSTR,
    
    // Operators
    PLUS,           // +
    MINUS,          // -
    STAR,           // *
    SLASH,          // /
    BACKSLASH,      // \ (integer division)
    CARET,          // ^ (exponentiation)
    MOD,            // Mod
    AMPERSAND,      // & (string concatenation)
    EQUAL,          // =
    NOT_EQUAL,      // <>
    LESS_THAN,      // <
    GREATER_THAN,   // >
    LESS_EQUAL,     // <=
    GREATER_EQUAL,  // >=
    
    // Delimiters
    LPAREN,         // (
    RPAREN,         // )
    COMMA,          // ,
    DOT,            // .
    COLON,          // :
    UNDERSCORE,     // _ (line continuation)
    
    // Special
    NEWLINE,
    EOF,
    INVALID
}

/// Represents a single token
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
               line.to!string ~ ":" ~ column.to!string ~ ")";
    }
}

/// Check if a string is a VBA keyword
TokenType getKeywordType(string word) {
    import std.string : toLower;
    
    switch (word.toLower) {
        case "dim": return TokenType.DIM;
        case "const": return TokenType.CONST;
        case "static": return TokenType.STATIC;
        case "public": return TokenType.PUBLIC;
        case "private": return TokenType.PRIVATE;
        case "global": return TokenType.GLOBAL;
        case "redim": return TokenType.REDIM;
        case "preserve": return TokenType.PRESERVE;
        case "as": return TokenType.AS;
        case "integer": return TokenType.INTEGER;
        case "long": return TokenType.LONG;
        case "single": return TokenType.SINGLE;
        case "double": return TokenType.DOUBLE;
        case "string": return TokenType.STRING_TYPE;
        case "boolean": return TokenType.BOOLEAN;
        case "variant": return TokenType.VARIANT;
        case "object": return TokenType.OBJECT;
        case "byte": return TokenType.BYTE;
        case "date": return TokenType.DATE;
        case "currency": return TokenType.CURRENCY;
        case "sub": return TokenType.SUB;
        case "endsub": return TokenType.END_SUB;
        case "function": return TokenType.FUNCTION;
        case "endfunction": return TokenType.END_FUNCTION;
        case "call": return TokenType.CALL;
        case "exit": return TokenType.EXIT;
        case "return": return TokenType.RETURN;
        case "byval": return TokenType.BYVAL;
        case "byref": return TokenType.BYREF;
        case "optional": return TokenType.OPTIONAL;
        case "paramarray": return TokenType.PARAMARRAY;
        case "if": return TokenType.IF;
        case "then": return TokenType.THEN;
        case "else": return TokenType.ELSE;
        case "elseif": return TokenType.ELSEIF;
        case "endif": return TokenType.END_IF;
        case "select": return TokenType.SELECT;
        case "case": return TokenType.CASE;
        case "endselect": return TokenType.END_SELECT;
        case "for": return TokenType.FOR;
        case "to": return TokenType.TO;
        case "step": return TokenType.STEP;
        case "next": return TokenType.NEXT;
        case "each": return TokenType.EACH;
        case "in": return TokenType.IN;
        case "do": return TokenType.DO;
        case "loop": return TokenType.LOOP;
        case "while": return TokenType.WHILE;
        case "until": return TokenType.UNTIL;
        case "wend": return TokenType.WEND;
        case "with": return TokenType.WITH;
        case "endwith": return TokenType.END_WITH;
        case "class": return TokenType.CLASS;
        case "endclass": return TokenType.END_CLASS;
        case "property": return TokenType.PROPERTY;
        case "endproperty": return TokenType.END_PROPERTY;
        case "get": return TokenType.GET;
        case "let": return TokenType.LET;
        case "set": return TokenType.SET;
        case "new": return TokenType.NEW;
        case "nothing": return TokenType.NOTHING;
        case "me": return TokenType.ME;
        case "on": return TokenType.ON;
        case "error": return TokenType.ERROR;
        case "resume": return TokenType.RESUME;
        case "goto": return TokenType.GOTO;
        case "and": return TokenType.AND;
        case "or": return TokenType.OR;
        case "not": return TokenType.NOT;
        case "xor": return TokenType.XOR;
        case "eqv": return TokenType.EQV;
        case "imp": return TokenType.IMP;
        case "is": return TokenType.IS;
        case "like": return TokenType.LIKE;
        case "mod": return TokenType.MOD;
        case "msgbox": return TokenType.MSGBOX;
        case "inputbox": return TokenType.INPUTBOX;
        case "len": return TokenType.LEN;
        case "mid": return TokenType.MID;
        case "left": return TokenType.LEFT;
        case "right": return TokenType.RIGHT;
        case "ucase": return TokenType.UCASE;
        case "lcase": return TokenType.LCASE;
        case "trim": return TokenType.TRIM;
        case "instr": return TokenType.INSTR;
        case "true": return TokenType.TRUE;
        case "false": return TokenType.FALSE;
        default: return TokenType.IDENTIFIER;
    }
}
