module uim.compilers.fortran.parser;

import uim.compilers.fortran;

mixin(ShowModule!());

@safe:

/// Exception thrown during parsing
class ParseException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// Fortran Parser
class Parser {
    private Token[] tokens;
    private size_t currentIndex;
    private Token currentToken;
    
    this(Token[] tokens) {
        this.tokens = tokens;
        this.currentIndex = 0;
        this.currentToken = tokens.length > 0 ? tokens[0] : Token(TokenType.EOF, "", 0, 0);
    }
    
    /// Advance to the next token
    private void advance() {
        if (currentIndex < tokens.length - 1) {
            currentIndex++;
            currentToken = tokens[currentIndex];
        }
    }
    
    /// Peek at the next token without consuming it
    private Token peek() {
        if (currentIndex + 1 < tokens.length) {
            return tokens[currentIndex + 1];
        }
        return Token(TokenType.EOF, "", 0, 0);
    }
    
    /// Check if current token matches a type
    private bool check(TokenType type) {
        return currentToken.type == type;
    }
    
    /// Expect a specific token type and consume it
    private Token expect(TokenType type) {
        if (!check(type)) {
            throw new ParseException("Expected " ~ type.to!string ~ " but got " ~ 
                                    currentToken.type.to!string ~ " at line " ~ 
                                    currentToken.line.to!string ~ ", column " ~ 
                                    currentToken.column.to!string);
        }
        Token token = currentToken;
        advance();
        return token;
    }
    
    /// Skip newlines
    private void skipNewlines() {
        while (check(TokenType.NEWLINE)) {
            advance();
        }
    }
    
    /// Parse the entire program
    Program parse() {
        skipNewlines();
        
        if (!check(TokenType.PROGRAM)) {
            throw new ParseException("Expected PROGRAM at start of file");
        }
        
        advance(); // Skip PROGRAM
        Token name = expect(TokenType.IDENTIFIER);
        skipNewlines();
        
        Statement[] statements;
        
        while (!check(TokenType.END) && !check(TokenType.EOF)) {
            statements ~= parseStatement();
            skipNewlines();
        }
        
        if (check(TokenType.END)) {
            advance();
            // Optionally check for "PROGRAM" after END
            if (check(TokenType.PROGRAM)) {
                advance();
            }
        }
        
        return new Program(name.value, statements);
    }
    
    /// Parse a statement
    private Statement parseStatement() {
        skipNewlines();
        
        // Declaration statements
        if (check(TokenType.INTEGER) || check(TokenType.REAL) || 
            check(TokenType.DOUBLE) || check(TokenType.LOGICAL) || 
            check(TokenType.CHARACTER)) {
            return parseDeclaration();
        }
        
        // Control flow
        if (check(TokenType.IF)) {
            return parseIfStatement();
        }
        
        if (check(TokenType.DO)) {
            return parseDoStatement();
        }
        
        if (check(TokenType.EXIT)) {
            advance();
            return new ExitStatement();
        }
        
        if (check(TokenType.CYCLE)) {
            advance();
            return new CycleStatement();
        }
        
        // I/O statements
        if (check(TokenType.PRINT)) {
            return parsePrintStatement();
        }
        
        // Subroutine/function calls
        if (check(TokenType.CALL)) {
            return parseCallStatement();
        }
        
        // Subroutine/function definitions
        if (check(TokenType.SUBROUTINE)) {
            return parseSubroutine();
        }
        
        if (check(TokenType.FUNCTION)) {
            return parseFunctionDef();
        }
        
        // Control statements
        if (check(TokenType.RETURN)) {
            advance();
            return new ReturnStatement();
        }
        
        if (check(TokenType.STOP)) {
            advance();
            return new StopStatement();
        }
        
        // Assignment statement (identifier = expression)
        if (check(TokenType.IDENTIFIER)) {
            return parseAssignment();
        }
        
        throw new ParseException("Unexpected token: " ~ currentToken.value ~ 
                                " at line " ~ currentToken.line.to!string);
    }
    
    /// Parse variable declaration
    private DeclarationStatement parseDeclaration() {
        Token typeToken = currentToken;
        advance();
        
        string typeName = typeToken.value;
        
        // Handle DOUBLE PRECISION
        if (typeToken.type == TokenType.DOUBLE && check(TokenType.PRECISION)) {
            advance();
            typeName = "DOUBLE PRECISION";
        }
        
        // Skip optional ::
        if (check(TokenType.DOUBLE_COLON)) {
            advance();
        }
        
        string[] variables;
        Expression[] initializers;
        
        // Parse first variable
        Token var = expect(TokenType.IDENTIFIER);
        variables ~= var.value;
        
        if (check(TokenType.EQUAL)) {
            advance();
            initializers ~= parseExpression();
        } else {
            initializers ~= null;
        }
        
        // Parse additional variables
        while (check(TokenType.COMMA)) {
            advance();
            var = expect(TokenType.IDENTIFIER);
            variables ~= var.value;
            
            if (check(TokenType.EQUAL)) {
                advance();
                initializers ~= parseExpression();
            } else {
                initializers ~= null;
            }
        }
        
        return new DeclarationStatement(typeName, variables, initializers);
    }
    
