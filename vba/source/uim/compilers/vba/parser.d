/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.vba.parser;

import std.conv : to;
import std.format : format;
import std.variant;
import uim.compilers.vba.token;
import uim.compilers.vba.lexer;
import uim.compilers.vba.ast;

/// Exception thrown when parsing fails
class ParseException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// VBA Parser
class Parser {
    private Token[] tokens;
    private size_t position;
    private Token currentToken;
    
    this(Token[] tokens) {
        // Filter out NEWLINE tokens for easier parsing (we can add them back if needed)
        Token[] filtered;
        foreach (token; tokens) {
            if (token.type != TokenType.NEWLINE) {
                filtered ~= token;
            }
        }
        this.tokens = filtered;
        this.position = 0;
        this.currentToken = this.tokens.length > 0 ? this.tokens[0] : Token(TokenType.EOF, "", 0, 0);
    }
    
    /// Advance to the next token
    private void advance() {
        position++;
        if (position < tokens.length) {
            currentToken = tokens[position];
        } else {
            currentToken = Token(TokenType.EOF, "", 0, 0);
        }
    }
    
    /// Check if current token matches the expected type
    private bool check(TokenType type) {
        return currentToken.type == type;
    }
    
    /// Consume a token of the expected type or throw error
    private Token expect(TokenType type) {
        if (!check(type)) {
            throw new ParseException(
                format("Expected %s but got %s at line %d, column %d",
                    type, currentToken.type, currentToken.line, currentToken.column)
            );
        }
        Token token = currentToken;
        advance();
        return token;
    }
    
    /// Peek at the next token without consuming
    private Token peek(size_t offset = 1) {
        size_t peekPos = position + offset;
        if (peekPos < tokens.length) {
            return tokens[peekPos];
        }
        return Token(TokenType.EOF, "", 0, 0);
    }
    
    /// Parse a statement
    Statement parseStatement() {
        switch (currentToken.type) {
            case TokenType.DIM:
                return parseDimStatement();
            case TokenType.IF:
                return parseIfStatement();
            case TokenType.FOR:
                return parseForStatement();
            case TokenType.DO:
                return parseDoLoopStatement();
            case TokenType.SUB:
                return parseSubStatement();
            case TokenType.FUNCTION:
                return parseFunctionStatement();
            case TokenType.CALL:
                return parseCallStatement();
            case TokenType.EXIT:
                return parseExitStatement();
            case TokenType.IDENTIFIER:
                // Could be assignment or procedure call
                if (peek().type == TokenType.EQUAL) {
                    return parseAssignmentStatement();
                } else {
                    return parseExpressionStatement();
                }
            default:
                throw new ParseException(
                    format("Unexpected token %s at line %d, column %d",
                        currentToken.type, currentToken.line, currentToken.column)
                );
        }
    }
    
    /// Parse DIM statement
    private DimStatement parseDimStatement() {
        expect(TokenType.DIM);
        Token varName = expect(TokenType.IDENTIFIER);
        
        DataType dataType = null;
        Expression initialValue = null;
        
        // Parse AS clause
        if (check(TokenType.AS)) {
            advance();
            dataType = parseDataType();
        }
        
        // Parse initial value (= expression)
        if (check(TokenType.EQUAL)) {
            advance();
            initialValue = parseExpression();
        }
        
        return new DimStatement(varName.value, dataType, initialValue);
    }
    
    /// Parse data type
    private DataType parseDataType() {
        string typeName;
        
        switch (currentToken.type) {
            case TokenType.INTEGER:
            case TokenType.LONG:
            case TokenType.SINGLE:
            case TokenType.DOUBLE:
            case TokenType.STRING_TYPE:
            case TokenType.BOOLEAN:
            case TokenType.VARIANT:
            case TokenType.OBJECT:
            case TokenType.BYTE:
            case TokenType.DATE:
            case TokenType.CURRENCY:
                typeName = currentToken.value;
                advance();
                break;
            default:
                throw new ParseException(
                    format("Expected data type but got %s", currentToken.type)
                );
        }
        
        return new DataType(typeName);
    }
    
    /// Parse assignment statement
    private AssignmentStatement parseAssignmentStatement() {
        Token varName = expect(TokenType.IDENTIFIER);
        expect(TokenType.EQUAL);
        Expression value = parseExpression();
        return new AssignmentStatement(varName.value, value);
    }
    
    /// Parse IF statement
    private IfStatement parseIfStatement() {
        expect(TokenType.IF);
        Expression condition = parseExpression();
        expect(TokenType.THEN);
        
        auto stmt = new IfStatement(condition);
        
        // Parse THEN block
        while (!check(TokenType.ELSE) && !check(TokenType.ELSEIF) && 
               !check(TokenType.END_IF) && !check(TokenType.EOF)) {
            stmt.thenStatements ~= parseStatement();
        }
        
        // Parse ELSE block
        if (check(TokenType.ELSE)) {
            advance();
            while (!check(TokenType.END_IF) && !check(TokenType.EOF)) {
                stmt.elseStatements ~= parseStatement();
            }
        }
        
        expect(TokenType.END_IF);
        
        return stmt;
    }
    
