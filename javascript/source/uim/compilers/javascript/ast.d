/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.javascript.ast;

import uim.compilers.javascript;

mixin(ShowModule!());

@safe:
/// Base class for all AST nodes
abstract class ASTNode {
    abstract override string toString() const;
}

/// JavaScript value type (for runtime values)
alias JSValue = Variant;

/// Base class for expressions
abstract class Expression : ASTNode {}

/// Base class for statements
abstract class Statement : ASTNode {}

/// Program (root node)
class Program : ASTNode {
    Statement[] statements;
    
    this(Statement[] statements = []) {
        this.statements = statements;
    }
    
    override string toString() const {
        string result = "Program:\n";
        foreach (stmt; statements) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        return result;
    }
}

// ===== Expressions =====

/// Literal value expression
class LiteralExpression : Expression {
    JSValue value;
    string stringValue;
    
    this(JSValue value, string stringValue) {
        this.value = value;
        this.stringValue = stringValue;
    }
    
    override string toString() const {
        return stringValue;
    }
}

/// Identifier expression
class IdentifierExpression : Expression {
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
    bool isPrefix; // true for ++x, false for x++
    
    this(string operator, Expression operand, bool isPrefix = true) {
        this.operator = operator;
        this.operand = operand;
        this.isPrefix = isPrefix;
    }
    
    override string toString() const {
        if (isPrefix) {
            return operator ~ operand.toString();
        } else {
            return operand.toString() ~ operator;
        }
    }
}

/// Assignment expression
class AssignmentExpression : Expression {
    Expression left;
    string operator; // =, +=, -=, etc.
    Expression right;
    
    this(Expression left, string operator, Expression right) {
        this.left = left;
        this.operator = operator;
        this.right = right;
    }
    
    override string toString() const {
        return left.toString() ~ " " ~ operator ~ " " ~ right.toString();
    }
}

/// Function call expression
class CallExpression : Expression {
    Expression callee;
    Expression[] arguments;
    
    this(Expression callee, Expression[] arguments = []) {
        this.callee = callee;
        this.arguments = arguments;
    }
    
    override string toString() const {
        string result = callee.toString() ~ "(";
        foreach (i, arg; arguments) {
            if (i > 0) result ~= ", ";
            result ~= arg.toString();
        }
        result ~= ")";
        return result;
    }
}

/// Member access expression (e.g., obj.property)
class MemberExpression : Expression {
    Expression object;
    Expression property;
    bool computed; // true for obj[prop], false for obj.prop
    
    this(Expression object, Expression property, bool computed = false) {
        this.object = object;
        this.property = property;
        this.computed = computed;
    }
    
    override string toString() const {
        if (computed) {
            return object.toString() ~ "[" ~ property.toString() ~ "]";
        } else {
            return object.toString() ~ "." ~ property.toString();
        }
    }
}

/// Array expression [1, 2, 3]
class ArrayExpression : Expression {
    Expression[] elements;
    
    this(Expression[] elements = []) {
        this.elements = elements;
    }
    
    override string toString() const {
        string result = "[";
        foreach (i, elem; elements) {
            if (i > 0) result ~= ", ";
            result ~= elem.toString();
        }
        result ~= "]";
        return result;
    }
}

/// Object expression {key: value}
class ObjectExpression : Expression {
    string[] keys;
    Expression[] values;
    
    this(string[] keys = [], Expression[] values = []) {
        this.keys = keys;
        this.values = values;
    }
    
    override string toString() const {
        string result = "{";
        foreach (i, key; keys) {
            if (i > 0) result ~= ", ";
            result ~= key ~ ": " ~ values[i].toString();
        }
        result ~= "}";
        return result;
    }
}

/// Function expression (anonymous function)
class FunctionExpression : Expression {
    string name; // optional
    string[] parameters;
    Statement[] body;
    
    this(string[] parameters = [], Statement[] body = [], string name = "") {
        this.name = name;
        this.parameters = parameters;
        this.body = body;
    }
    
    override string toString() const {
        string result = "function";
        if (name.length > 0) result ~= " " ~ name;
        result ~= "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ") { ... }";
        return result;
    }
}

/// Arrow function expression (x) => expr
class ArrowFunctionExpression : Expression {
    string[] parameters;
    ASTNode body; // Either Expression or BlockStatement
    
    this(string[] parameters, ASTNode body) {
        this.parameters = parameters;
        this.body = body;
    }
    
    override string toString() const {
        string result = "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ") => ";
        result ~= body.toString();
        return result;
    }
}

