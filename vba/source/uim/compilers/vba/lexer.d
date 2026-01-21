/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.vba.lexer;

import std.array : appender;
import std.ascii : isAlpha, isDigit, isWhite;
import std.conv : to;
import std.string : toLower;
import uim.compilers.vba.token;

/// VBA Lexer for tokenizing VBA code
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
    
    /// Skip whitespace characters (but not newlines - they're significant in VBA)
    private void skipWhitespace() {
        while (currentChar != '\0' && currentChar != '\n' && isWhite(currentChar)) {
            advance();
        }
    }
    
    /// Skip VBA comment (lines starting with ' or REM)
    private bool skipComment() {
        if (currentChar == '\'') {
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            return true;
        }
        
        // Check for REM keyword
        if (position + 3 < input.length && 
            toLower(input[position..position+3]) == "rem" &&
            (position + 3 >= input.length || isWhite(input[position+3]))) {
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            return true;
        }
        
        return false;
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
        
        // Check for compound keywords (End Sub, End Function, etc.)
        if (value.toLower == "end") {
            skipWhitespace();
            if (isAlpha(currentChar)) {
                auto nextWord = appender!string();
                while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || currentChar == '_')) {
                    nextWord.put(currentChar);
                    advance();
                }
                string combined = (value ~ nextWord.data).toLower;
                
                switch (combined) {
                    case "endsub": return Token(TokenType.END_SUB, "End Sub", startLine, startColumn);
                    case "endfunction": return Token(TokenType.END_FUNCTION, "End Function", startLine, startColumn);
                    case "endif": return Token(TokenType.END_IF, "End If", startLine, startColumn);
                    case "endselect": return Token(TokenType.END_SELECT, "End Select", startLine, startColumn);
                    case "endwith": return Token(TokenType.END_WITH, "End With", startLine, startColumn);
                    case "endclass": return Token(TokenType.END_CLASS, "End Class", startLine, startColumn);
                    case "endproperty": return Token(TokenType.END_PROPERTY, "End Property", startLine, startColumn);
                    default:
                        // If not a recognized compound, return as identifier
                        return Token(TokenType.IDENTIFIER, value ~ " " ~ nextWord.data, startLine, startColumn);
                }
            }
        }
        
        TokenType type = getKeywordType(value);
        return Token(type, value, startLine, startColumn);
    }
    
    /// Read a string literal (enclosed in double quotes)
    private Token readString() {
        size_t startLine = line;
        size_t startColumn = column;
        auto result = appender!string();
        
        advance(); // skip opening quote
        
        while (currentChar != '\0' && currentChar != '"') {
            if (currentChar == '"' && peek() == '"') {
                // Handle escaped quotes (doubled double quotes)
                result.put('"');
                advance();
                advance();
            } else {
                result.put(currentChar);
                advance();
            }
        }
        
        if (currentChar == '"') {
            advance(); // skip closing quote
        }
        
        return Token(TokenType.STRING, result.data, startLine, startColumn);
    }
    
    /// Get the next token from the input
    Token nextToken() {
        while (currentChar != '\0') {
            // Skip non-newline whitespace
            if (currentChar != '\n' && isWhite(currentChar)) {
                skipWhitespace();
                continue;
            }
            
            // Skip comments
            if (skipComment()) {
                continue;
            }
            
            size_t currentLine = line;
            size_t currentColumn = column;
            
            // Newline (significant in VBA)
            if (currentChar == '\n') {
                advance();
                return Token(TokenType.NEWLINE, "\\n", currentLine, currentColumn);
            }
            
            // Numbers
            if (isDigit(currentChar)) {
                return readNumber();
            }
            
            // Identifiers and keywords
            if (isAlpha(currentChar) || currentChar == '_') {
                return readIdentifier();
            }
            
            // String literals
            if (currentChar == '"') {
                return readString();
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
                case '\\':
                    advance();
                    return Token(TokenType.BACKSLASH, "\\", currentLine, currentColumn);
                case '^':
                    advance();
                    return Token(TokenType.CARET, "^", currentLine, currentColumn);
                case '&':
                    advance();
                    return Token(TokenType.AMPERSAND, "&", currentLine, currentColumn);
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", currentLine, currentColumn);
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
                case '.':
                    advance();
                    return Token(TokenType.DOT, ".", currentLine, currentColumn);
                case ':':
                    advance();
                    return Token(TokenType.COLON, ":", currentLine, currentColumn);
                case '_':
                    // Line continuation in VBA
                    advance();
                    skipWhitespace();
                    if (currentChar == '\n') {
                        advance(); // skip the newline
                        continue; // Continue tokenizing as if the newline didn't exist
                    }
                    return Token(TokenType.UNDERSCORE, "_", currentLine, currentColumn);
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
