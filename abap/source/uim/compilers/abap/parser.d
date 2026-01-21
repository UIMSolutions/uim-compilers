/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.abap.parser;

import uim.compilers.abap;

mixin(ShowModule!());

@safe:

/// Exception thrown when parsing fails
class ParseException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// ABAP Parser
class Parser {
    private Token[] tokens;
    private size_t position;
    private Token currentToken;
    
    this(Token[] tokens) {
        this.tokens = tokens;
        this.position = 0;
        this.currentToken = tokens.length > 0 ? tokens[0] : Token(TokenType.EOF, "", 0, 0);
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
            case TokenType.DATA:
                return parseDataStatement();
            case TokenType.WRITE:
                return parseWriteStatement();
            case TokenType.MOVE:
                return parseMoveStatement();
            case TokenType.IF:
                return parseIfStatement();
            case TokenType.LOOP:
                return parseLoopStatement();
            case TokenType.DO:
                return parseDoStatement();
            case TokenType.WHILE:
                return parseWhileStatement();
            case TokenType.SELECT:
                return parseSelectStatement();
            case TokenType.PERFORM:
                return parsePerformStatement();
            case TokenType.FORM:
                return parseFormStatement();
            case TokenType.CLASS:
                return parseClassStatement();
            case TokenType.REPORT:
                return parseReportStatement();
            default:
                throw new ParseException(
                    format("Unexpected token %s at line %d, column %d",
                        currentToken.type, currentToken.line, currentToken.column)
                );
        }
    }
    
    /// Parse DATA statement
    private DataStatement parseDataStatement() {
        expect(TokenType.DATA);
        
        Token varName = expect(TokenType.IDENTIFIER);
        DataType dataType = null;
        Expression initialValue = null;
        
        // Parse TYPE clause
        if (check(TokenType.TYPE)) {
            advance();
            dataType = parseDataType();
        }
        
        // Parse VALUE clause
        if (check(TokenType.VALUE)) {
            advance();
            initialValue = parseExpression();
        }
        
        expect(TokenType.PERIOD);
        
        return new DataStatement(varName.value, dataType, initialValue);
    }
    
    /// Parse data type
    private DataType parseDataType() {
        string typeName;
        int length = 0;
        
        switch (currentToken.type) {
            case TokenType.STRING_TYPE:
            case TokenType.INTEGER_TYPE:
            case TokenType.CHAR:
            case TokenType.PACKED:
            case TokenType.FLOAT_TYPE:
            case TokenType.DATE_TYPE:
            case TokenType.TIME:
                typeName = currentToken.value;
                advance();
                break;
            case TokenType.IDENTIFIER:
                typeName = currentToken.value;
                advance();
                break;
            default:
                throw new ParseException(
                    format("Expected data type but got %s", currentToken.type)
                );
        }
        
        // Check for length specification
        if (check(TokenType.LPAREN)) {
            advance();
            Token lengthToken = expect(TokenType.NUMBER);
            length = lengthToken.value.to!int;
            expect(TokenType.RPAREN);
        }
        
        return new DataType(typeName, length);
    }
    
    /// Parse WRITE statement
    private WriteStatement parseWriteStatement() {
        expect(TokenType.WRITE);
        Expression expr = parseExpression();
        expect(TokenType.PERIOD);
        return new WriteStatement(expr);
    }
    
    /// Parse MOVE statement
    private MoveStatement parseMoveStatement() {
        expect(TokenType.MOVE);
        Expression source = parseExpression();
        expect(TokenType.TO);
        Expression target = parseExpression();
        expect(TokenType.PERIOD);
        return new MoveStatement(source, target);
    }
    
    /// Parse IF statement
    private IfStatement parseIfStatement() {
        expect(TokenType.IF);
        Expression condition = parseExpression();
        expect(TokenType.PERIOD);
        
        auto stmt = new IfStatement(condition);
        
        // Parse THEN block
        while (!check(TokenType.ELSE) && !check(TokenType.ENDIF) && !check(TokenType.EOF)) {
            stmt.thenStatements ~= parseStatement();
        }
        
        // Parse ELSE block
        if (check(TokenType.ELSE)) {
            advance();
            expect(TokenType.PERIOD);
            while (!check(TokenType.ENDIF) && !check(TokenType.EOF)) {
                stmt.elseStatements ~= parseStatement();
            }
        }
        
        expect(TokenType.ENDIF);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse LOOP statement
    private LoopStatement parseLoopStatement() {
        expect(TokenType.LOOP);
        
        Expression collection = null;
        if (check(TokenType.AT)) {
            advance();
            collection = parseExpression();
        }
        
        expect(TokenType.PERIOD);
        
        auto stmt = new LoopStatement(collection);
        
        // Parse loop body
        while (!check(TokenType.ENDLOOP) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.ENDLOOP);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse DO statement
    private DoStatement parseDoStatement() {
        expect(TokenType.DO);
        
        Expression times = null;
        if (check(TokenType.NUMBER)) {
            times = parseExpression();
            // Optionally skip TIMES keyword
            if (check(TokenType.IDENTIFIER) && currentToken.value == "TIMES") {
                advance();
            }
        }
        
        expect(TokenType.PERIOD);
        
        auto stmt = new DoStatement(times);
        
        // Parse do body
        while (!check(TokenType.ENDDO) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.ENDDO);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse WHILE statement
    private WhileStatement parseWhileStatement() {
        expect(TokenType.WHILE);
        Expression condition = parseExpression();
        expect(TokenType.PERIOD);
        
        auto stmt = new WhileStatement(condition);
        
        // Parse while body
        while (!check(TokenType.ENDWHILE) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.ENDWHILE);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse SELECT statement
    private SelectStatement parseSelectStatement() {
        expect(TokenType.SELECT);
        
        // Parse field list or *
        string[] fields;
        if (check(TokenType.STAR)) {
            advance();
        } else {
            fields ~= expect(TokenType.IDENTIFIER).value;
            while (check(TokenType.COMMA) || check(TokenType.IDENTIFIER)) {
                if (check(TokenType.COMMA)) advance();
                fields ~= expect(TokenType.IDENTIFIER).value;
            }
        }
        
        expect(TokenType.FROM);
        Token tableName = expect(TokenType.IDENTIFIER);
        
        auto stmt = new SelectStatement(tableName.value);
        stmt.fields = fields;
        
        // Parse INTO clause
        if (check(TokenType.INTO)) {
            advance();
            Token intoVar = expect(TokenType.IDENTIFIER);
            stmt.intoVariable = intoVar.value;
        }
        
        // Parse WHERE clause
        if (check(TokenType.WHERE)) {
            advance();
            stmt.whereClause = parseExpression();
        }
        
        expect(TokenType.PERIOD);
        
        // Check for ENDSELECT (loop-style SELECT)
        if (!check(TokenType.ENDSELECT)) {
            // Single record SELECT
            return stmt;
        }
        
        // Parse SELECT...ENDSELECT body
        while (!check(TokenType.ENDSELECT) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.ENDSELECT);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse PERFORM statement
    private PerformStatement parsePerformStatement() {
        expect(TokenType.PERFORM);
        Token subroutineName = expect(TokenType.IDENTIFIER);
        
        auto stmt = new PerformStatement(subroutineName.value);
        
        // Parse USING clause
        if (check(TokenType.USING)) {
            advance();
            stmt.parameters ~= parseExpression();
            while (check(TokenType.COMMA) || check(TokenType.IDENTIFIER) || check(TokenType.NUMBER)) {
                if (check(TokenType.COMMA)) advance();
                stmt.parameters ~= parseExpression();
            }
        }
        
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse FORM statement
    private FormStatement parseFormStatement() {
        expect(TokenType.FORM);
        Token formName = expect(TokenType.IDENTIFIER);
        
        auto stmt = new FormStatement(formName.value);
        
        // Parse USING clause
        if (check(TokenType.USING)) {
            advance();
            stmt.parameters ~= expect(TokenType.IDENTIFIER).value;
            while (check(TokenType.IDENTIFIER)) {
                stmt.parameters ~= expect(TokenType.IDENTIFIER).value;
            }
        }
        
        expect(TokenType.PERIOD);
        
        // Parse form body
        while (!check(TokenType.ENDFORM) && !check(TokenType.EOF)) {
            stmt.body ~= parseStatement();
        }
        
        expect(TokenType.ENDFORM);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse CLASS statement
    private ClassStatement parseClassStatement() {
        expect(TokenType.CLASS);
        Token className = expect(TokenType.IDENTIFIER);
        
        bool isDefinition = false;
        if (check(TokenType.DEFINITION)) {
            advance();
            isDefinition = true;
        } else if (check(TokenType.IMPLEMENTATION)) {
            advance();
            isDefinition = false;
        }
        
        expect(TokenType.PERIOD);
        
        auto stmt = new ClassStatement(className.value, isDefinition);
        
        if (isDefinition) {
            // Parse sections
            while (!check(TokenType.ENDCLASS) && !check(TokenType.EOF)) {
                if (check(TokenType.PUBLIC)) {
                    advance();
                    expect(TokenType.SECTION);
                    expect(TokenType.PERIOD);
                    while (!check(TokenType.PRIVATE) && !check(TokenType.ENDCLASS) && !check(TokenType.EOF)) {
                        if (check(TokenType.METHODS)) {
                            advance();
                            Token methodName = expect(TokenType.IDENTIFIER);
                            expect(TokenType.PERIOD);
                            stmt.publicMethods ~= new MethodStatement(methodName.value);
                        } else {
                            break;
                        }
                    }
                } else if (check(TokenType.PRIVATE)) {
                    advance();
                    expect(TokenType.SECTION);
                    expect(TokenType.PERIOD);
                    while (!check(TokenType.ENDCLASS) && !check(TokenType.EOF)) {
                        if (check(TokenType.METHODS)) {
                            advance();
                            Token methodName = expect(TokenType.IDENTIFIER);
                            expect(TokenType.PERIOD);
                            stmt.privateMethods ~= new MethodStatement(methodName.value);
                        } else {
                            break;
                        }
                    }
                } else {
                    break;
                }
            }
        } else {
            // Parse implementation body
            while (!check(TokenType.ENDCLASS) && !check(TokenType.EOF)) {
                stmt.body ~= parseStatement();
            }
        }
        
        expect(TokenType.ENDCLASS);
        expect(TokenType.PERIOD);
        
        return stmt;
    }
    
    /// Parse REPORT statement
    private ReportStatement parseReportStatement() {
        expect(TokenType.REPORT);
        Token reportName = expect(TokenType.IDENTIFIER);
        expect(TokenType.PERIOD);
        return new ReportStatement(reportName.value);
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
            left = new BinaryExpression(left, "OR", right);
        }
        
        return left;
    }
    
    /// Parse AND expression
    private Expression parseAndExpression() {
        Expression left = parseComparisonExpression();
        
        while (check(TokenType.AND)) {
            advance();
            Expression right = parseComparisonExpression();
            left = new BinaryExpression(left, "AND", right);
        }
        
        return left;
    }
    
    /// Parse comparison expression
    private Expression parseComparisonExpression() {
        Expression left = parseAdditiveExpression();
        
        while (check(TokenType.EQUAL) || check(TokenType.NOT_EQUAL) ||
               check(TokenType.LESS_THAN) || check(TokenType.GREATER_THAN) ||
               check(TokenType.LESS_EQUAL) || check(TokenType.GREATER_EQUAL) ||
               check(TokenType.EQ) || check(TokenType.NE) ||
               check(TokenType.LT) || check(TokenType.LE) ||
               check(TokenType.GT) || check(TokenType.GE)) {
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
        
        while (check(TokenType.PLUS) || check(TokenType.MINUS)) {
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
        
        while (check(TokenType.STAR) || check(TokenType.SLASH)) {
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
            return new LiteralExpression(token.value);
        }
        
        // String literal
        if (check(TokenType.STRING)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression("'" ~ token.value ~ "'");
        }
        
        // Field symbol
        if (check(TokenType.FIELD_SYMBOL)) {
            Token token = currentToken;
            advance();
            return new FieldSymbolExpression(token.value);
        }
        
        // Identifier or variable
        if (check(TokenType.IDENTIFIER)) {
            Token token = currentToken;
            advance();
            return new VariableExpression(token.value);
        }
        
        // INITIAL keyword
        if (check(TokenType.INITIAL)) {
            advance();
            return new LiteralExpression("INITIAL");
        }
        
        throw new ParseException(
            format("Unexpected token %s at line %d, column %d",
                currentToken.type, currentToken.line, currentToken.column)
        );
    }
    
    /// Parse multiple statements (program)
    Program parse() {
        auto program = new Program();
        
        while (!check(TokenType.EOF)) {
            program.statements ~= parseStatement();
        }
        
        return program;
    }
}
