module uim.compilers.cobol.parser;

import uim.compilers.cobol;

mixin(ShowModule!());

@safe:

class Parser {
    private Token[] tokens;
    private size_t position;
    private Token currentToken;
    
    this(Token[] tokens) {
        this.tokens = tokens;
        this.position = 0;
        this.currentToken = tokens.length > 0 ? tokens[0] : Token(TokenType.EOF, "", 0, 0);
    }
    
    private void advance() {
        position++;
        if (position < tokens.length) {
            currentToken = tokens[position];
        } else {
            currentToken = Token(TokenType.EOF, "", 0, 0);
        }
    }
    
    private Token peek(size_t offset = 1) {
        size_t peekPos = position + offset;
        if (peekPos < tokens.length) {
            return tokens[peekPos];
        }
        return Token(TokenType.EOF, "", 0, 0);
    }
    
    private bool check(TokenType type) {
        return currentToken.type == type;
    }
    
    private bool match(TokenType[] types...) {
        foreach (type; types) {
            if (check(type)) {
                return true;
            }
        }
        return false;
    }
    
    private Token consume(TokenType type, string errorMessage) {
        if (check(type)) {
            Token token = currentToken;
            advance();
            return token;
        }
        throw new Exception(errorMessage ~ " at line " ~ currentToken.line.to!string);
    }
    
    private void skip(TokenType type) {
        if (check(type)) {
            advance();
        }
    }
    
    // Main parse method
    ProgramNode parse() {
        ProgramNode program = null;
        
        // Parse IDENTIFICATION DIVISION
        if (match(TokenType.IDENTIFICATION)) {
            IdentificationDivision idDiv = parseIdentificationDivision();
            if (program is null && idDiv !is null) {
                program = new ProgramNode(idDiv.programId);
                program.identification = idDiv;
            }
        }
        
        // Parse ENVIRONMENT DIVISION (optional)
        if (match(TokenType.ENVIRONMENT)) {
            if (program !is null) {
                program.environment = parseEnvironmentDivision();
            }
        }
        
        // Parse DATA DIVISION (optional)
        if (match(TokenType.DATA)) {
            if (program !is null) {
                program.data = parseDataDivision();
            }
        }
        
        // Parse PROCEDURE DIVISION
        if (match(TokenType.PROCEDURE)) {
            if (program !is null) {
                program.procedure = parseProcedureDivision();
            }
        }
        
        return program;
    }
    
    private IdentificationDivision parseIdentificationDivision() {
        consume(TokenType.IDENTIFICATION, "Expected IDENTIFICATION");
        consume(TokenType.DIVISION, "Expected DIVISION");
        consume(TokenType.DOT, "Expected '.'");
        
        consume(TokenType.PROGRAM_ID, "Expected PROGRAM-ID");
        consume(TokenType.DOT, "Expected '.'");
        
        Token programId = consume(TokenType.IDENTIFIER, "Expected program identifier");
        consume(TokenType.DOT, "Expected '.'");
        
        return new IdentificationDivision(programId.value);
    }
    
    private EnvironmentDivision parseEnvironmentDivision() {
        consume(TokenType.ENVIRONMENT, "Expected ENVIRONMENT");
        consume(TokenType.DIVISION, "Expected DIVISION");
        consume(TokenType.DOT, "Expected '.'");
        
        return new EnvironmentDivision();
    }
    
    private DataDivision parseDataDivision() {
        consume(TokenType.DATA, "Expected DATA");
        consume(TokenType.DIVISION, "Expected DIVISION");
        consume(TokenType.DOT, "Expected '.'");
        
        DataDivision dataDiv = new DataDivision();
        
        // Parse WORKING-STORAGE SECTION if present
        if (match(TokenType.WORKING_STORAGE)) {
            consume(TokenType.WORKING_STORAGE, "Expected WORKING-STORAGE");
            consume(TokenType.SECTION, "Expected SECTION");
            consume(TokenType.DOT, "Expected '.'");
            
            // Parse data items
            while (match(TokenType.LEVEL_NUMBER)) {
                dataDiv.workingStorageItems ~= parseDataItem();
            }
        }
        
        return dataDiv;
    }
    
    private DataItem parseDataItem() {
        Token levelNum = consume(TokenType.LEVEL_NUMBER, "Expected level number");
        Token name = consume(TokenType.IDENTIFIER, "Expected identifier");
        
        string picture = "";
        string value = "";
        
        // Parse PIC clause if present
        if (match(TokenType.PICTURE)) {
            advance();
            Token picValue = currentToken;
            picture = picValue.value;
            advance();
        }
        
        // Parse VALUE clause if present
        if (match(TokenType.VALUE)) {
            advance();
            Token valToken = currentToken;
            value = valToken.value;
            advance();
        }
        
        consume(TokenType.DOT, "Expected '.'");
        
        return new DataItem(levelNum.value, name.value, picture, value);
    }
    
