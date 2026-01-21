/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.vba.ast;

import std.conv : to;
import std.variant;

/// Base class for all AST nodes
abstract class ASTNode {
    abstract override string toString() const;
}

/// VBA value type (for runtime values)
alias VBAValue = Variant;

/// Represents a VBA data type
class DataType : ASTNode {
    string typeName;
    
    this(string typeName) {
        this.typeName = typeName;
    }
    
    override string toString() const {
        return typeName;
    }
}

/// Represents an identifier
class Identifier : ASTNode {
    string name;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        return name;
    }
}

/// Base class for expressions
abstract class Expression : ASTNode {}

/// Literal value expression
class LiteralExpression : Expression {
    VBAValue value;
    string stringValue;
    
    this(VBAValue value, string stringValue) {
        this.value = value;
        this.stringValue = stringValue;
    }
    
    override string toString() const {
        return stringValue;
    }
}

/// Variable reference expression
class VariableExpression : Expression {
    string name;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        return name;
    }
}

/// Binary operation expression
class BinaryExpression : Expression {
    Expression left;
    string operator;
    Expression right;
    
    this(Expression left, string operator, Expression right) {
        this.left = left;
        this.operator = operator;
        this.right = right;
    }
    
    override string toString() const {
        return "(" ~ left.toString() ~ " " ~ operator ~ " " ~ right.toString() ~ ")";
    }
}

/// Unary operation expression
class UnaryExpression : Expression {
    string operator;
    Expression operand;
    
    this(string operator, Expression operand) {
        this.operator = operator;
        this.operand = operand;
    }
    
    override string toString() const {
        return operator ~ " " ~ operand.toString();
    }
}

/// Function/procedure call expression
class CallExpression : Expression {
    string functionName;
    Expression[] arguments;
    
    this(string functionName, Expression[] arguments = []) {
        this.functionName = functionName;
        this.arguments = arguments;
    }
    
    override string toString() const {
        string args = "";
        foreach (i, arg; arguments) {
            if (i > 0) args ~= ", ";
            args ~= arg.toString();
        }
        return functionName ~ "(" ~ args ~ ")";
    }
}

/// Member access expression (object.property)
class MemberAccessExpression : Expression {
    Expression object;
    string memberName;
    
    this(Expression object, string memberName) {
        this.object = object;
        this.memberName = memberName;
    }
    
    override string toString() const {
        return object.toString() ~ "." ~ memberName;
    }
}

/// Base class for VBA statements
abstract class Statement : ASTNode {}

/// Variable declaration statement
class DimStatement : Statement {
    string varName;
    DataType dataType;
    Expression initialValue;
    
    this(string varName, DataType dataType = null, Expression initialValue = null) {
        this.varName = varName;
        this.dataType = dataType;
        this.initialValue = initialValue;
    }
    
    override string toString() const {
        string result = "Dim " ~ varName;
        if (dataType) {
            result ~= " As " ~ dataType.toString();
        }
        if (initialValue) {
            result ~= " = " ~ initialValue.toString();
        }
        return result;
    }
}

/// Assignment statement
class AssignmentStatement : Statement {
    string varName;
    Expression value;
    
    this(string varName, Expression value) {
        this.varName = varName;
        this.value = value;
    }
    
    override string toString() const {
        return varName ~ " = " ~ value.toString();
    }
}

/// IF statement
class IfStatement : Statement {
    Expression condition;
    Statement[] thenStatements;
    Statement[] elseStatements;
    
    this(Expression condition) {
        this.condition = condition;
    }
    
    override string toString() const {
        string result = "If " ~ condition.toString() ~ " Then\n";
        foreach (stmt; thenStatements) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        if (elseStatements.length > 0) {
            result ~= "Else\n";
            foreach (stmt; elseStatements) {
                result ~= "  " ~ stmt.toString() ~ "\n";
            }
        }
        result ~= "End If";
        return result;
    }
}

/// FOR loop statement
class ForStatement : Statement {
    string loopVar;
    Expression startValue;
    Expression endValue;
    Expression stepValue;
    Statement[] body;
    
    this(string loopVar, Expression startValue, Expression endValue, Expression stepValue = null) {
        this.loopVar = loopVar;
        this.startValue = startValue;
        this.endValue = endValue;
        this.stepValue = stepValue;
    }
    
    override string toString() const {
        string result = "For " ~ loopVar ~ " = " ~ startValue.toString() ~ " To " ~ endValue.toString();
        if (stepValue) {
            result ~= " Step " ~ stepValue.toString();
        }
        result ~= "\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "Next " ~ loopVar;
        return result;
    }
}

/// DO...LOOP statement
class DoLoopStatement : Statement {
    Expression condition;
    Statement[] body;
    bool isWhile;  // true for WHILE, false for UNTIL
    bool checkAtStart;  // true if condition at start, false if at end
    
    this(Expression condition = null, bool isWhile = true, bool checkAtStart = true) {
        this.condition = condition;
        this.isWhile = isWhile;
        this.checkAtStart = checkAtStart;
    }
    
    override string toString() const {
        string result = "Do";
        if (condition && checkAtStart) {
            result ~= " " ~ (isWhile ? "While " : "Until ") ~ condition.toString();
        }
        result ~= "\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "Loop";
        if (condition && !checkAtStart) {
            result ~= " " ~ (isWhile ? "While " : "Until ") ~ condition.toString();
        }
        return result;
    }
}

/// SUB procedure definition
class SubStatement : Statement {
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        string result = "Sub " ~ name ~ "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ")\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "End Sub";
        return result;
    }
}

/// FUNCTION definition
class FunctionStatement : Statement {
    string name;
    string[] parameters;
    DataType returnType;
    Statement[] body;
    
    this(string name, DataType returnType = null) {
        this.name = name;
        this.returnType = returnType;
    }
    
    override string toString() const {
        string result = "Function " ~ name ~ "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ")";
        if (returnType) {
            result ~= " As " ~ returnType.toString();
        }
        result ~= "\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "End Function";
        return result;
    }
}

/// CALL statement
class CallStatement : Statement {
    CallExpression callExpr;
    
    this(CallExpression callExpr) {
        this.callExpr = callExpr;
    }
    
    override string toString() const {
        return "Call " ~ callExpr.toString();
    }
}

/// Expression statement (for procedures called without Call)
class ExpressionStatement : Statement {
    Expression expression;
    
    this(Expression expression) {
        this.expression = expression;
    }
    
    override string toString() const {
        return expression.toString();
    }
}

/// EXIT statement
class ExitStatement : Statement {
    string exitType;  // "Sub", "Function", "For", "Do"
    
    this(string exitType = "") {
        this.exitType = exitType;
    }
    
    override string toString() const {
        if (exitType.length > 0) {
            return "Exit " ~ exitType;
        }
        return "Exit";
    }
}

/// Program - collection of statements
class Program : ASTNode {
    Statement[] statements;
    
    override string toString() const {
        string result = "";
        foreach (i, stmt; statements) {
            if (i > 0) result ~= "\n";
            result ~= stmt.toString();
        }
        return result;
    }
}
