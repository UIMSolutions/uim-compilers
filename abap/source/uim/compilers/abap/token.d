/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.abap.token;

import uim.compilers.abap;

mixin(ShowModule!());

@safe:

/// ABAP token types
enum TokenType {
    // Literals
    NUMBER,
    STRING,
    IDENTIFIER,
    
    // Keywords - Declaration
    DATA,
    TYPES,
    CONSTANTS,
    STATICS,
    FIELD_SYMBOLS,
    PARAMETERS,
    
    // Keywords - Data types
    TYPE,
    LIKE,
    VALUE,
    INITIAL,
    STRING_TYPE,
    INTEGER_TYPE,
    CHAR,
    PACKED,
    FLOAT_TYPE,
    DATE_TYPE,
    TIME,
    
    // Keywords - Control structures
    IF,
    ELSEIF,
    ELSE,
    ENDIF,
    CASE,
    WHEN,
    ENDCASE,
    DO,
    ENDDO,
    WHILE,
    ENDWHILE,
    LOOP,
    ENDLOOP,
    EXIT,
    CONTINUE,
    CHECK,
    
    // Keywords - I/O
    WRITE,
    READ,
    OPEN,
    CLOSE,
    
    // Keywords - Database
    SELECT,
    FROM,
    WHERE,
    INTO,
    ENDSELECT,
    INSERT,
    UPDATE,
    DELETE,
    MODIFY,
    TABLE,
    SINGLE,
    
    // Keywords - Subroutines and functions
    PERFORM,
    FORM,
    ENDFORM,
    USING,
    CHANGING,
    RETURNING,
    CALL,
    FUNCTION,
    METHOD,
    
    // Keywords - OOP
    CLASS,
    ENDCLASS,
    PUBLIC,
    PRIVATE,
    PROTECTED,
    SECTION,
    DEFINITION,
    IMPLEMENTATION,
    METHODS,
    INTERFACES,
    
    // Keywords - Modules
    MODULE,
    ENDMODULE,
    PROGRAM,
    REPORT,
    
    // Keywords - Logical
    AND,
    OR,
    NOT,
    EQ,     // equals
    NE,     // not equals
    LT,     // less than
    LE,     // less or equal
    GT,     // greater than
    GE,     // greater or equal
    
    // Keywords - Other
    MOVE,
    TO,
    AT,
    TABLES,
    WITH,
    FOR,
    ALL,
    ENTRIES,
    IN,
    IS,
    AS,
    BY,
    UP,
    ASCENDING,
    DESCENDING,
    CORRESPONDING,
    FIELDS,
    OF,
    
    // Operators
    PLUS,           // +
    MINUS,          // -
    STAR,           // *
    SLASH,          // /
    EQUAL,          // =
    NOT_EQUAL,      // <> or ><
    LESS_THAN,      // <
    GREATER_THAN,   // >
    LESS_EQUAL,     // <=
    GREATER_EQUAL,  // >=
    
    // Delimiters
    LPAREN,         // (
    RPAREN,         // )
    COMMA,          // ,
    PERIOD,         // .
    COLON,          // :
    DASH,           // -
    APOSTROPHE,     // '
    