    /// Parse assignment statement
    private AssignmentStatement parseAssignment() {
        Expression target = parsePrimaryExpression();
        expect(TokenType.EQUAL);
        Expression value = parseExpression();
        return new AssignmentStatement(target, value);
    }
    
    /// Parse IF statement
    private IfStatement parseIfStatement() {
        expect(TokenType.IF);
        expect(TokenType.LPAREN);
        Expression condition = parseExpression();
        expect(TokenType.RPAREN);
        expect(TokenType.THEN);
        skipNewlines();
        
        Statement[] thenBlock;
        while (!check(TokenType.ELSE) && !check(TokenType.ENDIF) && 
               !check(TokenType.END) && !check(TokenType.EOF)) {
            thenBlock ~= parseStatement();
            skipNewlines();
        }
        
        Statement[] elseBlock;
        if (check(TokenType.ELSE)) {
            advance();
            skipNewlines();
            
            while (!check(TokenType.ENDIF) && !check(TokenType.END) && !check(TokenType.EOF)) {
                elseBlock ~= parseStatement();
                skipNewlines();
            }
        }
        
        if (check(TokenType.ENDIF)) {
            advance();
        } else if (check(TokenType.END)) {
            advance();
            if (check(TokenType.IF)) {
                advance();
            }
        }
        
        return new IfStatement(condition, thenBlock, elseBlock);
    }
    
    /// Parse DO loop
    private DoStatement parseDoStatement() {
        expect(TokenType.DO);
        
        Token loopVar = expect(TokenType.IDENTIFIER);
        expect(TokenType.EQUAL);
        Expression start = parseExpression();
        expect(TokenType.COMMA);
        Expression end = parseExpression();
        
        Expression step = null;
        if (check(TokenType.COMMA)) {
            advance();
            step = parseExpression();
        }
        
        skipNewlines();
        
        Statement[] body;
        while (!check(TokenType.ENDDO) && !check(TokenType.END) && !check(TokenType.EOF)) {
            body ~= parseStatement();
            skipNewlines();
        }
        
        if (check(TokenType.ENDDO)) {
            advance();
        } else if (check(TokenType.END)) {
            advance();
            if (check(TokenType.DO)) {
                advance();
            }
        }
        
        return new DoStatement(loopVar.value, start, end, step, body);
    }
    
    /// Parse PRINT statement
    private PrintStatement parsePrintStatement() {
        expect(TokenType.PRINT);
        
        string format = "*";
        if (check(TokenType.STAR)) {
            advance();
        } else if (check(TokenType.STRING)) {
            format = currentToken.value;
            advance();
        }
        
        Expression[] expressions;
        if (check(TokenType.COMMA)) {
            advance();
            expressions ~= parseExpression();
            
            while (check(TokenType.COMMA)) {
                advance();
                expressions ~= parseExpression();
            }
        }
        
        return new PrintStatement(format, expressions);
    }
    
    /// Parse CALL statement
    private CallStatement parseCallStatement() {
        expect(TokenType.CALL);
        Token name = expect(TokenType.IDENTIFIER);
        
        Expression[] arguments;
        if (check(TokenType.LPAREN)) {
            advance();
            
            if (!check(TokenType.RPAREN)) {
                arguments ~= parseExpression();
                
                while (check(TokenType.COMMA)) {
                    advance();
                    arguments ~= parseExpression();
                }
            }
            
            expect(TokenType.RPAREN);
        }
        
        return new CallStatement(name.value, arguments);
    }
    
    /// Parse subroutine definition
    private SubroutineStatement parseSubroutine() {
        expect(TokenType.SUBROUTINE);
        Token name = expect(TokenType.IDENTIFIER);
        
        string[] parameters;
        if (check(TokenType.LPAREN)) {
            advance();
            
            if (!check(TokenType.RPAREN)) {
                parameters ~= expect(TokenType.IDENTIFIER).value;
                
                while (check(TokenType.COMMA)) {
                    advance();
                    parameters ~= expect(TokenType.IDENTIFIER).value;
                }
            }
            
            expect(TokenType.RPAREN);
        }
        
        skipNewlines();
        
        Statement[] body;
        while (!check(TokenType.END) && !check(TokenType.EOF)) {
            body ~= parseStatement();
            skipNewlines();
        }
        
        if (check(TokenType.END)) {
            advance();
            if (check(TokenType.SUBROUTINE)) {
                advance();
            }
        }
        
        return new SubroutineStatement(name.value, parameters, body);
    }
    
