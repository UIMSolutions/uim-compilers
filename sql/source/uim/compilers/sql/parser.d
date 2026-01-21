/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module sqlcompiler.parser;

import std.conv : to;
import std.format : format;
import sqlcompiler.token;
import sqlcompiler.lexer;
import sqlcompiler.ast;

/// Exception thrown when parsing fails
class ParseException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// SQL Parser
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
            case TokenType.SELECT:
                return parseSelectStatement();
            case TokenType.INSERT:
                return parseInsertStatement();
            case TokenType.UPDATE:
                return parseUpdateStatement();
            case TokenType.DELETE:
                return parseDeleteStatement();
            case TokenType.CREATE:
                return parseCreateStatement();
            case TokenType.DROP:
                return parseDropStatement();
            default:
                throw new ParseException(
                    format("Unexpected token %s at line %d, column %d",
                        currentToken.type, currentToken.line, currentToken.column)
                );
        }
    }
    
    /// Parse SELECT statement
    private SelectStatement parseSelectStatement() {
        auto stmt = new SelectStatement();
        
        expect(TokenType.SELECT);
        
        // Check for DISTINCT
        if (check(TokenType.DISTINCT)) {
            stmt.distinct = true;
            advance();
        }
        
        // Parse column list
        stmt.columns ~= parseExpression();
        while (check(TokenType.COMMA)) {
            advance();
            stmt.columns ~= parseExpression();
        }
        
        // FROM clause
        expect(TokenType.FROM);
        stmt.tables ~= parseIdentifier();
        while (check(TokenType.COMMA)) {
            advance();
            stmt.tables ~= parseIdentifier();
        }
        
        // WHERE clause
        if (check(TokenType.WHERE)) {
            advance();
            stmt.whereClause = parseExpression();
        }
        
        // GROUP BY clause
        if (check(TokenType.GROUP)) {
            advance();
            expect(TokenType.BY);
            stmt.groupBy ~= parseExpression();
            while (check(TokenType.COMMA)) {
                advance();
                stmt.groupBy ~= parseExpression();
            }
        }
        
        // HAVING clause
        if (check(TokenType.HAVING)) {
            advance();
            stmt.havingClause = parseExpression();
        }
        
        // ORDER BY clause
        if (check(TokenType.ORDER)) {
            advance();
            expect(TokenType.BY);
            stmt.orderBy ~= parseExpression();
            while (check(TokenType.COMMA)) {
                advance();
                stmt.orderBy ~= parseExpression();
            }
        }
        
        // LIMIT clause
        if (check(TokenType.LIMIT)) {
            advance();
            Token limitToken = expect(TokenType.NUMBER);
            stmt.limit = limitToken.value.to!int;
        }
        
        // OFFSET clause
        if (check(TokenType.OFFSET)) {
            advance();
            Token offsetToken = expect(TokenType.NUMBER);
            stmt.offset = offsetToken.value.to!int;
        }
        
        return stmt;
    }
    
    /// Parse INSERT statement
    private InsertStatement parseInsertStatement() {
        expect(TokenType.INSERT);
        expect(TokenType.INTO);
        
        auto stmt = new InsertStatement(parseIdentifier());
        
        // Parse column list if present
        if (check(TokenType.LPAREN)) {
            advance();
            Token colToken = expect(TokenType.IDENTIFIER);
            stmt.columns ~= colToken.value;
            
            while (check(TokenType.COMMA)) {
                advance();
                colToken = expect(TokenType.IDENTIFIER);
                stmt.columns ~= colToken.value;
            }
            
            expect(TokenType.RPAREN);
        }
        
        // Parse VALUES
        expect(TokenType.VALUES);
        
        // Parse value rows
        do {
            if (stmt.values.length > 0) {
                advance(); // consume comma
            }
            
            expect(TokenType.LPAREN);
            Expression[] row;
            row ~= parseExpression();
            
            while (check(TokenType.COMMA)) {
                advance();
                row ~= parseExpression();
            }
            
            expect(TokenType.RPAREN);
            stmt.values ~= row;
            
        } while (check(TokenType.COMMA));
        
        return stmt;
    }
    
    /// Parse UPDATE statement
    private UpdateStatement parseUpdateStatement() {
        expect(TokenType.UPDATE);
        
        auto stmt = new UpdateStatement(parseIdentifier());
        
        expect(TokenType.SET);
        
        // Parse SET clauses
        Token colToken = expect(TokenType.IDENTIFIER);
        stmt.columns ~= colToken.value;
        expect(TokenType.EQUAL);
        stmt.values ~= parseExpression();
        
        while (check(TokenType.COMMA)) {
            advance();
            colToken = expect(TokenType.IDENTIFIER);
            stmt.columns ~= colToken.value;
            expect(TokenType.EQUAL);
            stmt.values ~= parseExpression();
        }
        
        // WHERE clause
        if (check(TokenType.WHERE)) {
            advance();
            stmt.whereClause = parseExpression();
        }
        
        return stmt;
    }
    
    /// Parse DELETE statement
    private DeleteStatement parseDeleteStatement() {
        expect(TokenType.DELETE);
        expect(TokenType.FROM);
        
        auto stmt = new DeleteStatement(parseIdentifier());
        
        // WHERE clause
        if (check(TokenType.WHERE)) {
            advance();
            stmt.whereClause = parseExpression();
        }
        
        return stmt;
    }
    
    /// Parse CREATE statement
    private Statement parseCreateStatement() {
        expect(TokenType.CREATE);
        
        if (check(TokenType.TABLE)) {
            return parseCreateTableStatement();
        }
        
        throw new ParseException("Only CREATE TABLE is supported");
    }
    
    /// Parse CREATE TABLE statement
    private CreateTableStatement parseCreateTableStatement() {
        expect(TokenType.TABLE);
        
        auto stmt = new CreateTableStatement(parseIdentifier());
        
        expect(TokenType.LPAREN);
        
        // Parse column definitions
        stmt.columns ~= parseColumnDefinition();
        
        while (check(TokenType.COMMA)) {
            advance();
            stmt.columns ~= parseColumnDefinition();
        }
        
        expect(TokenType.RPAREN);
        
        return stmt;
    }
    
    /// Parse column definition
    private ColumnDefinition parseColumnDefinition() {
        Token nameToken = expect(TokenType.IDENTIFIER);
        DataType type = parseDataType();
        
        auto colDef = new ColumnDefinition(nameToken.value, type);
        
        // Parse constraints
        while (true) {
            if (check(TokenType.PRIMARY)) {
                advance();
                expect(TokenType.KEY);
                colDef.isPrimaryKey = true;
            } else if (check(TokenType.NOT)) {
                advance();
                expect(TokenType.NULL);
                colDef.isNotNull = true;
            } else if (check(TokenType.UNIQUE)) {
                advance();
                colDef.isUnique = true;
            } else if (check(TokenType.DEFAULT)) {
                advance();
                colDef.defaultValue = parseExpression();
            } else {
                break;
            }
        }
        
        return colDef;
    }
    
    /// Parse data type
    private DataType parseDataType() {
        string typeName;
        int size = 0;
        
        switch (currentToken.type) {
            case TokenType.INT:
            case TokenType.INTEGER:
            case TokenType.VARCHAR:
            case TokenType.CHAR:
            case TokenType.TEXT:
            case TokenType.BOOLEAN:
            case TokenType.DATE:
            case TokenType.TIMESTAMP:
            case TokenType.DECIMAL:
            case TokenType.FLOAT:
            case TokenType.DOUBLE:
                typeName = currentToken.value;
                advance();
                break;
            default:
                throw new ParseException(
                    format("Expected data type but got %s", currentToken.type)
                );
        }
        
        // Check for size specification (e.g., VARCHAR(255))
        if (check(TokenType.LPAREN)) {
            advance();
            Token sizeToken = expect(TokenType.NUMBER);
            size = sizeToken.value.to!int;
            expect(TokenType.RPAREN);
        }
        
        return new DataType(typeName, size);
    }
    
    /// Parse DROP statement
    private DropTableStatement parseDropStatement() {
        expect(TokenType.DROP);
        expect(TokenType.TABLE);
        
        return new DropTableStatement(parseIdentifier());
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
               check(TokenType.LESS_EQUAL) || check(TokenType.GREATER_EQUAL)) {
            string op = currentToken.value;
            advance();
            Expression right = parseAdditiveExpression();
            left = new BinaryExpression(left, op, right);
        }
        
        return left;
    }
    
    /// Parse additive expression (+ -)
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
    
    /// Parse multiplicative expression (* / %)
    private Expression parseMultiplicativeExpression() {
        Expression left = parseUnaryExpression();
        
        while (check(TokenType.STAR) || check(TokenType.SLASH) || check(TokenType.PERCENT)) {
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
                return new FunctionCallExpression(token.value, args);
            }
            
            // Check for table.column notation
            if (check(TokenType.DOT)) {
                advance();
                Token colToken = expect(TokenType.IDENTIFIER);
                return new ColumnExpression(colToken.value, token.value);
            }
            
            return new ColumnExpression(token.value);
        }
        
        // STAR for SELECT *
        if (check(TokenType.STAR)) {
            advance();
            return new ColumnExpression("*");
        }
        
        throw new ParseException(
            format("Unexpected token %s at line %d, column %d",
                currentToken.type, currentToken.line, currentToken.column)
        );
    }
    
    /// Parse an identifier
    private Identifier parseIdentifier() {
        Token token = expect(TokenType.IDENTIFIER);
        return new Identifier(token.value);
    }
    
    /// Parse multiple statements
    Statement[] parse() {
        Statement[] statements;
        
        while (!check(TokenType.EOF)) {
            statements ~= parseStatement();
            
            // Consume optional semicolon
            if (check(TokenType.SEMICOLON)) {
                advance();
            }
        }
        
        return statements;
    }
}
