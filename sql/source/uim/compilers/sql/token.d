/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module sqlcompiler.token;

import std.conv : to;

/// SQL token types
enum TokenType {
    // Literals
    NUMBER,
    STRING,
    IDENTIFIER,
    
    // Keywords
    SELECT,
    FROM,
    WHERE,
    INSERT,
    INTO,
    VALUES,
    UPDATE,
    SET,
    DELETE,
    CREATE,
    TABLE,
    DROP,
    ALTER,
    ADD,
    COLUMN,
    PRIMARY,
    KEY,
    FOREIGN,
    REFERENCES,
    NOT,
    NULL,
    DEFAULT,
    UNIQUE,
    INDEX,
    ON,
    AS,
    JOIN,
    LEFT,
    RIGHT,
    INNER,
    OUTER,
    CROSS,
    AND,
    OR,
    IN,
    LIKE,
    BETWEEN,
    IS,
    EXISTS,
    CASE,
    WHEN,
    THEN,
    ELSE,
    END,
    ORDER,
    BY,
    GROUP,
    HAVING,
    LIMIT,
    OFFSET,
    ASC,
    DESC,
    DISTINCT,
    ALL,
    
    // Data types
    INT,
    INTEGER,
    VARCHAR,
    CHAR,
    TEXT,
    BOOLEAN,
    DATE,
    TIMESTAMP,
    DECIMAL,
    FLOAT,
    DOUBLE,
    
    // Operators
    PLUS,           // +
    MINUS,          // -
    STAR,           // *
    SLASH,          // /
    PERCENT,        // %
    EQUAL,          // =
    NOT_EQUAL,      // != or <>
    LESS_THAN,      // <
    GREATER_THAN,   // >
    LESS_EQUAL,     // <=
    GREATER_EQUAL,  // >=
    
    // Delimiters
    LPAREN,         // (
    RPAREN,         // )
    COMMA,          // ,
    SEMICOLON,      // ;
    DOT,            // .
    
    // Special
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

/// Check if a string is a SQL keyword
TokenType getKeywordType(string word) {
    import std.string : toLower;
    import std.algorithm : among;
    
    switch (word.toLower) {
        case "select": return TokenType.SELECT;
        case "from": return TokenType.FROM;
        case "where": return TokenType.WHERE;
        case "insert": return TokenType.INSERT;
        case "into": return TokenType.INTO;
        case "values": return TokenType.VALUES;
        case "update": return TokenType.UPDATE;
        case "set": return TokenType.SET;
        case "delete": return TokenType.DELETE;
        case "create": return TokenType.CREATE;
        case "table": return TokenType.TABLE;
        case "drop": return TokenType.DROP;
        case "alter": return TokenType.ALTER;
        case "add": return TokenType.ADD;
        case "column": return TokenType.COLUMN;
        case "primary": return TokenType.PRIMARY;
        case "key": return TokenType.KEY;
        case "foreign": return TokenType.FOREIGN;
        case "references": return TokenType.REFERENCES;
        case "not": return TokenType.NOT;
        case "null": return TokenType.NULL;
        case "default": return TokenType.DEFAULT;
        case "unique": return TokenType.UNIQUE;
        case "index": return TokenType.INDEX;
        case "on": return TokenType.ON;
        case "as": return TokenType.AS;
        case "join": return TokenType.JOIN;
        case "left": return TokenType.LEFT;
        case "right": return TokenType.RIGHT;
        case "inner": return TokenType.INNER;
        case "outer": return TokenType.OUTER;
        case "cross": return TokenType.CROSS;
        case "and": return TokenType.AND;
        case "or": return TokenType.OR;
        case "in": return TokenType.IN;
        case "like": return TokenType.LIKE;
        case "between": return TokenType.BETWEEN;
        case "is": return TokenType.IS;
        case "exists": return TokenType.EXISTS;
        case "case": return TokenType.CASE;
        case "when": return TokenType.WHEN;
        case "then": return TokenType.THEN;
        case "else": return TokenType.ELSE;
        case "end": return TokenType.END;
        case "order": return TokenType.ORDER;
        case "by": return TokenType.BY;
        case "group": return TokenType.GROUP;
        case "having": return TokenType.HAVING;
        case "limit": return TokenType.LIMIT;
        case "offset": return TokenType.OFFSET;
        case "asc": return TokenType.ASC;
        case "desc": return TokenType.DESC;
        case "distinct": return TokenType.DISTINCT;
        case "all": return TokenType.ALL;
        case "int": return TokenType.INT;
        case "integer": return TokenType.INTEGER;
        case "varchar": return TokenType.VARCHAR;
        case "char": return TokenType.CHAR;
        case "text": return TokenType.TEXT;
        case "boolean": return TokenType.BOOLEAN;
        case "date": return TokenType.DATE;
        case "timestamp": return TokenType.TIMESTAMP;
        case "decimal": return TokenType.DECIMAL;
        case "float": return TokenType.FLOAT;
        case "double": return TokenType.DOUBLE;
        default: return TokenType.IDENTIFIER;
    }
}
