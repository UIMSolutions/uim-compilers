/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.abap.ast;

import uim.compilers.abap;

mixin(ShowModule!());

@safe:

/// Base class for all AST nodes
abstract class ASTNode {
    abstract override string toString() const;
}

/// Represents an ABAP data type
class DataType : ASTNode {
    string typeName;
    int length;
    int decimals;
    
    this(string typeName, int length = 0, int decimals = 0) {
        this.typeName = typeName;
        this.length = length;
        this.decimals = decimals;
    }
    
    override string toString() const {
        string result = typeName;
        if (length > 0) {
            result ~= "(" ~ length.to!string;
            if (decimals > 0) {
                result ~= "," ~ decimals.to!string;
            }
            result ~= ")";
        }
        return result;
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
    string value;
    
    this(string value) {
        this.value = value;
    }
    
    override string toString() const {
        return value;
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

/// Field symbol expression
class FieldSymbolExpression : Expression {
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

/// Base class for ABAP statements
abstract class Statement : ASTNode {}

/// DATA declaration statement
class DataStatement : Statement {
    string varName;
    DataType dataType;
    Expression initialValue;
    
    this(string varName, DataType dataType = null, Expression initialValue = null) {
        this.varName = varName;
        this.dataType = dataType;
        this.initialValue = initialValue;
    }
    
    override string toString() const {
        string result = "DATA " ~ varName;
        if (dataType) {
            result ~= " TYPE " ~ dataType.toString();
        }
        if (initialValue) {
            result ~= " VALUE " ~ initialValue.toString();
        }
        result ~= ".";
        return result;
    }
}

/// WRITE statement
class WriteStatement : Statement {
    Expression expression;
    
    this(Expression expression) {
        this.expression = expression;
    }
    
    override string toString() const {
        return "WRITE " ~ expression.toString() ~ ".";
    }
}

/// MOVE statement
class MoveStatement : Statement {
    Expression source;
    Expression target;
    
    this(Expression source, Expression target) {
        this.source = source;
        this.target = target;
    }
    
    override string toString() const {
        return "MOVE " ~ source.toString() ~ " TO " ~ target.toString() ~ ".";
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
        string result = "IF " ~ condition.toString() ~ ".\n";
        foreach (stmt; thenStatements) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        if (elseStatements.length > 0) {
            result ~= "ELSE.\n";
            foreach (stmt; elseStatements) {
                result ~= "  " ~ stmt.toString() ~ "\n";
            }
        }
        result ~= "ENDIF.";
        return result;
    }
}

/// LOOP statement
class LoopStatement : Statement {
    Expression collection;
    Statement[] body;
    string loopVariable;
    
    this(Expression collection = null) {
        this.collection = collection;
    }
    
    override string toString() const {
        string result = "LOOP";
        if (collection) {
            result ~= " AT " ~ collection.toString();
        }
        result ~= ".\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "ENDLOOP.";
        return result;
    }
}

/// DO statement
class DoStatement : Statement {
    Expression times;
    Statement[] body;
    
    this(Expression times = null) {
        this.times = times;
    }
    
    override string toString() const {
        string result = "DO";
        if (times) {
            result ~= " " ~ times.toString() ~ " TIMES";
        }
        result ~= ".\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "ENDDO.";
        return result;
    }
}

/// WHILE statement
class WhileStatement : Statement {
    Expression condition;
    Statement[] body;
    
    this(Expression condition) {
        this.condition = condition;
    }
    
    override string toString() const {
        string result = "WHILE " ~ condition.toString() ~ ".\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "ENDWHILE.";
        return result;
    }
}

/// SELECT statement
class SelectStatement : Statement {
    string[] fields;
    string tableName;
    Expression whereClause;
    string intoVariable;
    Statement[] body;  // for SELECT...ENDSELECT
    
    this(string tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        string result = "SELECT ";
        if (fields.length > 0) {
            foreach (i, field; fields) {
                if (i > 0) result ~= " ";
                result ~= field;
            }
        } else {
            result ~= "*";
        }
        result ~= " FROM " ~ tableName;
        if (intoVariable) {
            result ~= " INTO " ~ intoVariable;
        }
        if (whereClause) {
            result ~= " WHERE " ~ whereClause.toString();
        }
        result ~= ".";
        if (body.length > 0) {
            result ~= "\n";
            foreach (stmt; body) {
                result ~= "  " ~ stmt.toString() ~ "\n";
            }
            result ~= "ENDSELECT.";
        }
        return result;
    }
}

/// PERFORM statement (subroutine call)
class PerformStatement : Statement {
    string subroutineName;
    Expression[] parameters;
    
    this(string subroutineName) {
        this.subroutineName = subroutineName;
    }
    
    override string toString() const {
        string result = "PERFORM " ~ subroutineName;
        if (parameters.length > 0) {
            result ~= " USING";
            foreach (param; parameters) {
                result ~= " " ~ param.toString();
            }
        }
        result ~= ".";
        return result;
    }
}

/// FORM statement (subroutine definition)
class FormStatement : Statement {
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        string result = "FORM " ~ name;
        if (parameters.length > 0) {
            result ~= " USING";
            foreach (param; parameters) {
                result ~= " " ~ param;
            }
        }
        result ~= ".\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "ENDFORM.";
        return result;
    }
}

/// CLASS definition statement
class ClassStatement : Statement {
    string name;
    bool isDefinition;  // true for DEFINITION, false for IMPLEMENTATION
    Statement[] publicMethods;
    Statement[] privateMethods;
    Statement[] body;
    
    this(string name, bool isDefinition = true) {
        this.name = name;
        this.isDefinition = isDefinition;
    }
    
    override string toString() const {
        string result = "CLASS " ~ name;
        if (isDefinition) {
            result ~= " DEFINITION.\n";
            if (publicMethods.length > 0) {
                result ~= "  PUBLIC SECTION.\n";
                foreach (method; publicMethods) {
                    result ~= "    " ~ method.toString() ~ "\n";
                }
            }
            if (privateMethods.length > 0) {
                result ~= "  PRIVATE SECTION.\n";
                foreach (method; privateMethods) {
                    result ~= "    " ~ method.toString() ~ "\n";
                }
            }
        } else {
            result ~= " IMPLEMENTATION.\n";
            foreach (stmt; body) {
                result ~= "  " ~ stmt.toString() ~ "\n";
            }
        }
        result ~= "ENDCLASS.";
        return result;
    }
}

/// METHOD definition
class MethodStatement : Statement {
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        string result = "METHOD " ~ name ~ ".";
        return result;
    }
}

/// REPORT statement
class ReportStatement : Statement {
    string name;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        return "REPORT " ~ name ~ ".";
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
