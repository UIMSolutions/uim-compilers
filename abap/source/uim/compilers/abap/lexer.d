/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.abap.lexer;

import uim.compilers.abap;

mixin(ShowModule!());

@safe:

/// ABAP Lexer for tokenizing ABAP code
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
    
    /// Skip ABAP comment (lines starting with * or ")
    private void skipComment() {
        // Line comment starting with "
        if (currentChar == '"') {
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            if (currentChar == '\n') {
                advance();
            }
        }
        
        // Line comment starting with * at the beginning of a line
        if (column == 1 && currentChar == '*') {
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            if (currentChar == '\n') {
                advance();
            }
        }
    }
    
    /// Read a number token
    private Token readNumber() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        bool hasDot = false;
        
        while (currentChar != '\0' && (isDigit(currentChar) || (currentChar == '.' && !hasDot))) {
            if (currentChar == '.') {
                // Check if next char is a digit - if not, this period belongs to the statement
                if (!isDigit(peek())) {
                    break;
                }
                hasDot = true;
            }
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
        
        while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || currentChar == '_' || currentChar == '-')) {
            result.put(currentChar);
            advance();
        }
        
        string value = result.data;
        TokenType type = getKeywordType(value);
        
        return Token(type, value, startLine, startColumn);
    }
    
    /// Read a string literal (enclosed in single quotes)
    private Token readString() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        advance(); // skip opening quote
        
        while (currentChar != '\0' && currentChar != '\'') {
            if (currentChar == '\'' && peek() == '\'') {
                // Handle escaped quotes (doubled single quotes)
                result.put('\'');
                advance();
                advance();
            } else {
                result.put(currentChar);
                advance();
            }
        }
        
        if (currentChar == '\'') {
            advance(); // skip closing quote
        }
        
        return Token(TokenType.STRING, result.data, startLine, startColumn);
    }
    
    /// Read a field symbol <field_name>
    private Token readFieldSymbol() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        result.put(currentChar); // add '<'
        advance();
        
        while (currentChar != '\0' && currentChar != '>') {
            result.put(currentChar);
            advance();
        }
        
        if (currentChar == '>') {
            result.put(currentChar); // add '>'
            advance();
        }
        
        return Token(TokenType.FIELD_SYMBOL, result.data, startLine, startColumn);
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
            if (currentChar == '"' || (column == 1 && currentChar == '*')) {
                skipComment();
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
            if (currentChar == '\'') {
                return readString();
            }
            
            // Field symbols
            if (currentChar == '<') {
                // Check if it's a field symbol or comparison operator
                if (peek() == '=') {
                    advance();
                    advance();
                    return Token(TokenType.LESS_EQUAL, "<=", currentLine, currentColumn);
                } else if (peek() == '>') {
                    advance();
                    advance();
                    return Token(TokenType.NOT_EQUAL, "<>", currentLine, currentColumn);
                } else if (isAlpha(peek()) || peek() == '_') {
                    return readFieldSymbol();
                }
                advance();
                return Token(TokenType.LESS_THAN, "<", currentLine, currentColumn);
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
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", currentLine, currentColumn);
                case '>':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.GREATER_EQUAL, ">=", currentLine, currentColumn);
                    } else if (currentChar == '<') {
                        advance();
                        return Token(TokenType.NOT_EQUAL, "><", currentLine, currentColumn);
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
                case '.':
                    advance();
                    return Token(TokenType.PERIOD, ".", currentLine, currentColumn);
                case ':':
                    advance();
                    return Token(TokenType.COLON, ":", currentLine, currentColumn);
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