/// Ternary conditional expression (cond ? true : false)
class ConditionalExpression : Expression {
    Expression test;
    Expression consequent;
    Expression alternate;
    
    this(Expression test, Expression consequent, Expression alternate) {
        this.test = test;
        this.consequent = consequent;
        this.alternate = alternate;
    }
    
    override string toString() const {
        return test.toString() ~ " ? " ~ consequent.toString() ~ " : " ~ alternate.toString();
    }
}

// ===== Statements =====

/// Expression statement
class ExpressionStatement : Statement {
    Expression expression;
    
    this(Expression expression) {
        this.expression = expression;
    }
    
    override string toString() const {
        return expression.toString() ~ ";";
    }
}

/// Variable declaration statement
class VariableDeclaration : Statement {
    string kind; // "var", "let", or "const"
    string[] identifiers;
    Expression[] initializers;
    
    this(string kind, string[] identifiers, Expression[] initializers = []) {
        this.kind = kind;
        this.identifiers = identifiers;
        this.initializers = initializers;
    }
    
    override string toString() const {
        string result = kind ~ " ";
        foreach (i, id; identifiers) {
            if (i > 0) result ~= ", ";
            result ~= id;
            if (i < initializers.length && initializers[i] !is null) {
                result ~= " = " ~ initializers[i].toString();
            }
        }
        return result ~ ";";
    }
}

/// Block statement { ... }
class BlockStatement : Statement {
    Statement[] statements;
    
    this(Statement[] statements = []) {
        this.statements = statements;
    }
    
    override string toString() const {
        string result = "{\n";
        foreach (stmt; statements) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "}";
        return result;
    }
}

/// If statement
class IfStatement : Statement {
    Expression test;
    Statement consequent;
    Statement alternate; // can be null
    
    this(Expression test, Statement consequent, Statement alternate = null) {
        this.test = test;
        this.consequent = consequent;
        this.alternate = alternate;
    }
    
    override string toString() const {
        string result = "if (" ~ test.toString() ~ ") " ~ consequent.toString();
        if (alternate !is null) {
            result ~= " else " ~ alternate.toString();
        }
        return result;
    }
}

/// While statement
class WhileStatement : Statement {
    Expression test;
    Statement body;
    
    this(Expression test, Statement body) {
        this.test = test;
        this.body = body;
    }
    
    override string toString() const {
        return "while (" ~ test.toString() ~ ") " ~ body.toString();
    }
}

/// Do-while statement
class DoWhileStatement : Statement {
    Statement body;
    Expression test;
    
    this(Statement body, Expression test) {
        this.body = body;
        this.test = test;
    }
    
    override string toString() const {
        return "do " ~ body.toString() ~ " while (" ~ test.toString() ~ ");";
    }
}

/// For statement
class ForStatement : Statement {
    Statement init; // can be VariableDeclaration or ExpressionStatement
    Expression test;
    Expression update;
    Statement body;
    
    this(Statement init, Expression test, Expression update, Statement body) {
        this.init = init;
        this.test = test;
        this.update = update;
        this.body = body;
    }
    
    override string toString() const {
        string initStr = init ? init.toString() : ";";
        string testStr = test ? test.toString() : "";
        string updateStr = update ? update.toString() : "";
        return "for (" ~ initStr ~ " " ~ testStr ~ "; " ~ updateStr ~ ") " ~ body.toString();
    }
}

/// Return statement
class ReturnStatement : Statement {
    Expression argument; // can be null
    
    this(Expression argument = null) {
        this.argument = argument;
    }
    
    override string toString() const {
        if (argument is null) {
            return "return;";
        }
        return "return " ~ argument.toString() ~ ";";
    }
}

/// Break statement
class BreakStatement : Statement {
    override string toString() const {
        return "break;";
    }
}

/// Continue statement
class ContinueStatement : Statement {
    override string toString() const {
        return "continue;";
    }
}

/// Function declaration statement
class FunctionDeclaration : Statement {
    string name;
    string[] parameters;
    Statement[] body;
    
    this(string name, string[] parameters = [], Statement[] body = []) {
        this.name = name;
        this.parameters = parameters;
        this.body = body;
    }
    
    override string toString() const {
        string result = "function " ~ name ~ "(";
        foreach (i, param; parameters) {
            if (i > 0) result ~= ", ";
            result ~= param;
        }
        result ~= ") {\n";
        foreach (stmt; body) {
            result ~= "  " ~ stmt.toString() ~ "\n";
        }
        result ~= "}";
        return result;
    }
}

/// Empty statement (just a semicolon)
class EmptyStatement : Statement {
    override string toString() const {
        return ";";
    }
}
