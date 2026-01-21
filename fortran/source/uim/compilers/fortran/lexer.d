/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.fortran.lexer;

import std.array : appender;
import std.ascii : isAlpha, isDigit, isWhite;
import std.conv : to;
import std.string : toLower;
import uim.compilers.fortran.token;

/// Fortran Lexer for tokenizing Fortran code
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
    
    /// Skip whitespace characters (except newlines, which can be statement separators)
    private void skipWhitespace() {
        while (currentChar != '\0' && isWhite(currentChar) && currentChar != '\n') {
            advance();
        }
    }
    
    /// Skip comment (! to end of line)
    private void skipComment() {
        // Skip !
        advance();
        
        // Skip until newline or EOF
        while (currentChar != '\0' && currentChar != '\n') {
            advance();
        }
    }
    
    /// Read a number (integer or floating point)
    private Token readNumber() {
        size_t startLine = line;
        size_t startColumn = column;
        auto numBuilder = appender!string;
        
        while (currentChar != '\0' && (isDigit(currentChar) || currentChar == '.')) {
            numBuilder.put(currentChar);
            advance();
        }
        
        // Check for scientific notation
        if (currentChar == 'E' || currentChar == 'e' || currentChar == 'D' || currentChar == 'd') {
            numBuilder.put(currentChar);
            advance();
            
            if (currentChar == '+' || currentChar == '-') {
                numBuilder.put(currentChar);
                advance();
            }
            
            while (currentChar != '\0' && isDigit(currentChar)) {
                numBuilder.put(currentChar);
                advance();
            }
        }
        
        return Token(TokenType.NUMBER, numBuilder.data, startLine, startColumn);
    }
    
    /// Read a string literal
    private Token readString(char quote) {
        size_t startLine = line;
        size_t startColumn = column;
        auto strBuilder = appender!string;
        
        advance(); // Skip opening quote
        
        while (currentChar != '\0' && currentChar != quote) {
            if (currentChar == quote && peek() == quote) {
                // Doubled quote is an escaped quote in Fortran
                strBuilder.put(quote);
                advance();
                advance();
            } else {
                strBuilder.put(currentChar);
                advance();
            }
        }
        
        if (currentChar == quote) {
            advance(); // Skip closing quote
        } else {
            throw new LexerException("Unterminated string at line " ~ startLine.to!string);
        }
        
        return Token(TokenType.STRING, strBuilder.data, startLine, startColumn);
    }
    
    /// Read an identifier or keyword
    private Token readIdentifier() {
        size_t startLine = line;
        size_t startColumn = column;
        auto idBuilder = appender!string;
        
        while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || currentChar == '_')) {
            idBuilder.put(currentChar);
            advance();
        }
        
        string value = idBuilder.data;
        TokenType type = isKeyword(value) ? getKeywordType(value) : TokenType.IDENTIFIER;
        
        return Token(type, value, startLine, startColumn);
    }
    
    /// Read a dot operator (.AND., .OR., etc.)
    private Token readDotOperator() {
        size_t startLine = line;
        size_t startColumn = column;
        auto opBuilder = appender!string;
        
        opBuilder.put(currentChar); // .
        advance();
        
        while (currentChar != '\0' && isAlpha(currentChar)) {
            opBuilder.put(currentChar);
            advance();
        }
        
        if (currentChar == '.') {
            opBuilder.put(currentChar);
            advance();
        }
        
        string op = opBuilder.data.toLower;
        
        switch (op) {
            case ".and.": return Token(TokenType.DOT_AND, op, startLine, startColumn);
            case ".or.": return Token(TokenType.DOT_OR, op, startLine, startColumn);
            case ".not.": return Token(TokenType.DOT_NOT, op, startLine, startColumn);
            case ".eq.": return Token(TokenType.DOT_EQ, op, startLine, startColumn);
            case ".ne.": return Token(TokenType.DOT_NE, op, startLine, startColumn);
            case ".lt.": return Token(TokenType.DOT_LT, op, startLine, startColumn);
            case ".le.": return Token(TokenType.DOT_LE, op, startLine, startColumn);
            case ".gt.": return Token(TokenType.DOT_GT, op, startLine, startColumn);
            case ".ge.": return Token(TokenType.DOT_GE, op, startLine, startColumn);
            default:
                throw new LexerException("Unknown dot operator: " ~ op ~ " at line " ~ startLine.to!string);
        }
    }
    
    /// Get the next token
    Token nextToken() {
        while (currentChar != '\0') {
            size_t startLine = line;
            size_t startColumn = column;
            
            // Skip whitespace
            if (isWhite(currentChar) && currentChar != '\n') {
                skipWhitespace();
                continue;
            }
            
            // Newline (statement separator)
            if (currentChar == '\n') {
                advance();
                return Token(TokenType.NEWLINE, "\\n", startLine, startColumn);
            }
            
            // Comments
            if (currentChar == '!') {
                skipComment();
                continue;
            }
            
            // Numbers
            if (isDigit(currentChar)) {
                return readNumber();
            }
            
            // Strings
            if (currentChar == '"' || currentChar == '\'') {
                return readString(currentChar);
            }
            
            // Dot operators
            if (currentChar == '.' && isAlpha(peek())) {
                return readDotOperator();
            }
            
            // Identifiers and keywords
            if (isAlpha(currentChar)) {
                return readIdentifier();
            }
            
            // Operators and delimiters
            char ch = currentChar;
            char next = peek();
            
            // Two-character operators
            if (ch == '*' && next == '*') {
                advance(); advance();
                return Token(TokenType.POWER, "**", startLine, startColumn);
            }
            if (ch == '=' && next == '=') {
                advance(); advance();
                return Token(TokenType.EQUAL_EQUAL, "==", startLine, startColumn);
            }
            if (ch == '/' && next == '=') {
                advance(); advance();
                return Token(TokenType.SLASH_EQUAL, "/=", startLine, startColumn);
            }
            if (ch == '<' && next == '=') {
                advance(); advance();
                return Token(TokenType.LESS_EQUAL, "<=", startLine, startColumn);
            }
            if (ch == '>' && next == '=') {
                advance(); advance();
                return Token(TokenType.GREATER_EQUAL, ">=", startLine, startColumn);
            }
            if (ch == ':' && next == ':') {
                advance(); advance();
                return Token(TokenType.DOUBLE_COLON, "::", startLine, startColumn);
            }
            
            // Single-character operators and delimiters
            switch (ch) {
                case '+':
                    advance();
                    return Token(TokenType.PLUS, "+", startLine, startColumn);
                case '-':
                    advance();
                    return Token(TokenType.MINUS, "-", startLine, startColumn);
                case '*':
                    advance();
                    return Token(TokenType.STAR, "*", startLine, startColumn);
                case '/':
                    advance();
                    return Token(TokenType.SLASH, "/", startLine, startColumn);
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", startLine, startColumn);
                case '<':
                    advance();
                    return Token(TokenType.LESS, "<", startLine, startColumn);
                case '>':
                    advance();
                    return Token(TokenType.GREATER, ">", startLine, startColumn);
                case '(':
                    advance();
                    return Token(TokenType.LPAREN, "(", startLine, startColumn);
                case ')':
                    advance();
                    return Token(TokenType.RPAREN, ")", startLine, startColumn);
                case ',':
                    advance();
                    return Token(TokenType.COMMA, ",", startLine, startColumn);
                case ':':
                    advance();
                    return Token(TokenType.COLON, ":", startLine, startColumn);
                case ';':
                    advance();
                    return Token(TokenType.SEMICOLON, ";", startLine, startColumn);
                default:
                    throw new LexerException("Unexpected character '" ~ ch ~ "' at line " ~ 
                                            startLine.to!string ~ ", column " ~ startColumn.to!string);
            }
        }
        
        return Token(TokenType.EOF, "", line, column);
    }
    
    /// Tokenize the entire input
    Token[] tokenize() {
        Token[] tokens;
        
        while (true) {
            Token token = nextToken();
            
            // Skip consecutive newlines
            if (token.type == TokenType.NEWLINE) {
                if (tokens.length == 0 || tokens[$-1].type != TokenType.NEWLINE) {
                    tokens ~= token;
                }
            } else {
                tokens ~= token;
            }
            
            if (token.type == TokenType.EOF) {
                break;
            }
        }
        
        return tokens;
    }
}