    private ProcedureDivision parseProcedureDivision() {
        consume(TokenType.PROCEDURE, "Expected PROCEDURE");
        consume(TokenType.DIVISION, "Expected DIVISION");
        consume(TokenType.DOT, "Expected '.'");
        
        ProcedureDivision procDiv = new ProcedureDivision();
        
        // Parse statements until EOF
        while (!check(TokenType.EOF)) {
            StatementNode stmt = parseStatement();
            if (stmt !is null) {
                procDiv.statements ~= stmt;
            }
        }
        
        return procDiv;
    }
    
    private StatementNode parseStatement() {
        if (match(TokenType.DISPLAY)) {
            return parseDisplayStatement();
        } else if (match(TokenType.ACCEPT)) {
            return parseAcceptStatement();
        } else if (match(TokenType.MOVE)) {
            return parseMoveStatement();
        } else if (match(TokenType.ADD)) {
            return parseAddStatement();
        } else if (match(TokenType.SUBTRACT)) {
            return parseSubtractStatement();
        } else if (match(TokenType.MULTIPLY)) {
            return parseMultiplyStatement();
        } else if (match(TokenType.DIVIDE)) {
            return parseDivideStatement();
        } else if (match(TokenType.COMPUTE)) {
            return parseComputeStatement();
        } else if (match(TokenType.IF)) {
            return parseIfStatement();
        } else if (match(TokenType.PERFORM)) {
            return parsePerformStatement();
        } else if (match(TokenType.STOP)) {
            return parseStopStatement();
        } else if (match(TokenType.GOBACK)) {
            return parseGoBackStatement();
        }
        
        // Skip unknown tokens
        advance();
        return null;
    }
    
    private DisplayStatement parseDisplayStatement() {
        consume(TokenType.DISPLAY, "Expected DISPLAY");
        ExpressionNode expr = parseExpression();
        consume(TokenType.DOT, "Expected '.'");
        return new DisplayStatement(expr);
    }
    
    private AcceptStatement parseAcceptStatement() {
        consume(TokenType.ACCEPT, "Expected ACCEPT");
        Token variable = consume(TokenType.IDENTIFIER, "Expected identifier");
        consume(TokenType.DOT, "Expected '.'");
        return new AcceptStatement(variable.value);
    }
    
    private MoveStatement parseMoveStatement() {
        consume(TokenType.MOVE, "Expected MOVE");
        ExpressionNode source = parseExpression();
        consume(TokenType.TO, "Expected TO");
        Token dest = consume(TokenType.IDENTIFIER, "Expected identifier");
        consume(TokenType.DOT, "Expected '.'");
        return new MoveStatement(source, dest.value);
    }
    
    private ArithmeticStatement parseAddStatement() {
        consume(TokenType.ADD, "Expected ADD");
        ExpressionNode operand1 = parseExpression();
        consume(TokenType.TO, "Expected TO");
        ExpressionNode operand2 = parseExpression();
        
        string destination = "";
        if (match(TokenType.GIVING)) {
            advance();
            Token dest = consume(TokenType.IDENTIFIER, "Expected identifier");
            destination = dest.value;
        }
        
        consume(TokenType.DOT, "Expected '.'");
        return new ArithmeticStatement("ADD", operand1, operand2, destination);
    }
    
    private ArithmeticStatement parseSubtractStatement() {
        consume(TokenType.SUBTRACT, "Expected SUBTRACT");
        ExpressionNode operand1 = parseExpression();
        consume(TokenType.TO, "Expected TO");
        ExpressionNode operand2 = parseExpression();
        
        string destination = "";
        if (match(TokenType.GIVING)) {
            advance();
            Token dest = consume(TokenType.IDENTIFIER, "Expected identifier");
            destination = dest.value;
        }
        
        consume(TokenType.DOT, "Expected '.'");
        return new ArithmeticStatement("SUBTRACT", operand1, operand2, destination);
    }
    
    private ArithmeticStatement parseMultiplyStatement() {
        consume(TokenType.MULTIPLY, "Expected MULTIPLY");
        ExpressionNode operand1 = parseExpression();
        consume(TokenType.BY, "Expected BY");
        ExpressionNode operand2 = parseExpression();
        
        string destination = "";
        if (match(TokenType.GIVING)) {
            advance();
            Token dest = consume(TokenType.IDENTIFIER, "Expected identifier");
            destination = dest.value;
        }
        
        consume(TokenType.DOT, "Expected '.'");
        return new ArithmeticStatement("MULTIPLY", operand1, operand2, destination);
    }
    
    private ArithmeticStatement parseDivideStatement() {
        consume(TokenType.DIVIDE, "Expected DIVIDE");
        ExpressionNode operand1 = parseExpression();
        consume(TokenType.BY, "Expected BY");
        ExpressionNode operand2 = parseExpression();
        consume(TokenType.GIVING, "Expected GIVING");
        Token dest = consume(TokenType.IDENTIFIER, "Expected identifier");
        consume(TokenType.DOT, "Expected '.'");
        return new ArithmeticStatement("DIVIDE", operand1, operand2, dest.value);
    }
    
