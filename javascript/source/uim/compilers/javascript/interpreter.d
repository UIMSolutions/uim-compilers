/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.javascript.interpreter;

import uim.compilers.javascript;

mixin(ShowModule!());

@safe:

/// Runtime exception
class RuntimeException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// Return value exception
class ReturnValue : Exception {
    JSValue value;
    this(JSValue value) {
        super("");
        this.value = value;
    }
}

/// Break exception
class BreakException : Exception {
    this() { super(""); }
}

/// Continue exception
class ContinueException : Exception {
    this() { super(""); }
}

/// JavaScript Interpreter
class Interpreter {
    private JSValue[string][] scopes; // Stack of scopes
    private FunctionDeclaration[string] functions;
    private JSValue consoleOutput;
    
    this() {
        // Initialize with global scope
        JSValue[string] globalScope;
        scopes ~= globalScope;
        
        // Add built-in functions
        setVariable("console", JSValue(null)); // Placeholder for console object
    }
    
    /// Execute a program
    JSValue execute(Program program) {
        JSValue lastValue = JSValue(null);
        
        // First pass: collect function declarations
        foreach (stmt; program.statements) {
            if (auto funcDecl = cast(FunctionDeclaration)stmt) {
                functions[funcDecl.name] = funcDecl;
            }
        }
        
        // Second pass: execute statements
        foreach (stmt; program.statements) {
            try {
                lastValue = executeStatement(stmt);
            } catch (ReturnValue rv) {
                return rv.value;
            }
        }
        
        return lastValue;
    }
    
    /// Execute a single statement
    private JSValue executeStatement(Statement stmt) {
        if (auto varDecl = cast(VariableDeclaration)stmt) {
            return executeVariableDeclaration(varDecl);
        } else if (auto funcDecl = cast(FunctionDeclaration)stmt) {
            // Already handled in first pass
            return JSValue(null);
        } else if (auto exprStmt = cast(ExpressionStatement)stmt) {
            return evaluateExpression(exprStmt.expression);
        } else if (auto blockStmt = cast(BlockStatement)stmt) {
            return executeBlock(blockStmt);
        } else if (auto ifStmt = cast(IfStatement)stmt) {
            return executeIf(ifStmt);
        } else if (auto whileStmt = cast(WhileStatement)stmt) {
            return executeWhile(whileStmt);
        } else if (auto doWhileStmt = cast(DoWhileStatement)stmt) {
            return executeDoWhile(doWhileStmt);
        } else if (auto forStmt = cast(ForStatement)stmt) {
            return executeFor(forStmt);
        } else if (auto returnStmt = cast(ReturnStatement)stmt) {
            JSValue value = returnStmt.argument ? 
                evaluateExpression(returnStmt.argument) : JSValue(null);
            throw new ReturnValue(value);
        } else if (auto breakStmt = cast(BreakStatement)stmt) {
            throw new BreakException();
        } else if (auto continueStmt = cast(ContinueStatement)stmt) {
            throw new ContinueException();
        } else if (auto emptyStmt = cast(EmptyStatement)stmt) {
            return JSValue(null);
        }
        
        return JSValue(null);
    }
    
    /// Execute variable declaration
    private JSValue executeVariableDeclaration(VariableDeclaration varDecl) {
        foreach (i, identifier; varDecl.identifiers) {
            JSValue value = JSValue(null);
            if (i < varDecl.initializers.length && varDecl.initializers[i] !is null) {
                value = evaluateExpression(varDecl.initializers[i]);
            }
            setVariable(identifier, value);
        }
        return JSValue(null);
    }
    
    /// Execute block statement
    private JSValue executeBlock(BlockStatement block) {
        // Don't create new scope for block - JavaScript has function scope, not block scope for var
        // (let/const have block scope, but for simplicity we'll treat all as function-scoped)
        JSValue lastValue = JSValue(null);
        foreach (stmt; block.statements) {
            lastValue = executeStatement(stmt);
        }
        return lastValue;
    }
    
    /// Execute if statement
    private JSValue executeIf(IfStatement ifStmt) {
        JSValue testValue = evaluateExpression(ifStmt.test);
        
        if (isTruthy(testValue)) {
            return executeStatement(ifStmt.consequent);
        } else if (ifStmt.alternate !is null) {
            return executeStatement(ifStmt.alternate);
        }
        
        return JSValue(null);
    }
    