    /// Parse FOR statement
    private ForStatement parseForStatement() {
        expect(TokenType.FOR);
        Token loopVar = expect(TokenType.IDENTIFIER);
        expect(TokenType.EQUAL);
        Expression startValue = parseExpression();
        expect(TokenType.TO);
        Expression endValue = parseExpression();
        
        Expression stepValue = null;
        if (check(TokenType.STEP)) {
            advance();
            stepValue = parseExpression();
        }
        
        auto stmt = new ForStatement(loopVar.value, startValue, endValue, stepValue);
        
        // Parse loop body
        while (!check(TokenType.NEXT) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.NEXT);
        // Optionally consume loop variable after NEXT
        if (check(TokenType.IDENTIFIER)) {
            advance();
        }
        
        return stmt;
    }
    
    /// Parse DO...LOOP statement
    private DoLoopStatement parseDoLoopStatement() {
        expect(TokenType.DO);
        
        Expression condition = null;
        bool isWhile = true;
        bool checkAtStart = false;
        
        // Check for condition at start
        if (check(TokenType.WHILE) || check(TokenType.UNTIL)) {
            checkAtStart = true;
            isWhile = check(TokenType.WHILE);
            advance();
            condition = parseExpression();
        }
        
        auto stmt = new DoLoopStatement(condition, isWhile, checkAtStart);
        
        // Parse loop body
        while (!check(TokenType.LOOP) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.LOOP);
        
        // Check for condition at end
        if (!checkAtStart && (check(TokenType.WHILE) || check(TokenType.UNTIL))) {
            stmt.isWhile = check(TokenType.WHILE);
            advance();
            stmt.condition = parseExpression();
        }
        
        return stmt;
    }
    
    /// Parse SUB statement
    private SubStatement parseSubStatement() {
        expect(TokenType.SUB);
        Token name = expect(TokenType.IDENTIFIER);
        
        auto stmt = new SubStatement(name.value);
        
        // Parse parameters
        if (check(TokenType.LPAREN)) {
            advance();
            if (!check(TokenType.RPAREN)) {
                stmt.parameters ~= expect(TokenType.IDENTIFIER).value;
                // Skip optional type annotation for parameters
                if (check(TokenType.AS)) {
                    advance();
                    parseDataType(); // Parse but don't store parameter type
                }
                while (check(TokenType.COMMA)) {
                    advance();
                    stmt.parameters ~= expect(TokenType.IDENTIFIER).value;
                    // Skip optional type annotation for parameters
                    if (check(TokenType.AS)) {
                        advance();
                        parseDataType(); // Parse but don't store parameter type
                    }
                }
            }
            expect(TokenType.RPAREN);
        }
        
        // Parse body
        while (!check(TokenType.END_SUB) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.END_SUB);
        
        return stmt;
    }
    
    /// Parse FUNCTION statement
    private FunctionStatement parseFunctionStatement() {
        expect(TokenType.FUNCTION);
        Token name = expect(TokenType.IDENTIFIER);
        
        DataType returnType = null;
        
        // Parse parameters
        string[] parameters;
        if (check(TokenType.LPAREN)) {
            advance();
            if (!check(TokenType.RPAREN)) {
                parameters ~= expect(TokenType.IDENTIFIER).value;
                // Skip optional type annotation for parameters
                if (check(TokenType.AS)) {
                    advance();
                    parseDataType(); // Parse but don't store parameter type
                }
                while (check(TokenType.COMMA)) {
                    advance();
                    parameters ~= expect(TokenType.IDENTIFIER).value;
                    // Skip optional type annotation for parameters
                    if (check(TokenType.AS)) {
                        advance();
                        parseDataType(); // Parse but don't store parameter type
                    }
                }
            }
            expect(TokenType.RPAREN);
        }
        
        // Parse return type
        if (check(TokenType.AS)) {
            advance();
            returnType = parseDataType();
        }
        
        auto stmt = new FunctionStatement(name.value, returnType);
        stmt.parameters = parameters;
        
        // Parse body
        while (!check(TokenType.END_FUNCTION) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.END_FUNCTION);
        
        return stmt;
    }
    
    /// Parse CALL statement
    private CallStatement parseCallStatement() {
        expect(TokenType.CALL);
        Token funcName = expect(TokenType.IDENTIFIER);
        
        Expression[] args;
        if (check(TokenType.LPAREN)) {
            advance();
            if (!check(TokenType.RPAREN)) {
                args ~= parseExpression();
                while (check(TokenType.COMMA)) {
                    advance();
                    args ~= parseExpression();
                }
            }
            expect(TokenType.RPAREN);
        }
        
        return new CallStatement(new CallExpression(funcName.value, args));
    }
    