    // Special
    FIELD_SYMBOL,   // <field>
    COMMENT,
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

/// Check if a string is an ABAP keyword
TokenType getKeywordType(string word) {
    import std.string : toLower;
    
    switch (word.toLower) {
        case "data": return TokenType.DATA;
        case "types": return TokenType.TYPES;
        case "constants": return TokenType.CONSTANTS;
        case "statics": return TokenType.STATICS;
        case "field-symbols": return TokenType.FIELD_SYMBOLS;
        case "parameters": return TokenType.PARAMETERS;
        case "type": return TokenType.TYPE;
        case "like": return TokenType.LIKE;
        case "value": return TokenType.VALUE;
        case "initial": return TokenType.INITIAL;
        case "string": return TokenType.STRING_TYPE;
        case "integer": return TokenType.INTEGER_TYPE;
        case "char": return TokenType.CHAR;
        case "packed": return TokenType.PACKED;
        case "float": return TokenType.FLOAT_TYPE;
        case "date": return TokenType.DATE_TYPE;
        case "time": return TokenType.TIME;
        case "if": return TokenType.IF;
        case "elseif": return TokenType.ELSEIF;
        case "else": return TokenType.ELSE;
        case "endif": return TokenType.ENDIF;
        case "case": return TokenType.CASE;
        case "when": return TokenType.WHEN;
        case "endcase": return TokenType.ENDCASE;
        case "do": return TokenType.DO;
        case "enddo": return TokenType.ENDDO;
        case "while": return TokenType.WHILE;
        case "endwhile": return TokenType.ENDWHILE;
        case "loop": return TokenType.LOOP;
        case "endloop": return TokenType.ENDLOOP;
        case "exit": return TokenType.EXIT;
        case "continue": return TokenType.CONTINUE;
        case "check": return TokenType.CHECK;
        case "write": return TokenType.WRITE;
        case "read": return TokenType.READ;
        case "open": return TokenType.OPEN;
        case "close": return TokenType.CLOSE;
        case "select": return TokenType.SELECT;
        case "from": return TokenType.FROM;
        case "where": return TokenType.WHERE;
        case "into": return TokenType.INTO;
        case "endselect": return TokenType.ENDSELECT;
        case "insert": return TokenType.INSERT;
        case "update": return TokenType.UPDATE;
        case "delete": return TokenType.DELETE;
        case "modify": return TokenType.MODIFY;
        case "table": return TokenType.TABLE;
        case "single": return TokenType.SINGLE;
        case "perform": return TokenType.PERFORM;
        case "form": return TokenType.FORM;
        case "endform": return TokenType.ENDFORM;
        case "using": return TokenType.USING;
        case "changing": return TokenType.CHANGING;
        case "returning": return TokenType.RETURNING;
        case "call": return TokenType.CALL;
        case "function": return TokenType.FUNCTION;
        case "method": return TokenType.METHOD;
        case "class": return TokenType.CLASS;
        case "endclass": return TokenType.ENDCLASS;
        case "public": return TokenType.PUBLIC;
        case "private": return TokenType.PRIVATE;
        case "protected": return TokenType.PROTECTED;
        case "section": return TokenType.SECTION;
        case "definition": return TokenType.DEFINITION;
        case "implementation": return TokenType.IMPLEMENTATION;
        case "methods": return TokenType.METHODS;
        case "interfaces": return TokenType.INTERFACES;
        case "module": return TokenType.MODULE;
        case "endmodule": return TokenType.ENDMODULE;
        case "program": return TokenType.PROGRAM;
        case "report": return TokenType.REPORT;
        case "and": return TokenType.AND;
        case "or": return TokenType.OR;
        case "not": return TokenType.NOT;
        case "eq": return TokenType.EQ;
        case "ne": return TokenType.NE;
        case "lt": return TokenType.LT;
        case "le": return TokenType.LE;
        case "gt": return TokenType.GT;
        case "ge": return TokenType.GE;
        case "move": return TokenType.MOVE;
        case "to": return TokenType.TO;
        case "at": return TokenType.AT;
        case "tables": return TokenType.TABLES;
        case "with": return TokenType.WITH;
        case "for": return TokenType.FOR;
        case "all": return TokenType.ALL;
        case "entries": return TokenType.ENTRIES;
        case "in": return TokenType.IN;
        case "is": return TokenType.IS;
        case "as": return TokenType.AS;
        case "by": return TokenType.BY;
        case "up": return TokenType.UP;
        case "ascending": return TokenType.ASCENDING;
        case "descending": return TokenType.DESCENDING;
        case "corresponding": return TokenType.CORRESPONDING;
        case "fields": return TokenType.FIELDS;
        case "of": return TokenType.OF;
        default: return TokenType.IDENTIFIER;
    }
}