    /// Execute while statement
    private JSValue executeWhile(WhileStatement whileStmt) {
        while (isTruthy(evaluateExpression(whileStmt.test))) {
            try {
                executeStatement(whileStmt.body);
            } catch (BreakException e) {
                break;
            } catch (ContinueException e) {
                continue;
            }
        }
        return JSValue(null);
    }
    
    /// Execute do-while statement
    private JSValue executeDoWhile(DoWhileStatement doWhileStmt) {
        do {
            try {
                executeStatement(doWhileStmt.body);
            } catch (BreakException e) {
                break;
            } catch (ContinueException e) {
                continue;
            }
        } while (isTruthy(evaluateExpression(doWhileStmt.test)));
        
        return JSValue(null);
    }
    
    /// Execute for statement
    private JSValue executeFor(ForStatement forStmt) {
        // Don't create new scope - let's keep it simple for now
        
        // Execute init
        if (forStmt.init !is null) {
            executeStatement(forStmt.init);
        }
        
        // Execute loop
        while (true) {
            // Check test condition
            if (forStmt.test !is null) {
                if (!isTruthy(evaluateExpression(forStmt.test))) {
                    break;
                }
            }
            
            // Execute body
            try {
                executeStatement(forStmt.body);
            } catch (BreakException e) {
                break;
            } catch (ContinueException e) {
                // Continue to update
            }
            
            // Execute update
            if (forStmt.update !is null) {
                evaluateExpression(forStmt.update);
            }
        }
        
        return JSValue(null);
    }
    
    /// Evaluate an expression
    private JSValue evaluateExpression(Expression expr) {
        if (auto literal = cast(LiteralExpression)expr) {
            return literal.value;
        } else if (auto identifier = cast(IdentifierExpression)expr) {
            return getVariable(identifier.name);
        } else if (auto binary = cast(BinaryExpression)expr) {
            return evaluateBinaryExpression(binary);
        } else if (auto unary = cast(UnaryExpression)expr) {
            return evaluateUnaryExpression(unary);
        } else if (auto assignment = cast(AssignmentExpression)expr) {
            return evaluateAssignment(assignment);
        } else if (auto call = cast(CallExpression)expr) {
            return evaluateCall(call);
        } else if (auto member = cast(MemberExpression)expr) {
            return evaluateMember(member);
        } else if (auto array = cast(ArrayExpression)expr) {
            return evaluateArray(array);
        } else if (auto object = cast(ObjectExpression)expr) {
            return evaluateObject(object);
        } else if (auto funcExpr = cast(FunctionExpression)expr) {
            return JSValue(funcExpr); // Store function expression as value
        } else if (auto conditional = cast(ConditionalExpression)expr) {
            JSValue test = evaluateExpression(conditional.test);
            if (isTruthy(test)) {
                return evaluateExpression(conditional.consequent);
            } else {
                return evaluateExpression(conditional.alternate);
            }
        }
        
        throw new RuntimeException("Unknown expression type");
    }
    
    /// Evaluate binary expression
    private JSValue evaluateBinaryExpression(BinaryExpression binary) {
        JSValue left = evaluateExpression(binary.left);
        JSValue right = evaluateExpression(binary.right);
        
        switch (binary.operator) {
            case "+":
                // JavaScript's + can concatenate strings or add numbers
                if (left.type == typeid(string) || right.type == typeid(string)) {
                    return JSValue(toString(left) ~ toString(right));
                }
                return JSValue(toNumber(left) + toNumber(right));
            case "-":
                return JSValue(toNumber(left) - toNumber(right));
            case "*":
                return JSValue(toNumber(left) * toNumber(right));
            case "/":
                return JSValue(toNumber(left) / toNumber(right));
            case "%":
                return JSValue(toNumber(left) % toNumber(right));
            case "==":
                return JSValue(isLooselyEqual(left, right));
            case "!=":
                return JSValue(!isLooselyEqual(left, right));
            case "===":
                return JSValue(isStrictlyEqual(left, right));
            case "!==":
                return JSValue(!isStrictlyEqual(left, right));
            case "<":
                return JSValue(toNumber(left) < toNumber(right));
            case "<=":
                return JSValue(toNumber(left) <= toNumber(right));
            case ">":
                return JSValue(toNumber(left) > toNumber(right));
            case ">=":
                return JSValue(toNumber(left) >= toNumber(right));
            case "&&":
                return isTruthy(left) ? right : left;
            case "||":
                return isTruthy(left) ? left : right;
            case "&":
                return JSValue(toInt(left) & toInt(right));
            case "|":
                return JSValue(toInt(left) | toInt(right));
            case "^":
                return JSValue(toInt(left) ^ toInt(right));
            case "<<":
                return JSValue(toInt(left) << toInt(right));
            case ">>":
                return JSValue(toInt(left) >> toInt(right));
            default:
                throw new RuntimeException("Unknown binary operator: " ~ binary.operator);
        }
    }
    
