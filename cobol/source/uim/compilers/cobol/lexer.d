module uim.compilers.cobol.lexer;

import uim.compilers.cobol;

mixin(ShowModule!());

@safe:

class Lexer {
    private string source;
    private size_t position;
    private size_t line;
    private size_t column;
    private char currentChar;
    
    this(string source) {
        this.source = source;
        this.position = 0;
        this.line = 1;
        this.column = 1;
        this.currentChar = source.length > 0 ? source[0] : '\0';
    }
    
    private void advance() {
        if (currentChar == '\n') {
            line++;
            column = 1;
        } else {
            column++;
        }
        
        position++;
        if (position < source.length) {
            currentChar = source[position];
        } else {
            currentChar = '\0';
        }
    }
    
    private char peek(size_t offset = 1) {
        size_t peekPos = position + offset;
        if (peekPos < source.length) {
            return source[peekPos];
        }
        return '\0';
    }
    
    private void skipWhitespace() {
        while (currentChar != '\0' && isWhite(currentChar)) {
            advance();
        }
    }
    
    private void skipComment() {
        // COBOL comments: * in column 7 or inline comments
        if (currentChar == '*' && column == 7) {
            while (currentChar != '\0' && currentChar != '\n') {
                advance();
            }
            if (currentChar == '\n') advance();
        }
    }
    
    private Token makeNumber() {
        string number = "";
        size_t startLine = line;
        size_t startColumn = column;
        
        while (currentChar != '\0' && (isDigit(currentChar) || currentChar == '.')) {
            number ~= currentChar;
            advance();
        }
        
        return Token(TokenType.NUMBER, number, startLine, startColumn);
    }
    
    private Token makeString() {
        string str = "";
        size_t startLine = line;
        size_t startColumn = column;
        char quoteChar = currentChar;
        
        advance(); // Skip opening quote
        
        while (currentChar != '\0' && currentChar != quoteChar) {
            str ~= currentChar;
            advance();
        }
        
        if (currentChar == quoteChar) {
            advance(); // Skip closing quote
        }
        
        return Token(TokenType.STRING_LITERAL, str, startLine, startColumn);
    }
    
    private Token makeIdentifierOrKeyword() {
        string word = "";
        size_t startLine = line;
        size_t startColumn = column;
        
        while (currentChar != '\0' && (isAlpha(currentChar) || isDigit(currentChar) || currentChar == '-' || currentChar == '_')) {
            word ~= currentChar;
            advance();
        }
        
        string upperWord = word.toUpper();
        TokenType type = getKeywordType(upperWord);
        
        return Token(type, word, startLine, startColumn);
    }
    
    private TokenType getKeywordType(string word) {
        switch (word) {
            case "IDENTIFICATION":
                return TokenType.IDENTIFICATION;
            case "DIVISION":
                return TokenType.DIVISION;
            case "PROGRAM-ID":
                return TokenType.PROGRAM_ID;
            case "ENVIRONMENT":
                return TokenType.ENVIRONMENT;
            case "DATA":
                return TokenType.DATA;
            case "PROCEDURE":
                return TokenType.PROCEDURE;
            case "WORKING-STORAGE":
                return TokenType.WORKING_STORAGE;
            case "SECTION":
                return TokenType.SECTION;
            case "PIC":
            case "PICTURE":
                return TokenType.PICTURE;
            case "VALUE":
                return TokenType.VALUE;
            case "DISPLAY":
                return TokenType.DISPLAY;
            case "ACCEPT":
                return TokenType.ACCEPT;
            case "MOVE":
                return TokenType.MOVE;
            case "TO":
                return TokenType.TO;
            case "ADD":
                return TokenType.ADD;
            case "SUBTRACT":
                return TokenType.SUBTRACT;
            case "MULTIPLY":
                return TokenType.MULTIPLY;
            case "DIVIDE":
                return TokenType.DIVIDE;
            case "BY":
                return TokenType.BY;
            case "GIVING":
                return TokenType.GIVING;
            case "COMPUTE":
                return TokenType.COMPUTE;
            case "IF":
                return TokenType.IF;
            case "THEN":
                return TokenType.THEN;
            case "ELSE":
                return TokenType.ELSE;
            case "END-IF":
                return TokenType.END_IF;
            case "PERFORM":
                return TokenType.PERFORM;
            case "UNTIL":
                return TokenType.UNTIL;
            case "TIMES":
                return TokenType.TIMES;
            case "STOP":
                return TokenType.STOP;
            case "RUN":
                return TokenType.RUN;
            case "GO":
                return TokenType.GO;
            case "GOBACK":
                return TokenType.GOBACK;
            case "EXIT":
                return TokenType.EXIT;
            case "COMP":
                return TokenType.COMP;
            case "COMP-3":
                return TokenType.COMP_3;
            case "AND":
                return TokenType.AND;
            case "OR":
                return TokenType.OR;
            case "NOT":
                return TokenType.NOT;
            default:
                return TokenType.IDENTIFIER;
        }
    }
    
