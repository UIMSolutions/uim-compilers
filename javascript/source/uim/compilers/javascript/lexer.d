/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.javascript.lexer;

import uim.compilers.javascript;

mixin(ShowModule!());

@safe:

/// JavaScript Lexer for tokenizing JavaScript code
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
    
    /// Skip whitespace characters (except newlines, which can be significant in JS)
    private void skipWhitespace() {
        while (currentChar != '\0' && isWhite(currentChar) && currentChar != '\n') {
            advance();
        }
    }
    
    /// Skip single-line comment
    private void skipSingleLineComment() {
        // Skip //
        advance();
        advance();
        
        // Skip until newline or EOF
        while (currentChar != '\0' && currentChar != '\n') {
            advance();
        }
    }
    
    /// Skip multi-line comment
    private void skipMultiLineComment() {
        // Skip /*
        advance();
        advance();
        
        // Skip until */ or EOF
        while (currentChar != '\0') {
            if (currentChar == '*' && peek() == '/') {
                advance(); // Skip *
                advance(); // Skip /
                break;
            }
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
        if (currentChar == 'e' || currentChar == 'E') {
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
            if (currentChar == '\\') {
                advance();
                if (currentChar != '\0') {
                    // Handle escape sequences
                    switch (currentChar) {
                        case 'n': strBuilder.put('\n'); break;
                        case 't': strBuilder.put('\t'); break;
                        case 'r': strBuilder.put('\r'); break;
                        case '\\': strBuilder.put('\\'); break;
                        case '\'': strBuilder.put('\''); break;
                        case '"': strBuilder.put('"'); break;
                        default: strBuilder.put(currentChar); break;
                    }
                    advance();
                }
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
        
        while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || 
                                       currentChar == '_' || currentChar == '$')) {
            idBuilder.put(currentChar);
            advance();
        }
        
        string value = idBuilder.data;
        TokenType type = isKeyword(value) ? getKeywordType(value) : TokenType.IDENTIFIER;
        
        return Token(type, value, startLine, startColumn);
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
            
            // Newline (can be significant for automatic semicolon insertion)
            if (currentChar == '\n') {
                advance();
                // Skip newlines for simplicity in this implementation
                continue;
            }
            
            // Comments
            if (currentChar == '/' && peek() == '/') {
                skipSingleLineComment();
                continue;
            }
            
            if (currentChar == '/' && peek() == '*') {
                skipMultiLineComment();
                continue;
            }
            
            // Numbers
            if (isDigit(currentChar)) {
                return readNumber();
            }
            
            // Strings
            if (currentChar == '"' || currentChar == '\'' || currentChar == '`') {
                return readString(currentChar);
            }
            
            // Identifiers and keywords
            if (isAlpha(currentChar) || currentChar == '_' || currentChar == '$') {
                return readIdentifier();
            }
            
            // Operators and delimiters
            char ch = currentChar;
            char next = peek();
            char next2 = peek(2);
            
            // Three-character operators
            if (ch == '=' && next == '=' && next2 == '=') {
                advance(); advance(); advance();
                return Token(TokenType.EQUAL_EQUAL_EQUAL, "===", startLine, startColumn);
            }
            if (ch == '!' && next == '=' && next2 == '=') {
                advance(); advance(); advance();
                return Token(TokenType.NOT_EQUAL_EQUAL, "!==", startLine, startColumn);
            }
            if (ch == '>' && next == '>' && next2 == '>') {
                advance(); advance(); advance();
                return Token(TokenType.UNSIGNED_RIGHT_SHIFT, ">>>", startLine, startColumn);
            }
            if (ch == '.' && next == '.' && next2 == '.') {
                advance(); advance(); advance();
                return Token(TokenType.SPREAD, "...", startLine, startColumn);
            }
            
            // Two-character operators
            if (ch == '=' && next == '=') {
                advance(); advance();
                return Token(TokenType.EQUAL_EQUAL, "==", startLine, startColumn);
            }
            if (ch == '!' && next == '=') {
                advance(); advance();
                return Token(TokenType.NOT_EQUAL, "!=", startLine, startColumn);
            }
            if (ch == '<' && next == '=') {
                advance(); advance();
                return Token(TokenType.LESS_EQUAL, "<=", startLine, startColumn);
            }
            if (ch == '>' && next == '=') {
                advance(); advance();
                return Token(TokenType.GREATER_EQUAL, ">=", startLine, startColumn);
            }
            if (ch == '&' && next == '&') {
                advance(); advance();
                return Token(TokenType.AND, "&&", startLine, startColumn);
            }
            if (ch == '|' && next == '|') {
                advance(); advance();
                return Token(TokenType.OR, "||", startLine, startColumn);
            }
            if (ch == '+' && next == '+') {
                advance(); advance();
                return Token(TokenType.PLUS_PLUS, "++", startLine, startColumn);
            }
            if (ch == '-' && next == '-') {
                advance(); advance();
                return Token(TokenType.MINUS_MINUS, "--", startLine, startColumn);
            }
            if (ch == '<' && next == '<') {
                advance(); advance();
                return Token(TokenType.LEFT_SHIFT, "<<", startLine, startColumn);
            }
            if (ch == '>' && next == '>') {
                advance(); advance();
                return Token(TokenType.RIGHT_SHIFT, ">>", startLine, startColumn);
            }
            if (ch == '+' && next == '=') {
                advance(); advance();
                return Token(TokenType.PLUS_EQUAL, "+=", startLine, startColumn);
            }
            if (ch == '-' && next == '=') {
                advance(); advance();
                return Token(TokenType.MINUS_EQUAL, "-=", startLine, startColumn);
            }
            if (ch == '*' && next == '=') {
                advance(); advance();
                return Token(TokenType.STAR_EQUAL, "*=", startLine, startColumn);
            }
            if (ch == '/' && next == '=') {
                advance(); advance();
                return Token(TokenType.SLASH_EQUAL, "/=", startLine, startColumn);
            }
            if (ch == '%' && next == '=') {
                advance(); advance();
                return Token(TokenType.PERCENT_EQUAL, "%=", startLine, startColumn);
            }
            if (ch == '=' && next == '>') {
                advance(); advance();
                return Token(TokenType.ARROW, "=>", startLine, startColumn);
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
                case '%':
                    advance();
                    return Token(TokenType.PERCENT, "%", startLine, startColumn);
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", startLine, startColumn);
                case '<':
                    advance();
                    return Token(TokenType.LESS, "<", startLine, startColumn);
                case '>':
                    advance();
                    return Token(TokenType.GREATER, ">", startLine, startColumn);
                case '!':
                    advance();
                    return Token(TokenType.NOT, "!", startLine, startColumn);
                case '&':
                    advance();
                    return Token(TokenType.BITWISE_AND, "&", startLine, startColumn);
                case '|':
                    advance();
                    return Token(TokenType.BITWISE_OR, "|", startLine, startColumn);
                case '^':
                    advance();
                    return Token(TokenType.BITWISE_XOR, "^", startLine, startColumn);
                case '~':
                    advance();
                    return Token(TokenType.BITWISE_NOT, "~", startLine, startColumn);
                case '?':
                    advance();
                    return Token(TokenType.QUESTION, "?", startLine, startColumn);
                case ':':
                    advance();
                    return Token(TokenType.COLON, ":", startLine, startColumn);
                case '(':
                    advance();
                    return Token(TokenType.LPAREN, "(", startLine, startColumn);
                case ')':
                    advance();
                    return Token(TokenType.RPAREN, ")", startLine, startColumn);
                case '{':
                    advance();
                    return Token(TokenType.LBRACE, "{", startLine, startColumn);
                case '}':
                    advance();
                    return Token(TokenType.RBRACE, "}", startLine, startColumn);
                case '[':
                    advance();
                    return Token(TokenType.LBRACKET, "[", startLine, startColumn);
                case ']':
                    advance();
                    return Token(TokenType.RBRACKET, "]", startLine, startColumn);
                case ';':
                    advance();
                    return Token(TokenType.SEMICOLON, ";", startLine, startColumn);
                case ',':
                    advance();
                    return Token(TokenType.COMMA, ",", startLine, startColumn);
                case '.':
                    advance();
                    return Token(TokenType.DOT, ".", startLine, startColumn);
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
            tokens ~= token;
            
            if (token.type == TokenType.EOF) {
                break;
            }
        }
        
        return tokens;
    }
}