    /// Evaluate unary expression
    private JSValue evaluateUnaryExpression(UnaryExpression unary) {
        if (unary.operator == "++" || unary.operator == "--") {
            // Get the current value
            if (auto id = cast(IdentifierExpression)unary.operand) {
                JSValue current = getVariable(id.name);
                double num = toNumber(current);
                double newValue = (unary.operator == "++") ? num + 1 : num - 1;
                setVariable(id.name, JSValue(newValue));
                
                // Prefix returns new value, postfix returns old value
                return unary.isPrefix ? JSValue(newValue) : JSValue(num);
            }
            throw new RuntimeException("Invalid operand for increment/decrement");
        }
        
        JSValue operand = evaluateExpression(unary.operand);
        
        switch (unary.operator) {
            case "!":
                return JSValue(!isTruthy(operand));
            case "~":
                return JSValue(~toInt(operand));
            case "+":
                return JSValue(toNumber(operand));
            case "-":
                return JSValue(-toNumber(operand));
            case "typeof":
                return JSValue(getTypeOf(operand));
            default:
                throw new RuntimeException("Unknown unary operator: " ~ unary.operator);
        }
    }
    
    /// Evaluate assignment expression
    private JSValue evaluateAssignment(AssignmentExpression assignment) {
        JSValue value;
        
        if (assignment.operator == "=") {
            value = evaluateExpression(assignment.right);
        } else {
            // Compound assignment
            JSValue left = evaluateExpression(assignment.left);
            JSValue right = evaluateExpression(assignment.right);
            
            switch (assignment.operator) {
                case "+=":
                    if (left.type == typeid(string) || right.type == typeid(string)) {
                        value = JSValue(toString(left) ~ toString(right));
                    } else {
                        value = JSValue(toNumber(left) + toNumber(right));
                    }
                    break;
                case "-=":
                    value = JSValue(toNumber(left) - toNumber(right));
                    break;
                case "*=":
                    value = JSValue(toNumber(left) * toNumber(right));
                    break;
                case "/=":
                    value = JSValue(toNumber(left) / toNumber(right));
                    break;
                case "%=":
                    value = JSValue(toNumber(left) % toNumber(right));
                    break;
                default:
                    throw new RuntimeException("Unknown assignment operator: " ~ assignment.operator);
            }
        }
        
        // Store the value
        if (auto id = cast(IdentifierExpression)assignment.left) {
            setVariable(id.name, value);
        } else {
            throw new RuntimeException("Invalid assignment target");
        }
        
        return value;
    }
    
    /// Evaluate function call
    private JSValue evaluateCall(CallExpression call) {
        // Handle built-in console.log
        if (auto member = cast(MemberExpression)call.callee) {
            if (auto obj = cast(IdentifierExpression)member.object) {
                if (auto prop = cast(IdentifierExpression)member.property) {
                    if (obj.name == "console" && prop.name == "log") {
                        foreach (arg; call.arguments) {
                            JSValue argValue = evaluateExpression(arg);
                            write(toString(argValue), " ");
                        }
                        writeln();
                        return JSValue(null);
                    }
                }
            }
        }
        
        // Handle regular function calls
        if (auto id = cast(IdentifierExpression)call.callee) {
            if (id.name in functions) {
                return callFunction(functions[id.name], call.arguments);
            }
        }
        
        throw new RuntimeException("Unknown function: " ~ call.callee.toString());
    }
    