    private Token makeLevelNumber() {
        string number = "";
        size_t startLine = line;
        size_t startColumn = column;
        
        while (currentChar != '\0' && isDigit(currentChar)) {
            number ~= currentChar;
            advance();
        }
        
        return Token(TokenType.LEVEL_NUMBER, number, startLine, startColumn);
    }
    
    Token getNextToken() {
        while (currentChar != '\0') {
            // Skip whitespace
            if (isWhite(currentChar)) {
                skipWhitespace();
                continue;
            }
            
            // Skip comments
            if (currentChar == '*' && column == 7) {
                skipComment();
                continue;
            }
            
            size_t startLine = line;
            size_t startColumn = column;
            
            // Numbers (check if it's a level number)
            if (isDigit(currentChar)) {
                // Check if this could be a level number (01-99 at start of logical line)
                if (column <= 12) { // COBOL columns 8-11 for level numbers
                    return makeLevelNumber();
                } else {
                    return makeNumber();
                }
            }
            
            // Strings
            if (currentChar == '"' || currentChar == '\'') {
                return makeString();
            }
            
            // Identifiers and keywords
            if (isAlpha(currentChar)) {
                return makeIdentifierOrKeyword();
            }
            
            // Single character tokens
            switch (currentChar) {
                case '.':
                    advance();
                    return Token(TokenType.DOT, ".", startLine, startColumn);
                case ',':
                    advance();
                    return Token(TokenType.COMMA, ",", startLine, startColumn);
                case '(':
                    advance();
                    return Token(TokenType.LPAREN, "(", startLine, startColumn);
                case ')':
                    advance();
                    return Token(TokenType.RPAREN, ")", startLine, startColumn);
                case '+':
                    advance();
                    return Token(TokenType.PLUS, "+", startLine, startColumn);
                case '-':
                    advance();
                    return Token(TokenType.HYPHEN, "-", startLine, startColumn);
                case '*':
                    advance();
                    return Token(TokenType.MULTIPLY_OP, "*", startLine, startColumn);
                case '/':
                    advance();
                    return Token(TokenType.DIVIDE_OP, "/", startLine, startColumn);
                case '=':
                    advance();
                    return Token(TokenType.EQUAL, "=", startLine, startColumn);
                case '>':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.GREATER_EQUAL, ">=", startLine, startColumn);
                    }
                    return Token(TokenType.GREATER, ">", startLine, startColumn);
                case '<':
                    advance();
                    if (currentChar == '=') {
                        advance();
                        return Token(TokenType.LESS_EQUAL, "<=", startLine, startColumn);
                    }
                    return Token(TokenType.LESS, "<", startLine, startColumn);
                default:
                    advance();
                    return Token(TokenType.INVALID, [currentChar], startLine, startColumn);
            }
        }
        
        return Token(TokenType.EOF, "", line, column);
    }
    
    Token[] tokenize() {
        Token[] tokens;
        Token token = getNextToken();
        
        while (token.type != TokenType.EOF) {
            tokens ~= token;
            token = getNextToken();
        }
        
        tokens ~= token; // Add EOF token
        return tokens;
    }
}
