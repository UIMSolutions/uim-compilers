module uim.compilers.cobol.ast;

import uim.compilers.cobol;

mixin(ShowModule!());

@safe:

// Base AST Node
abstract class ASTNode {
    abstract override string toString() const;
}

// Program Node - Root of the AST
class ProgramNode : ASTNode {
    string programId;
    IdentificationDivision identification;
    EnvironmentDivision environment;
    DataDivision data;
    ProcedureDivision procedure;
    
    this(string programId) {
        this.programId = programId;
    }
    
    override string toString() const {
        string result = "Program: " ~ programId ~ "\n";
        if (identification !is null) result ~= identification.toString() ~ "\n";
        if (environment !is null) result ~= environment.toString() ~ "\n";
        if (data !is null) result ~= data.toString() ~ "\n";
        if (procedure !is null) result ~= procedure.toString() ~ "\n";
        return result;
    }
}

// Identification Division
class IdentificationDivision : ASTNode {
    string programId;
    
    this(string programId) {
        this.programId = programId;
    }
    
    override string toString() const {
        return "IDENTIFICATION DIVISION.\n  PROGRAM-ID. " ~ programId ~ ".";
    }
}

// Environment Division
class EnvironmentDivision : ASTNode {
    override string toString() const {
        return "ENVIRONMENT DIVISION.";
    }
}

// Data Division
class DataDivision : ASTNode {
    DataItem[] workingStorageItems;
    
    override string toString() const {
        string result = "DATA DIVISION.\n  WORKING-STORAGE SECTION.";
        foreach (item; workingStorageItems) {
            result ~= "\n    " ~ item.toString();
        }
        return result;
    }
}

// Data Item (Variable Declaration)
class DataItem : ASTNode {
    string levelNumber;
    string name;
    string picture;
    string value;
    
    this(string levelNumber, string name, string picture = "", string value = "") {
        this.levelNumber = levelNumber;
        this.name = name;
        this.picture = picture;
        this.value = value;
    }
    
    override string toString() const {
        string result = levelNumber ~ " " ~ name;
        if (picture.length > 0) result ~= " PIC " ~ picture;
        if (value.length > 0) result ~= " VALUE " ~ value;
        return result ~ ".";
    }
}

// Procedure Division
class ProcedureDivision : ASTNode {
    StatementNode[] statements;
    
    override string toString() const {
        string result = "PROCEDURE DIVISION.";
        foreach (stmt; statements) {
            result ~= "\n  " ~ stmt.toString();
        }
        return result;
    }
}

// Base Statement Node
abstract class StatementNode : ASTNode {
}

// Display Statement
class DisplayStatement : StatementNode {
    ExpressionNode expression;
    
    this(ExpressionNode expression) {
        this.expression = expression;
    }
    
    override string toString() const {
        return "DISPLAY " ~ expression.toString() ~ ".";
    }
}

// Accept Statement
class AcceptStatement : StatementNode {
    string variable;
    
    this(string variable) {
        this.variable = variable;
    }
    
    override string toString() const {
        return "ACCEPT " ~ variable ~ ".";
    }
}

// Move Statement
class MoveStatement : StatementNode {
    ExpressionNode source;
    string destination;
    
    this(ExpressionNode source, string destination) {
        this.source = source;
        this.destination = destination;
    }
    
    override string toString() const {
        return "MOVE " ~ source.toString() ~ " TO " ~ destination ~ ".";
    }
}

// Arithmetic Statement
class ArithmeticStatement : StatementNode {
    string operation; // ADD, SUBTRACT, MULTIPLY, DIVIDE
    ExpressionNode operand1;
    ExpressionNode operand2;
    string destination;
    
    this(string operation, ExpressionNode operand1, ExpressionNode operand2, string destination) {
        this.operation = operation;
        this.operand1 = operand1;
        this.operand2 = operand2;
        this.destination = destination;
    }
    
    override string toString() const {
        string result = operation ~ " " ~ operand1.toString();
        if (operation == "ADD" || operation == "SUBTRACT") {
            result ~= " TO " ~ operand2.toString();
        } else if (operation == "MULTIPLY") {
            result ~= " BY " ~ operand2.toString();
        } else if (operation == "DIVIDE") {
            result ~= " BY " ~ operand2.toString() ~ " GIVING " ~ destination;
            return result ~ ".";
        }
        if (destination.length > 0) {
            result ~= " GIVING " ~ destination;
        }
        return result ~ ".";
    }
}

// Compute Statement
class ComputeStatement : StatementNode {
    string variable;
    ExpressionNode expression;
    
    this(string variable, ExpressionNode expression) {
        this.variable = variable;
        this.expression = expression;
    }
    
    override string toString() const {
        return "COMPUTE " ~ variable ~ " = " ~ expression.toString() ~ ".";
    }
}

// If Statement
class IfStatement : StatementNode {
    ExpressionNode condition;
    StatementNode[] thenStatements;
    StatementNode[] elseStatements;
    
    this(ExpressionNode condition, StatementNode[] thenStatements, StatementNode[] elseStatements = []) {
        this.condition = condition;
        this.thenStatements = thenStatements;
        this.elseStatements = elseStatements;
    }
    
    override string toString() const {
        string result = "IF " ~ condition.toString() ~ " THEN\n";
        foreach (stmt; thenStatements) {
            result ~= "    " ~ stmt.toString() ~ "\n";
        }
        if (elseStatements.length > 0) {
            result ~= "  ELSE\n";
            foreach (stmt; elseStatements) {
                result ~= "    " ~ stmt.toString() ~ "\n";
            }
        }
        return result ~ "  END-IF.";
    }
}

// Perform Statement
class PerformStatement : StatementNode {
    StatementNode[] statements;
    ExpressionNode times; // Can be null for simple PERFORM
    ExpressionNode until; // Can be null
    
    this(StatementNode[] statements, ExpressionNode times = null, ExpressionNode until = null) {
        this.statements = statements;
        this.times = times;
        this.until = until;
    }
    
    override string toString() const {
        string result = "PERFORM";
        if (times !is null) {
            result ~= " " ~ times.toString() ~ " TIMES";
        }
        if (until !is null) {
            result ~= " UNTIL " ~ until.toString();
        }
        return result ~ ".";
    }
}

// Stop Statement
class StopStatement : StatementNode {
    override string toString() const {
        return "STOP RUN.";
    }
}

// GoBack Statement
class GoBackStatement : StatementNode {
    override string toString() const {
        return "GOBACK.";
    }
}

// Base Expression Node
abstract class ExpressionNode : ASTNode {
}

// Literal Expression
class LiteralExpression : ExpressionNode {
    string value;
    
    this(string value) {
        this.value = value;
    }
    
    override string toString() const {
        return value;
    }
}

// Variable Expression
class VariableExpression : ExpressionNode {
    string name;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        return name;
    }
}

// Binary Expression
class BinaryExpression : ExpressionNode {
    ExpressionNode left;
    string operator;
    ExpressionNode right;
    
    this(ExpressionNode left, string operator, ExpressionNode right) {
        this.left = left;
        this.operator = operator;
        this.right = right;
    }
    
    override string toString() const {
        return left.toString() ~ " " ~ operator ~ " " ~ right.toString();
    }
}

// Unary Expression
class UnaryExpression : ExpressionNode {
    string operator;
    ExpressionNode operand;
    
    this(string operator, ExpressionNode operand) {
        this.operator = operator;
        this.operand = operand;
    }
    
    override string toString() const {
        return operator ~ " " ~ operand.toString();
    }
}