    /// Call a function
    private JSValue callFunction(FunctionDeclaration func, Expression[] argExprs) {
        // Evaluate arguments
        JSValue[] args;
        foreach (argExpr; argExprs) {
            args ~= evaluateExpression(argExpr);
        }
        
        // Create new scope for function
        pushScope();
        scope(exit) popScope();
        
        // Bind parameters
        foreach (i, param; func.parameters) {
            if (i < args.length) {
                setVariable(param, args[i]);
            } else {
                setVariable(param, JSValue(null));
            }
        }
        
        // Execute function body
        try {
            foreach (stmt; func.body) {
                executeStatement(stmt);
            }
        } catch (ReturnValue rv) {
            return rv.value;
        }
        
        return JSValue(null);
    }
    
    /// Evaluate member expression
    private JSValue evaluateMember(MemberExpression member) {
        // For simplicity, just return undefined for member access
        return JSValue(null);
    }
    
    /// Evaluate array expression
    private JSValue evaluateArray(ArrayExpression array) {
        JSValue[] elements;
        foreach (elem; array.elements) {
            elements ~= evaluateExpression(elem);
        }
        return JSValue(elements);
    }
    
    /// Evaluate object expression
    private JSValue evaluateObject(ObjectExpression object) {
        // For simplicity, return a string representation
        return JSValue(object.toString());
    }
    
    // === Helper methods ===
    
    /// Check if value is truthy
    private bool isTruthy(JSValue value) {
        if (value.type == typeid(bool)) {
            return value.get!bool;
        } else if (value.type == typeid(double)) {
            double num = value.get!double;
            return num != 0 && !isNaN(num);
        } else if (value.type == typeid(string)) {
            return value.get!string.length > 0;
        } else if (value.type == typeid(null)) {
            return false;
        }
        return true;
    }
    
    /// Convert value to number
    private double toNumber(JSValue value) {
        if (value.type == typeid(double)) {
            return value.get!double;
        } else if (value.type == typeid(bool)) {
            return value.get!bool ? 1.0 : 0.0;
        } else if (value.type == typeid(string)) {
            try {
                return value.get!string.to!double;
            } catch (Exception e) {
                return double.nan;
            }
        }
        return 0.0;
    }
    
    /// Convert value to integer
    private long toInt(JSValue value) {
        return cast(long)toNumber(value);
    }
    
    /// Convert value to string
    private string toString(JSValue value) {
        if (value.type == typeid(string)) {
            return value.get!string;
        } else if (value.type == typeid(double)) {
            return value.get!double.to!string;
        } else if (value.type == typeid(bool)) {
            return value.get!bool ? "true" : "false";
        } else if (value.type == typeid(null)) {
            return "null";
        }
        return "[object Object]";
    }
    
    /// Get typeof value
    private string getTypeOf(JSValue value) {
        if (value.type == typeid(double)) {
            return "number";
        } else if (value.type == typeid(string)) {
            return "string";
        } else if (value.type == typeid(bool)) {
            return "boolean";
        } else if (value.type == typeid(null)) {
            return "undefined";
        }
        return "object";
    }
    
    /// Loose equality (==)
    private bool isLooselyEqual(JSValue left, JSValue right) {
        if (left.type == right.type) {
            return isStrictlyEqual(left, right);
        }
        
        // Convert and compare
        return toNumber(left) == toNumber(right);
    }
    
    /// Strict equality (===)
    private bool isStrictlyEqual(JSValue left, JSValue right) {
        if (left.type != right.type) {
            return false;
        }
        
        if (left.type == typeid(double)) {
            return left.get!double == right.get!double;
        } else if (left.type == typeid(string)) {
            return left.get!string == right.get!string;
        } else if (left.type == typeid(bool)) {
            return left.get!bool == right.get!bool;
        }
        
        return false;
    }
    
    /// Push new scope
    private void pushScope() {
        JSValue[string] newScope;
        scopes ~= newScope;
    }
    
    /// Pop scope
    private void popScope() {
        if (scopes.length > 1) {
            scopes.length = scopes.length - 1;
        }
    }
    
    /// Set variable in current scope
    private void setVariable(string name, JSValue value) {
        scopes[scopes.length - 1][name] = value;
    }
    
    /// Get variable from scopes
    JSValue getVariable(string name) {
        // Search from innermost to outermost scope
        for (long i = cast(long)scopes.length - 1; i >= 0; i--) {
            if (name in scopes[i]) {
                return scopes[i][name];
            }
        }
        return JSValue(null); // undefined
    }
}
