/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.javascript.parser;

import uim.compilers.javascript;

mixin(ShowModule!());

@safe:

/// Exception thrown during parsing
class ParseException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// JavaScript Parser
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
    
    /// Parse the entire program
    Program parse() {
        Statement[] statements;
        
        while (!check(TokenType.EOF)) {
            statements ~= parseStatement();
        }
        
        return new Program(statements);
    }
    
    /// Parse a statement
    private Statement parseStatement() {
        // Variable declarations
        if (check(TokenType.VAR) || check(TokenType.LET) || check(TokenType.CONST)) {
            return parseVariableDeclaration();
        }
        
        // Function declaration
        if (check(TokenType.FUNCTION)) {
            return parseFunctionDeclaration();
        }
        
        // If statement
        if (check(TokenType.IF)) {
            return parseIfStatement();
        }
        
        // While statement
        if (check(TokenType.WHILE)) {
            return parseWhileStatement();
        }
        
        // Do-while statement
        if (check(TokenType.DO)) {
            return parseDoWhileStatement();
        }
        
        // For statement
        if (check(TokenType.FOR)) {
            return parseForStatement();
        }
        
        // Return statement
        if (check(TokenType.RETURN)) {
            return parseReturnStatement();
        }
        
        // Break statement
        if (check(TokenType.BREAK)) {
            advance();
            consumeSemicolon();
            return new BreakStatement();
        }
        
        // Continue statement
        if (check(TokenType.CONTINUE)) {
            advance();
            consumeSemicolon();
            return new ContinueStatement();
        }
        
        // Block statement
        if (check(TokenType.LBRACE)) {
            return parseBlockStatement();
        }
        
        // Empty statement
        if (check(TokenType.SEMICOLON)) {
            advance();
            return new EmptyStatement();
        }
        
        // Expression statement
        return parseExpressionStatement();
    }
    
    /// Parse variable declaration
    private VariableDeclaration parseVariableDeclaration() {
        string kind;
        if (check(TokenType.VAR)) {
            kind = "var";
        } else if (check(TokenType.LET)) {
            kind = "let";
        } else {
            kind = "const";
        }
        advance();
        
        string[] identifiers;
        Expression[] initializers;
        
        // Parse first declarator
        Token id = expect(TokenType.IDENTIFIER);
        identifiers ~= id.value;
        
        if (check(TokenType.EQUAL)) {
            advance();
            initializers ~= parseAssignmentExpression();
        } else {
            initializers ~= null;
        }
        
        // Parse additional declarators
        while (check(TokenType.COMMA)) {
            advance();
            id = expect(TokenType.IDENTIFIER);
            identifiers ~= id.value;
            
            if (check(TokenType.EQUAL)) {
                advance();
                initializers ~= parseAssignmentExpression();
            } else {
                initializers ~= null;
            }
        }
        
        consumeSemicolon();
        return new VariableDeclaration(kind, identifiers, initializers);
    }
    
    /// Parse function declaration
    private FunctionDeclaration parseFunctionDeclaration() {
        expect(TokenType.FUNCTION);
        Token name = expect(TokenType.IDENTIFIER);
        
        expect(TokenType.LPAREN);
        string[] parameters;
        
        if (!check(TokenType.RPAREN)) {
            parameters ~= expect(TokenType.IDENTIFIER).value;
            
            while (check(TokenType.COMMA)) {
                advance();
                parameters ~= expect(TokenType.IDENTIFIER).value;
            }
        }
        
        expect(TokenType.RPAREN);
        expect(TokenType.LBRACE);
        
        Statement[] body;
        while (!check(TokenType.RBRACE) && !check(TokenType.EOF)) {
            body ~= parseStatement();
        }
        
        expect(TokenType.RBRACE);
        
        return new FunctionDeclaration(name.value, parameters, body);
    }
    
    /// Parse if statement
    private IfStatement parseIfStatement() {
        expect(TokenType.IF);
        expect(TokenType.LPAREN);
        Expression test = parseExpression();
        expect(TokenType.RPAREN);
        
        Statement consequent = parseStatement();
        Statement alternate = null;
        
        if (check(TokenType.ELSE)) {
            advance();
            alternate = parseStatement();
        }
        
        return new IfStatement(test, consequent, alternate);
    }
    
    /// Parse while statement
    private WhileStatement parseWhileStatement() {
        expect(TokenType.WHILE);
        expect(TokenType.LPAREN);
        Expression test = parseExpression();
        expect(TokenType.RPAREN);
        
        Statement body = parseStatement();
        
        return new WhileStatement(test, body);
    }
    
    /// Parse do-while statement
    private DoWhileStatement parseDoWhileStatement() {
        expect(TokenType.DO);
        Statement body = parseStatement();
        expect(TokenType.WHILE);
        expect(TokenType.LPAREN);
        Expression test = parseExpression();
        expect(TokenType.RPAREN);
        consumeSemicolon();
        
        return new DoWhileStatement(body, test);
    }
    
    /// Parse for statement
    private ForStatement parseForStatement() {
        expect(TokenType.FOR);
        expect(TokenType.LPAREN);
        
        // Parse init
        Statement init = null;
        if (!check(TokenType.SEMICOLON)) {
            if (check(TokenType.VAR) || check(TokenType.LET) || check(TokenType.CONST)) {
                // Parse variable declaration without consuming the semicolon
                string kind;
                if (check(TokenType.VAR)) {
                    kind = "var";
                } else if (check(TokenType.LET)) {
                    kind = "let";
                } else {
                    kind = "const";
                }
                advance();
                
                string[] identifiers;
                Expression[] initializers;
                
                Token id = expect(TokenType.IDENTIFIER);
                identifiers ~= id.value;
                
                if (check(TokenType.EQUAL)) {
                    advance();
                    initializers ~= parseAssignmentExpression();
                } else {
                    initializers ~= null;
                }
                
                while (check(TokenType.COMMA)) {
                    advance();
                    id = expect(TokenType.IDENTIFIER);
                    identifiers ~= id.value;
                    
                    if (check(TokenType.EQUAL)) {
                        advance();
                        initializers ~= parseAssignmentExpression();
                    } else {
                        initializers ~= null;
                    }
                }
                
                init = new VariableDeclaration(kind, identifiers, initializers);
            } else {
                Expression expr = parseExpression();
                init = new ExpressionStatement(expr);
            }
        }
        expect(TokenType.SEMICOLON);
        
        // Parse test
        Expression test = null;
        if (!check(TokenType.SEMICOLON)) {
            test = parseExpression();
        }
        expect(TokenType.SEMICOLON);
        
        // Parse update
        Expression update = null;
        if (!check(TokenType.RPAREN)) {
            update = parseExpression();
        }
        expect(TokenType.RPAREN);
        
        Statement body = parseStatement();
        
        return new ForStatement(init, test, update, body);
    }
    
    /// Parse return statement
    private ReturnStatement parseReturnStatement() {
        expect(TokenType.RETURN);
        
        Expression argument = null;
        if (!check(TokenType.SEMICOLON) && !check(TokenType.RBRACE) && !check(TokenType.EOF)) {
            argument = parseExpression();
        }
        
        consumeSemicolon();
        return new ReturnStatement(argument);
    }
    
    /// Parse block statement
    private BlockStatement parseBlockStatement() {
        expect(TokenType.LBRACE);
        
        Statement[] statements;
        while (!check(TokenType.RBRACE) && !check(TokenType.EOF)) {
            statements ~= parseStatement();
        }
        
        expect(TokenType.RBRACE);
        return new BlockStatement(statements);
    }
    
    /// Parse expression statement
    private ExpressionStatement parseExpressionStatement() {
        Expression expr = parseExpression();
        consumeSemicolon();
        return new ExpressionStatement(expr);
    }
    
    /// Parse expression
    private Expression parseExpression() {
        return parseCommaExpression();
    }
    
    /// Parse comma expression (lowest precedence)
    private Expression parseCommaExpression() {
        Expression left = parseAssignmentExpression();
        
        while (check(TokenType.COMMA)) {
            advance();
            Expression right = parseAssignmentExpression();
            // For simplicity, we'll just return the last expression
            left = right;
        }
        
        return left;
    }
    
    /// Parse assignment expression
    private Expression parseAssignmentExpression() {
        Expression left = parseConditionalExpression();
        
        if (check(TokenType.EQUAL) || check(TokenType.PLUS_EQUAL) || 
            check(TokenType.MINUS_EQUAL) || check(TokenType.STAR_EQUAL) || 
            check(TokenType.SLASH_EQUAL) || check(TokenType.PERCENT_EQUAL)) {
            Token op = currentToken;
            advance();
            Expression right = parseAssignmentExpression();
            return new AssignmentExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse conditional (ternary) expression
    private Expression parseConditionalExpression() {
        Expression test = parseLogicalOrExpression();
        
        if (check(TokenType.QUESTION)) {
            advance();
            Expression consequent = parseExpression();
            expect(TokenType.COLON);
            Expression alternate = parseExpression();
            return new ConditionalExpression(test, consequent, alternate);
        }
        
        return test;
    }
    
    /// Parse logical OR expression
    private Expression parseLogicalOrExpression() {
        Expression left = parseLogicalAndExpression();
        
        while (check(TokenType.OR)) {
            Token op = currentToken;
            advance();
            Expression right = parseLogicalAndExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse logical AND expression
    private Expression parseLogicalAndExpression() {
        Expression left = parseBitwiseOrExpression();
        
        while (check(TokenType.AND)) {
            Token op = currentToken;
            advance();
            Expression right = parseBitwiseOrExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse bitwise OR expression
    private Expression parseBitwiseOrExpression() {
        Expression left = parseBitwiseXorExpression();
        
        while (check(TokenType.BITWISE_OR)) {
            Token op = currentToken;
            advance();
            Expression right = parseBitwiseXorExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse bitwise XOR expression
    private Expression parseBitwiseXorExpression() {
        Expression left = parseBitwiseAndExpression();
        
        while (check(TokenType.BITWISE_XOR)) {
            Token op = currentToken;
            advance();
            Expression right = parseBitwiseAndExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse bitwise AND expression
    private Expression parseBitwiseAndExpression() {
        Expression left = parseEqualityExpression();
        
        while (check(TokenType.BITWISE_AND)) {
            Token op = currentToken;
            advance();
            Expression right = parseEqualityExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse equality expression (==, !=, ===, !==)
    private Expression parseEqualityExpression() {
        Expression left = parseRelationalExpression();
        
        while (check(TokenType.EQUAL_EQUAL) || check(TokenType.NOT_EQUAL) ||
               check(TokenType.EQUAL_EQUAL_EQUAL) || check(TokenType.NOT_EQUAL_EQUAL)) {
            Token op = currentToken;
            advance();
            Expression right = parseRelationalExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse relational expression (<, >, <=, >=)
    private Expression parseRelationalExpression() {
        Expression left = parseShiftExpression();
        
        while (check(TokenType.LESS) || check(TokenType.GREATER) ||
               check(TokenType.LESS_EQUAL) || check(TokenType.GREATER_EQUAL)) {
            Token op = currentToken;
            advance();
            Expression right = parseShiftExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse shift expression (<<, >>, >>>)
    private Expression parseShiftExpression() {
        Expression left = parseAdditiveExpression();
        
        while (check(TokenType.LEFT_SHIFT) || check(TokenType.RIGHT_SHIFT) ||
               check(TokenType.UNSIGNED_RIGHT_SHIFT)) {
            Token op = currentToken;
            advance();
            Expression right = parseAdditiveExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse additive expression (+, -)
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
    
    /// Parse multiplicative expression (*, /, %)
    private Expression parseMultiplicativeExpression() {
        Expression left = parseUnaryExpression();
        
        while (check(TokenType.STAR) || check(TokenType.SLASH) || check(TokenType.PERCENT)) {
            Token op = currentToken;
            advance();
            Expression right = parseUnaryExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    /// Parse unary expression (!, ~, +, -, ++, --, typeof, delete, void)
    private Expression parseUnaryExpression() {
        if (check(TokenType.NOT) || check(TokenType.BITWISE_NOT) ||
            check(TokenType.PLUS) || check(TokenType.MINUS) ||
            check(TokenType.PLUS_PLUS) || check(TokenType.MINUS_MINUS) ||
            check(TokenType.TYPEOF) || check(TokenType.DELETE) || check(TokenType.VOID)) {
            Token op = currentToken;
            advance();
            Expression operand = parseUnaryExpression();
            return new UnaryExpression(op.value, operand, true);
        }
        
        return parsePostfixExpression();
    }
    
    /// Parse postfix expression (++, --)
    private Expression parsePostfixExpression() {
        Expression expr = parseCallExpression();
        
        if (check(TokenType.PLUS_PLUS) || check(TokenType.MINUS_MINUS)) {
            Token op = currentToken;
            advance();
            return new UnaryExpression(op.value, expr, false);
        }
        
        return expr;
    }
    
    /// Parse call/member expression
    private Expression parseCallExpression() {
        Expression expr = parsePrimaryExpression();
        
        while (true) {
            if (check(TokenType.LPAREN)) {
                // Function call
                advance();
                Expression[] arguments;
                
                if (!check(TokenType.RPAREN)) {
                    arguments ~= parseAssignmentExpression();
                    
                    while (check(TokenType.COMMA)) {
                        advance();
                        arguments ~= parseAssignmentExpression();
                    }
                }
                
                expect(TokenType.RPAREN);
                expr = new CallExpression(expr, arguments);
            } else if (check(TokenType.DOT)) {
                // Member access
                advance();
                Token prop = expect(TokenType.IDENTIFIER);
                expr = new MemberExpression(expr, new IdentifierExpression(prop.value), false);
            } else if (check(TokenType.LBRACKET)) {
                // Computed member access
                advance();
                Expression prop = parseExpression();
                expect(TokenType.RBRACKET);
                expr = new MemberExpression(expr, prop, true);
            } else {
                break;
            }
        }
        
        return expr;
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
        
        // Array literal
        if (check(TokenType.LBRACKET)) {
            return parseArrayLiteral();
        }
        
        // Object literal
        if (check(TokenType.LBRACE)) {
            return parseObjectLiteral();
        }
        
        // Function expression
        if (check(TokenType.FUNCTION)) {
            return parseFunctionExpression();
        }
        
        // Number literal
        if (check(TokenType.NUMBER)) {
            Token token = currentToken;
            advance();
            double value = token.value.to!double;
            return new LiteralExpression(JSValue(value), token.value);
        }
        
        // String literal
        if (check(TokenType.STRING)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression(JSValue(token.value), "\"" ~ token.value ~ "\"");
        }
        
        // Boolean literals
        if (check(TokenType.TRUE)) {
            advance();
            return new LiteralExpression(JSValue(true), "true");
        }
        
        if (check(TokenType.FALSE)) {
            advance();
            return new LiteralExpression(JSValue(false), "false");
        }
        
        // Null literal
        if (check(TokenType.NULL)) {
            advance();
            return new LiteralExpression(JSValue(null), "null");
        }
        
        // Undefined literal
        if (check(TokenType.UNDEFINED)) {
            advance();
            return new LiteralExpression(JSValue(null), "undefined");
        }
        
        // This keyword
        if (check(TokenType.THIS)) {
            Token token = currentToken;
            advance();
            return new IdentifierExpression(token.value);
        }
        
        // Identifier
        if (check(TokenType.IDENTIFIER)) {
            Token token = currentToken;
            advance();
            return new IdentifierExpression(token.value);
        }
        
        throw new ParseException("Unexpected token: " ~ currentToken.value ~ 
                                " at line " ~ currentToken.line.to!string);
    }
    
    /// Parse array literal
    private ArrayExpression parseArrayLiteral() {
        expect(TokenType.LBRACKET);
        
        Expression[] elements;
        
        if (!check(TokenType.RBRACKET)) {
            elements ~= parseAssignmentExpression();
            
            while (check(TokenType.COMMA)) {
                advance();
                if (!check(TokenType.RBRACKET)) { // Allow trailing comma
                    elements ~= parseAssignmentExpression();
                }
            }
        }
        
        expect(TokenType.RBRACKET);
        return new ArrayExpression(elements);
    }
    
    /// Parse object literal
    private ObjectExpression parseObjectLiteral() {
        expect(TokenType.LBRACE);
        
        string[] keys;
        Expression[] values;
        
        if (!check(TokenType.RBRACE)) {
            // Parse first property
            Token key = expect(TokenType.IDENTIFIER);
            keys ~= key.value;
            expect(TokenType.COLON);
            values ~= parseAssignmentExpression();
            
            while (check(TokenType.COMMA)) {
                advance();
                if (!check(TokenType.RBRACE)) { // Allow trailing comma
                    key = expect(TokenType.IDENTIFIER);
                    keys ~= key.value;
                    expect(TokenType.COLON);
                    values ~= parseAssignmentExpression();
                }
            }
        }
        
        expect(TokenType.RBRACE);
        return new ObjectExpression(keys, values);
    }
    
    /// Parse function expression
    private FunctionExpression parseFunctionExpression() {
        expect(TokenType.FUNCTION);
        
        string name = "";
        if (check(TokenType.IDENTIFIER)) {
            name = currentToken.value;
            advance();
        }
        
        expect(TokenType.LPAREN);
        string[] parameters;
        
        if (!check(TokenType.RPAREN)) {
            parameters ~= expect(TokenType.IDENTIFIER).value;
            
            while (check(TokenType.COMMA)) {
                advance();
                parameters ~= expect(TokenType.IDENTIFIER).value;
            }
        }
        
        expect(TokenType.RPAREN);
        expect(TokenType.LBRACE);
        
        Statement[] body;
        while (!check(TokenType.RBRACE) && !check(TokenType.EOF)) {
            body ~= parseStatement();
        }
        
        expect(TokenType.RBRACE);
        
        return new FunctionExpression(parameters, body, name);
    }
    
    /// Consume optional semicolon
    private void consumeSemicolon() {
        if (check(TokenType.SEMICOLON)) {
            advance();
        }
        // In JavaScript, semicolons are often optional due to automatic semicolon insertion
    }
}