    /// Parse expression statement (procedure call without CALL keyword)
    private ExpressionStatement parseExpressionStatement() {
        Expression expr = parsePrimaryExpression();
        return new ExpressionStatement(expr);
    }
    
    /// Parse EXIT statement
    private ExitStatement parseExitStatement() {
        expect(TokenType.EXIT);
        string exitType = "";
        
        if (check(TokenType.SUB) || check(TokenType.FUNCTION) || 
            check(TokenType.FOR) || check(TokenType.DO)) {
            exitType = currentToken.value;
            advance();
        }
        
        return new ExitStatement(exitType);
    }
    
    /// Parse an expression
    private Expression parseExpression() {
        return parseOrExpression();
    }
    
    /// Parse OR expression
    private Expression parseOrExpression() {
        Expression left = parseAndExpression();
        
        while (check(TokenType.OR)) {
            advance();
            Expression right = parseAndExpression();
            left = new BinaryExpression(left, "Or", right);
        }
        
        return left;
    }
    
    /// Parse AND expression
    private Expression parseAndExpression() {
        Expression left = parseComparisonExpression();
        
        while (check(TokenType.AND)) {
            advance();
            Expression right = parseComparisonExpression();
            left = new BinaryExpression(left, "And", right);
        }
        
        return left;
    }
    
    /// Parse comparison expression
    private Expression parseComparisonExpression() {
        Expression left = parseAdditiveExpression();
        
        while (check(TokenType.EQUAL) || check(TokenType.NOT_EQUAL) ||
               check(TokenType.LESS_THAN) || check(TokenType.GREATER_THAN) ||
               check(TokenType.LESS_EQUAL) || check(TokenType.GREATER_EQUAL)) {
            string op = currentToken.value;
            advance();
            Expression right = parseAdditiveExpression();
            left = new BinaryExpression(left, op, right);
        }
        
        return left;
    }
    
    /// Parse additive expression
    private Expression parseAdditiveExpression() {
        Expression left = parseMultiplicativeExpression();
        
        while (check(TokenType.PLUS) || check(TokenType.MINUS) || check(TokenType.AMPERSAND)) {
            string op = currentToken.value;
            advance();
            Expression right = parseMultiplicativeExpression();
            left = new BinaryExpression(left, op, right);
        }
        
        return left;
    }
    
    /// Parse multiplicative expression
    private Expression parseMultiplicativeExpression() {
        Expression left = parseUnaryExpression();
        
        while (check(TokenType.STAR) || check(TokenType.SLASH) || 
               check(TokenType.BACKSLASH) || check(TokenType.MOD)) {
            string op = currentToken.value;
            advance();
            Expression right = parseUnaryExpression();
            left = new BinaryExpression(left, op, right);
        }
        
        return left;
    }
    
    /// Parse unary expression
    private Expression parseUnaryExpression() {
        if (check(TokenType.NOT) || check(TokenType.MINUS)) {
            string op = currentToken.value;
            advance();
            return new UnaryExpression(op, parseUnaryExpression());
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
            double numValue = token.value.to!double;
            return new LiteralExpression(Variant(numValue), token.value);
        }
        
        // String literal
        if (check(TokenType.STRING)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression(Variant(token.value), "\"" ~ token.value ~ "\"");
        }
        
        // Boolean literals
        if (check(TokenType.TRUE)) {
            advance();
            return new LiteralExpression(Variant(true), "True");
        }
        
        if (check(TokenType.FALSE)) {
            advance();
            return new LiteralExpression(Variant(false), "False");
        }
        
        // Built-in functions
        if (check(TokenType.MSGBOX) || check(TokenType.INPUTBOX) ||
            check(TokenType.LEN) || check(TokenType.MID) ||
            check(TokenType.LEFT) || check(TokenType.RIGHT)) {
            Token funcToken = currentToken;
            advance();
            
            Expression[] args;
            if (check(TokenType.LPAREN)) {
                advance();
                if (!check(TokenType.RPAREN)) {
                    args ~= parseExpression();
                    while (check(TokenType.COMMA)) {
                        advance();
                        args ~= parseExpression();
                    }
                }
                expect(TokenType.RPAREN);
            }
            
            return new CallExpression(funcToken.value, args);
        }
        
        // Identifier or function call
        if (check(TokenType.IDENTIFIER)) {
            Token token = currentToken;
            advance();
            
            // Check for function call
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
                return new CallExpression(token.value, args);
            }
            
            // Check for member access
            if (check(TokenType.DOT)) {
                advance();
                Token memberToken = expect(TokenType.IDENTIFIER);
                return new MemberAccessExpression(new VariableExpression(token.value), memberToken.value);
            }
            
            return new VariableExpression(token.value);
        }
        
        throw new ParseException(
            format("Unexpected token %s at line %d, column %d",
                currentToken.type, currentToken.line, currentToken.column)
        );
    }
    
    /// Parse complete program
    Program parse() {
        auto program = new Program();
        
        while (!check(TokenType.EOF)) {
            program.statements ~= parseStatement();
        }
        
        return program;
    }
}