    /// Parse function definition
    private FunctionStatement parseFunctionDef() {
        // Type may come before FUNCTION
        string returnType = "INTEGER"; // Default
        
        if (check(TokenType.INTEGER) || check(TokenType.REAL) || 
            check(TokenType.DOUBLE) || check(TokenType.LOGICAL)) {
            returnType = currentToken.value;
            advance();
            
            if (check(TokenType.PRECISION)) {
                returnType ~= " PRECISION";
                advance();
            }
        }
        
        expect(TokenType.FUNCTION);
        Token name = expect(TokenType.IDENTIFIER);
        
        string[] parameters;
        if (check(TokenType.LPAREN)) {
            advance();
            
            if (!check(TokenType.RPAREN)) {
                parameters ~= expect(TokenType.IDENTIFIER).value;
                
                while (check(TokenType.COMMA)) {
                    advance();
                    parameters ~= expect(TokenType.IDENTIFIER).value;
                }
            }
            
            expect(TokenType.RPAREN);
        }
        
        skipNewlines();
        
        Statement[] body;
        while (!check(TokenType.END) && !check(TokenType.EOF)) {
            body ~= parseStatement();
            skipNewlines();
        }
        
        if (check(TokenType.END)) {
            advance();
            if (check(TokenType.FUNCTION)) {
                advance();
            }
        }
        
        return new FunctionStatement(returnType, name.value, parameters, body);
    }
    
    /// Parse expression
    private Expression parseExpression() {
        return parseOrExpression();
    }
    
    /// Parse OR expression (.OR.)
    private Expression parseOrExpression() {
        Expression left = parseAndExpression();
        
        while (check(TokenType.DOT_OR)) {
            Token op = currentToken;
            advance();
            Expression right = parseAndExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse AND expression (.AND.)
    private Expression parseAndExpression() {
        Expression left = parseRelationalExpression();
        
        while (check(TokenType.DOT_AND)) {
            Token op = currentToken;
            advance();
            Expression right = parseRelationalExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse relational expression
    private Expression parseRelationalExpression() {
        Expression left = parseAdditiveExpression();
        
        if (check(TokenType.EQUAL_EQUAL) || check(TokenType.SLASH_EQUAL) ||
            check(TokenType.LESS) || check(TokenType.LESS_EQUAL) ||
            check(TokenType.GREATER) || check(TokenType.GREATER_EQUAL) ||
            check(TokenType.DOT_EQ) || check(TokenType.DOT_NE) ||
            check(TokenType.DOT_LT) || check(TokenType.DOT_LE) ||
            check(TokenType.DOT_GT) || check(TokenType.DOT_GE)) {
            Token op = currentToken;
            advance();
            Expression right = parseAdditiveExpression();
            return new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse additive expression
    private Expression parseAdditiveExpression() {
        Expression left = parseMultiplicativeExpression();
        
        while (check(TokenType.PLUS) || check(TokenType.MINUS)) {
            Token op = currentToken;
            advance();
            Expression right = parseMultiplicativeExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse multiplicative expression
    private Expression parseMultiplicativeExpression() {
        Expression left = parsePowerExpression();
        
        while (check(TokenType.STAR) || check(TokenType.SLASH)) {
            Token op = currentToken;
            advance();
            Expression right = parsePowerExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse power expression (**)
    private Expression parsePowerExpression() {
        Expression left = parseUnaryExpression();
        
        if (check(TokenType.POWER)) {
            Token op = currentToken;
            advance();
            Expression right = parsePowerExpression(); // Right associative
            return new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse unary expression
    private Expression parseUnaryExpression() {
        if (check(TokenType.PLUS) || check(TokenType.MINUS) || check(TokenType.DOT_NOT)) {
            Token op = currentToken;
            advance();
            Expression operand = parseUnaryExpression();
            return new UnaryExpression(op.value, operand);
        }
        
        return parsePrimaryExpression();
    }
    
    /// Parse primary expression
    private Expression parsePrimaryExpression() {
        // Parenthesized expression
        if (check(TokenType.LPAREN)) {
            advance();
            Expression expr = parseExpression();
            expect(TokenType.RPAREN);
            return expr;
        }
        
        // Number literal
        if (check(TokenType.NUMBER)) {
            Token token = currentToken;
            advance();
            double value = token.value.to!double;
            return new LiteralExpression(FortranValue(value), token.value);
        }
        
        // String literal
        if (check(TokenType.STRING)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression(FortranValue(token.value), "\"" ~ token.value ~ "\"");
        }
        
        // Boolean literals
        if (check(TokenType.TRUE)) {
            advance();
            return new LiteralExpression(FortranValue(true), ".TRUE.");
        }
        
        if (check(TokenType.FALSE)) {
            advance();
            return new LiteralExpression(FortranValue(false), ".FALSE.");
        }
        
        // Identifier, function call, or array subscript
        if (check(TokenType.IDENTIFIER)) {
            Token token = currentToken;
            advance();
            
            // Check for function call or array subscript
            if (check(TokenType.LPAREN)) {
                advance();
                Expression[] args;
                
                if (!check(TokenType.RPAREN)) {
                    args ~= parseExpression();
                    
                    while (check(TokenType.COMMA)) {
                        advance();
                        args ~= parseExpression();
                    }
                }
                
                expect(TokenType.RPAREN);
                
                // Could be function call or array access - treat as call for now
                return new CallExpression(token.value, args);
            }
            
            return new VariableExpression(token.value);
        }
        
        throw new ParseException("Unexpected token: " ~ currentToken.value ~ 
                                " at line " ~ currentToken.line.to!string);
    }
}