    private ComputeStatement parseComputeStatement() {
        consume(TokenType.COMPUTE, "Expected COMPUTE");
        Token variable = consume(TokenType.IDENTIFIER, "Expected identifier");
        consume(TokenType.EQUAL, "Expected '='");
        ExpressionNode expr = parseExpression();
        consume(TokenType.DOT, "Expected '.'");
        return new ComputeStatement(variable.value, expr);
    }
    
    private IfStatement parseIfStatement() {
        consume(TokenType.IF, "Expected IF");
        ExpressionNode condition = parseExpression();
        
        skip(TokenType.THEN); // THEN is optional
        
        StatementNode[] thenStatements;
        while (!match(TokenType.ELSE, TokenType.END_IF, TokenType.EOF)) {
            StatementNode stmt = parseStatement();
            if (stmt !is null) {
                thenStatements ~= stmt;
            }
        }
        
        StatementNode[] elseStatements;
        if (match(TokenType.ELSE)) {
            advance();
            while (!match(TokenType.END_IF, TokenType.EOF)) {
                StatementNode stmt = parseStatement();
                if (stmt !is null) {
                    elseStatements ~= stmt;
                }
            }
        }
        
        if (match(TokenType.END_IF)) {
            consume(TokenType.END_IF, "Expected END-IF");
            consume(TokenType.DOT, "Expected '.'");
        }
        
        return new IfStatement(condition, thenStatements, elseStatements);
    }
    
    private PerformStatement parsePerformStatement() {
        consume(TokenType.PERFORM, "Expected PERFORM");
        
        ExpressionNode times = null;
        ExpressionNode until = null;
        
        // Check for TIMES
        if (match(TokenType.NUMBER)) {
            times = parseExpression();
            if (match(TokenType.TIMES)) {
                advance();
            }
        }
        
        // Check for UNTIL
        if (match(TokenType.UNTIL)) {
            advance();
            until = parseExpression();
        }
        
        consume(TokenType.DOT, "Expected '.'");
        return new PerformStatement([], times, until);
    }
    
    private StopStatement parseStopStatement() {
        consume(TokenType.STOP, "Expected STOP");
        consume(TokenType.RUN, "Expected RUN");
        consume(TokenType.DOT, "Expected '.'");
        return new StopStatement();
    }
    
    private GoBackStatement parseGoBackStatement() {
        consume(TokenType.GOBACK, "Expected GOBACK");
        consume(TokenType.DOT, "Expected '.'");
        return new GoBackStatement();
    }
    
    private ExpressionNode parseExpression() {
        return parseOrExpression();
    }
    
    private ExpressionNode parseOrExpression() {
        ExpressionNode left = parseAndExpression();
        
        while (match(TokenType.OR)) {
            Token op = currentToken;
            advance();
            ExpressionNode right = parseAndExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    private ExpressionNode parseAndExpression() {
        ExpressionNode left = parseComparisonExpression();
        
        while (match(TokenType.AND)) {
            Token op = currentToken;
            advance();
            ExpressionNode right = parseComparisonExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    private ExpressionNode parseComparisonExpression() {
        ExpressionNode left = parseArithmeticExpression();
        
        while (match(TokenType.EQUAL, TokenType.NOT_EQUAL, TokenType.GREATER, 
                     TokenType.LESS, TokenType.GREATER_EQUAL, TokenType.LESS_EQUAL)) {
            Token op = currentToken;
            advance();
            ExpressionNode right = parseArithmeticExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    private ExpressionNode parseArithmeticExpression() {
        ExpressionNode left = parseTermExpression();
        
        while (match(TokenType.PLUS, TokenType.MINUS)) {
            Token op = currentToken;
            advance();
            ExpressionNode right = parseTermExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    private ExpressionNode parseTermExpression() {
        ExpressionNode left = parseUnaryExpression();
        
        while (match(TokenType.MULTIPLY_OP, TokenType.DIVIDE_OP)) {
            Token op = currentToken;
            advance();
            ExpressionNode right = parseUnaryExpression();
            left = new BinaryExpression(left, op.value, right);
        }
        
        return left;
    }
    
    private ExpressionNode parseUnaryExpression() {
        if (match(TokenType.NOT, TokenType.MINUS)) {
            Token op = currentToken;
            advance();
            ExpressionNode operand = parseUnaryExpression();
            return new UnaryExpression(op.value, operand);
        }
        
        return parsePrimaryExpression();
    }
    
    private ExpressionNode parsePrimaryExpression() {
        if (match(TokenType.NUMBER)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression(token.value);
        }
        
        if (match(TokenType.STRING_LITERAL)) {
            Token token = currentToken;
            advance();
            return new LiteralExpression("\"" ~ token.value ~ "\"");
        }
        
        if (match(TokenType.IDENTIFIER)) {
            Token token = currentToken;
            advance();
            return new VariableExpression(token.value);
        }
        
        if (match(TokenType.LPAREN)) {
            advance();
            ExpressionNode expr = parseExpression();
            consume(TokenType.RPAREN, "Expected ')'");
            return expr;
        }
        
        throw new Exception("Unexpected token: " ~ currentToken.value ~ 
                          " at line " ~ currentToken.line.to!string);
    }
}
