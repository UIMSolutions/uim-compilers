module uim.compilers.fortran.ast;

import uim.compilers.fortran;

mixin(ShowModule!());

@safe:

/// Base class for all AST nodes
abstract class ASTNode {
    abstract override string toString() const;
}

/// Fortran value type (for runtime values)
alias FortranValue = Variant;

/// Base class for expressions
abstract class Expression : ASTNode {}

/// Base class for statements
abstract class Statement : ASTNode {}

/// Program (root node)
class Program : ASTNode {
    string name;
    Statement[] statements;
    
    this(string name, Statement[] statements = []) {
        this.name = name;
        this.statements = statements;
    }
    
    override string toString() const {
        string result = "PROGRAM " ~ name ~ "\n";
        foreach (stmt; statements) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "END PROGRAM";
        return result;
    }
}

// ===== Expressions =====

/// Literal value expression
class LiteralExpression : Expression {
    FortranValue value;
    string stringValue;
    
    this(FortranValue value, string stringValue) {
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
        return operator ~ operand.toString();
    }
}

/// Function/subroutine call expression
class CallExpression : Expression {
    string name;
    Expression[] arguments;
    
    this(string name, Expression[] arguments = []) {
        this.name = name;
        this.arguments = arguments;
    }
    
    override string toString() const {
        string result = name ~ "(";
        foreach (i, arg; arguments) {
            if (i > 0) result ~= ", ";
            result ~= arg.toString();
        }
        result ~= ")";
        return result;
    }
}

/// Array subscript expression
class ArrayExpression : Expression {
    string name;
    Expression[] indices;
    
    this(string name, Expression[] indices) {
        this.name = name;
        this.indices = indices;
    }
    
    override string toString() const {
        string result = name ~ "(";
        foreach (i, idx; indices) {
            if (i > 0) result ~= ", ";
            result ~= idx.toString();
        }
        result ~= ")";
        return result;
    }
}

// ===== Statements =====

/// Variable declaration statement
class DeclarationStatement : Statement {
    string typeName;
    string[] variables;
    Expression[] initializers;
    int[] dimensions; // For arrays
    
    this(string typeName, string[] variables, Expression[] initializers = []) {
        this.typeName = typeName;
        this.variables = variables;
        this.initializers = initializers;
    }
    
    override string toString() const {
        string result = typeName ~ " :: ";
        foreach (i, var; variables) {
            if (i > 0) result ~= ", ";
            result ~= var;
            if (i < initializers.length && initializers[i] !is null) {
                result ~= " = " ~ initializers[i].toString();
            }
        }
        return result;
    }
}

/// Assignment statement
class AssignmentStatement : Statement {
    Expression target;
    Expression value;
    
    this(Expression target, Expression value) {
        this.target = target;
        this.value = value;
    }
    
    override string toString() const {
        return target.toString() ~ " = " ~ value.toString();
    }
}

/// IF statement
class IfStatement : Statement {
    Expression condition;
    Statement[] thenBlock;
    Statement[] elseBlock;
    
    this(Expression condition, Statement[] thenBlock, Statement[] elseBlock = []) {
        this.condition = condition;
        this.thenBlock = thenBlock;
        this.elseBlock = elseBlock;
    }
    
    override string toString() const {
        string result = "IF (" ~ condition.toString() ~ ") THEN\n";
        foreach (stmt; thenBlock) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        if (elseBlock.length > 0) {
            result ~= "ELSE\n";
            foreach (stmt; elseBlock) {
                result ~= "  " ~ stmt.toString() ~ "\n";
            }
        }
        result ~= "END IF";
        return result;
    }
}

/// DO loop statement
class DoStatement : Statement {
    string loopVar;
    Expression start;
    Expression end;
    Expression step;
    Statement[] body;
    
    this(string loopVar, Expression start, Expression end, Expression step, Statement[] body) {
        this.loopVar = loopVar;
        this.start = start;
        this.end = end;
        this.step = step;
        this.body = body;
    }
    
    override string toString() const {
        string result = "DO " ~ loopVar ~ " = " ~ start.toString() ~ ", " ~ end.toString();
        if (step !is null) {
            result ~= ", " ~ step.toString();
        }
        result ~= "\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "END DO";
        return result;
    }
}

/// PRINT statement
class PrintStatement : Statement {
    string format;
    Expression[] expressions;
    
    this(string format, Expression[] expressions) {
        this.format = format;
        this.expressions = expressions;
    }
    
    override string toString() const {
        string result = "PRINT " ~ format;
        foreach (expr; expressions) {
            result ~= ", " ~ expr.toString();
        }
        return result;
    }
}

/// CALL statement
class CallStatement : Statement {
    string name;
    Expression[] arguments;
    
    this(string name, Expression[] arguments = []) {
        this.name = name;
        this.arguments = arguments;
    }
    
    override string toString() const {
        string result = "CALL " ~ name ~ "(";
        foreach (i, arg; arguments) {
            if (i > 0) result ~= ", ";
            result ~= arg.toString();
        }
        result ~= ")";
        return result;
    }
}

/// STOP statement
class StopStatement : Statement {
    override string toString() const {
        return "STOP";
    }
}

/// EXIT statement (exit loop)
class ExitStatement : Statement {
    override string toString() const {
        return "EXIT";
    }
}

/// CYCLE statement (continue loop)
class CycleStatement : Statement {
    override string toString() const {
        return "CYCLE";
    }
}

/// Subroutine definition
class SubroutineStatement : Statement {
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string name, string[] parameters, Statement[] body) {
        this.name = name;
        this.parameters = parameters;
        this.body = body;
    }
    
    override string toString() const {
        string result = "SUBROUTINE " ~ name ~ "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ")\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "END SUBROUTINE";
        return result;
    }
}

/// Function definition
class FunctionStatement : Statement {
    string returnType;
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string returnType, string name, string[] parameters, Statement[] body) {
        this.returnType = returnType;
        this.name = name;
        this.parameters = parameters;
        this.body = body;
    }
    
    override string toString() const {
        string result = returnType ~ " FUNCTION " ~ name ~ "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ")\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "END FUNCTION";
        return result;
    }
}

/// RETURN statement
class ReturnStatement : Statement {
    override string toString() const {
        return "RETURN";
    }
}
