/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module sqlcompiler.lexer;

import std.array : appender;
import std.ascii : isAlpha, isDigit, isWhite;
import std.conv : to;
import sqlcompiler.token;

/// SQL Lexer for tokenizing SQL statements
class Lexer {
    private string input;
    private size_t position;
    private size_t line;
    private size_t column;
    private char currentChar;
    
    this(string input) {
        this.input = input;
        this.position = 0;
        this.line = 1;
        this.column = 1;
        this.currentChar = input.length > 0 ? input[0] : '\0';
    }
    
    /// Advance to the next character
    private void advance() {
        if (currentChar == '\n') {
            line++;
            column = 1;
        } else {
            column++;
        }
        
        position++;
        if (position < input.length) {
            currentChar = input[position];
        } else {
            currentChar = '\0';
        }
    }
    
    /// Peek at the next character without consuming it
    private char peek(size_t offset = 1) {
        size_t peekPos = position + offset;
        if (peekPos < input.length) {
            return input[peekPos];
        }
        return '\0';
    }
    
    /// Skip whitespace characters
    private void skipWhitespace() {
        while (currentChar != '\0' && isWhite(currentChar)) {
            advance();
        }
    }
    
    /// Skip single-line comments (-- comment)
    private void skipComment() {
        if (currentChar == '-' && peek() == '-') {
            // Skip until end of line
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            if (currentChar == '\n') {
                advance();
            }
        }
    }
    
    /// Skip multi-line comments (/* comment */)
    private void skipMultiLineComment() {
        if (currentChar == '/' && peek() == '*') {
            advance(); // skip '/'
            advance(); // skip '*'
            
            while (currentChar != '\0') {
                if (currentChar == '*' && peek() == '/') {
                    advance(); // skip '*'
                    advance(); // skip '/'
                    break;
                }
                advance();
            }
        }
    }
    
    /// Read a number token
    private Token readNumber() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        while (currentChar != '\0' && (isDigit(currentChar) || currentChar == '.')) {
            result.put(currentChar);
            advance();
        }
        
        return Token(TokenType.NUMBER, result.data, startLine, startColumn);
    }
    
    /// Read an identifier or keyword
    private Token readIdentifier() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || currentChar == '_')) {
            result.put(currentChar);
            advance();
        }
        
        string value = result.data;
        TokenType type = getKeywordType(value);
        
        return Token(type, value, startLine, startColumn);
    }
    
    /// Read a string literal (enclosed in single or double quotes)
    private Token readString(char quoteChar) {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        advance(); // skip opening quote
        
        while (currentChar != '\0' && currentChar != quoteChar) {
            if (currentChar == '\\' && peek() == quoteChar) {
                // Handle escaped quotes
                advance();
                result.put(currentChar);
                advance();
            } else {
                result.put(currentChar);
                advance();
            }
        }
        
        if (currentChar == quoteChar) {
            advance(); // skip closing quote
        }
        
        return Token(TokenType.STRING, result.data, startLine, startColumn);
    }
    
    /// Get the next token from the input
    Token nextToken() {
        while (currentChar != '\0') {
            // Skip whitespace
            if (isWhite(currentChar)) {
                skipWhitespace();
                continue;
            }
            
            // Skip comments
            if (currentChar == '-' && peek() == '-') {
                skipComment();
                continue;
            }
            
            if (currentChar == '/' && peek() == '*') {
                skipMultiLineComment();
                continue;
            }
            
            size_t currentLine = line;
            size_t currentColumn = column;
            
            // Numbers
            if (isDigit(currentChar)) {
                return readNumber();
            }
            
            // Identifiers and keywords
            if (isAlpha(currentChar) || currentChar == '_') {
                return readIdentifier();
            }
            
            // String literals
            if (currentChar == '\'' || currentChar == '"') {
                return readString(currentChar);
            }
            
            // Operators and delimiters
            switch (currentChar) {
                case '+':
                    advance();
                    return Token(TokenType.PLUS, "+", currentLine, currentColumn);
                case '-':
                    advance();
                    return Token(TokenType.MINUS, "-", currentLine, currentColumn);
                case '*':
                    advance();
                    return Token(TokenType.STAR, "*", currentLine, currentColumn);
                case '/':
                    advance();
                    return Token(TokenType.SLASH, "/", currentLine, currentColumn);
                case '%':
                    advance();
                    return Token(TokenType.PERCENT, "%", currentLine, currentColumn);
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", currentLine, currentColumn);
                case '!':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.NOT_EQUAL, "!=", currentLine, currentColumn);
                    }
                    return Token(TokenType.INVALID, "!", currentLine, currentColumn);
                case '<':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.LESS_EQUAL, "<=", currentLine, currentColumn);
                    } else if (currentChar == '>') {
                        advance();
                        return Token(TokenType.NOT_EQUAL, "<>", currentLine, currentColumn);
                    }
                    return Token(TokenType.LESS_THAN, "<", currentLine, currentColumn);
                case '>':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.GREATER_EQUAL, ">=", currentLine, currentColumn);
                    }
                    return Token(TokenType.GREATER_THAN, ">", currentLine, currentColumn);
                case '(':
                    advance();
                    return Token(TokenType.LPAREN, "(", currentLine, currentColumn);
                case ')':
                    advance();
                    return Token(TokenType.RPAREN, ")", currentLine, currentColumn);
                case ',':
                    advance();
                    return Token(TokenType.COMMA, ",", currentLine, currentColumn);
                case ';':
                    advance();
                    return Token(TokenType.SEMICOLON, ";", currentLine, currentColumn);
                case '.':
                    advance();
                    return Token(TokenType.DOT, ".", currentLine, currentColumn);
                default:
                    advance();
                    return Token(TokenType.INVALID, [currentChar].to!string, currentLine, currentColumn);
            }
        }
        
        return Token(TokenType.EOF, "", line, column);
    }
    
    /// Tokenize the entire input and return all tokens
    Token[] tokenize() {
        Token[] tokens;
        Token token;
        
        do {
            token = nextToken();
            tokens ~= token;
        } while (token.type != TokenType.EOF);
        
        return tokens;
    }
}
