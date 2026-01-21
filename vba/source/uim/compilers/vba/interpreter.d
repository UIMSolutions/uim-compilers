/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.vba.interpreter;

import std.stdio;
import std.conv : to;
import std.variant;
import std.string : toLower, toUpper;
import std.algorithm : find;
import uim.compilers.vba.ast;

/// Runtime exception
class RuntimeException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// VBA Interpreter
class Interpreter {
    private VBAValue[string] variables;
    private SubStatement[string] procedures;
    private FunctionStatement[string] functions;
    private bool exitFlag;
    private VBAValue functionReturnValue;
    
    this() {
        exitFlag = false;
    }
    
    /// Execute a program
    void execute(Program program) {
        // First pass: collect procedure and function definitions
        foreach (stmt; program.statements) {
            if (auto subStmt = cast(SubStatement)stmt) {
                procedures[subStmt.name.toLower] = subStmt;
            } else if (auto funcStmt = cast(FunctionStatement)stmt) {
                functions[funcStmt.name.toLower] = funcStmt;
            }
        }
        
        // Second pass: execute top-level statements
        foreach (stmt; program.statements) {
            if (!cast(SubStatement)stmt && !cast(FunctionStatement)stmt) {
                executeStatement(stmt);
            }
        }
    }
    
    /// Execute a single statement
    private void executeStatement(Statement stmt) {
        if (exitFlag) return;
        
        if (auto dimStmt = cast(DimStatement)stmt) {
            executeDim(dimStmt);
        } else if (auto assignStmt = cast(AssignmentStatement)stmt) {
            executeAssignment(assignStmt);
        } else if (auto ifStmt = cast(IfStatement)stmt) {
            executeIf(ifStmt);
        } else if (auto forStmt = cast(ForStatement)stmt) {
            executeFor(forStmt);
        } else if (auto doStmt = cast(DoLoopStatement)stmt) {
            executeDoLoop(doStmt);
        } else if (auto callStmt = cast(CallStatement)stmt) {
            evaluateExpression(callStmt.callExpr);
        } else if (auto exprStmt = cast(ExpressionStatement)stmt) {
            evaluateExpression(exprStmt.expression);
        } else if (auto exitStmt = cast(ExitStatement)stmt) {
            exitFlag = true;
        }
    }
    
    /// Execute DIM statement
    private void executeDim(DimStatement stmt) {
        VBAValue initialValue;
        if (stmt.initialValue) {
            initialValue = evaluateExpression(stmt.initialValue);
        } else {
            // Default values based on type
            if (stmt.dataType) {
                string typeName = stmt.dataType.typeName.toLower;
                if (typeName == "integer" || typeName == "long") {
                    initialValue = Variant(0);
                } else if (typeName == "string") {
                    initialValue = Variant("");
                } else if (typeName == "boolean") {
                    initialValue = Variant(false);
                } else if (typeName == "double" || typeName == "single") {
                    initialValue = Variant(0.0);
                } else {
                    initialValue = Variant(null);
                }
            } else {
                initialValue = Variant(null);
            }
        }
        variables[stmt.varName.toLower] = initialValue;
    }
    
    /// Execute assignment statement
    private void executeAssignment(AssignmentStatement stmt) {
        VBAValue value = evaluateExpression(stmt.value);
        variables[stmt.varName.toLower] = value;
    }
    
    /// Execute IF statement
    private void executeIf(IfStatement stmt) {
        VBAValue conditionValue = evaluateExpression(stmt.condition);
        bool condition = toBool(conditionValue);
        
        if (condition) {
            foreach (thenStmt; stmt.thenStatements) {
                executeStatement(thenStmt);
                if (exitFlag) break;
            }
        } else {
            foreach (elseStmt; stmt.elseStatements) {
                executeStatement(elseStmt);
                if (exitFlag) break;
            }
        }
    }
    
    /// Execute FOR loop
    private void executeFor(ForStatement stmt) {
        VBAValue startVal = evaluateExpression(stmt.startValue);
        VBAValue endVal = evaluateExpression(stmt.endValue);
        VBAValue stepVal = stmt.stepValue ? evaluateExpression(stmt.stepValue) : Variant(1);
        
        double start = toDouble(startVal);
        double end = toDouble(endVal);
        double step = toDouble(stepVal);
        
        for (double i = start; step > 0 ? i <= end : i >= end; i += step) {
            variables[stmt.loopVar.toLower] = Variant(i);
            
            foreach (bodyStmt; stmt.body) {
                executeStatement(bodyStmt);
                if (exitFlag) break;
            }
            
            if (exitFlag) {
                exitFlag = false;
                break;
            }
        }
    }
    
    /// Execute DO...LOOP
    private void executeDoLoop(DoLoopStatement stmt) {
        while (true) {
            // Check condition at start if needed
            if (stmt.condition && stmt.checkAtStart) {
                bool condition = toBool(evaluateExpression(stmt.condition));
                if (stmt.isWhile) {
                    if (!condition) break;
                } else { // UNTIL
                    if (condition) break;
                }
            }
            
            // Execute body
            foreach (bodyStmt; stmt.body) {
                executeStatement(bodyStmt);
                if (exitFlag) break;
            }
            
            if (exitFlag) {
                exitFlag = false;
                break;
            }
            
            // Check condition at end if needed
            if (stmt.condition && !stmt.checkAtStart) {
                bool condition = toBool(evaluateExpression(stmt.condition));
                if (stmt.isWhile) {
                    if (!condition) break;
                } else { // UNTIL
                    if (condition) break;
                }
            }
            
            // If no condition, loop forever (until EXIT)
            if (!stmt.condition) {
                break;
            }
        }
    }
    
    /// Evaluate an expression
    private VBAValue evaluateExpression(Expression expr) {
        if (auto litExpr = cast(LiteralExpression)expr) {
            return litExpr.value;
        } else if (auto varExpr = cast(VariableExpression)expr) {
            string varName = varExpr.name.toLower;
            if (varName in variables) {
                return variables[varName];
            }
            throw new RuntimeException("Undefined variable: " ~ varExpr.name);
        } else if (auto binExpr = cast(BinaryExpression)expr) {
            return evaluateBinaryExpression(binExpr);
        } else if (auto unaryExpr = cast(UnaryExpression)expr) {
            return evaluateUnaryExpression(unaryExpr);
        } else if (auto callExpr = cast(CallExpression)expr) {
            return evaluateCall(callExpr);
        }
        
        throw new RuntimeException("Unknown expression type");
    }
    
    /// Evaluate binary expression
    private VBAValue evaluateBinaryExpression(BinaryExpression expr) {
        VBAValue left = evaluateExpression(expr.left);
        VBAValue right = evaluateExpression(expr.right);
        
        string op = expr.operator;
        
        // Arithmetic operators
        if (op == "+") {
            return Variant(toDouble(left) + toDouble(right));
        } else if (op == "-") {
            return Variant(toDouble(left) - toDouble(right));
        } else if (op == "*") {
            return Variant(toDouble(left) * toDouble(right));
        } else if (op == "/") {
            return Variant(toDouble(left) / toDouble(right));
        } else if (op == "\\") {
            return Variant(cast(long)(toDouble(left) / toDouble(right)));
        } else if (op == "Mod" || op == "mod") {
            return Variant(cast(long)toDouble(left) % cast(long)toDouble(right));
        }
        
        // String concatenation
        if (op == "&") {
            return Variant(toString(left) ~ toString(right));
        }
        
        // Comparison operators
        if (op == "=") {
            return Variant(toDouble(left) == toDouble(right));
        } else if (op == "<>") {
            return Variant(toDouble(left) != toDouble(right));
        } else if (op == "<") {
            return Variant(toDouble(left) < toDouble(right));
        } else if (op == ">") {
            return Variant(toDouble(left) > toDouble(right));
        } else if (op == "<=") {
            return Variant(toDouble(left) <= toDouble(right));
        } else if (op == ">=") {
            return Variant(toDouble(left) >= toDouble(right));
        }
        
        // Logical operators
        if (op == "And" || op == "and") {
            return Variant(toBool(left) && toBool(right));
        } else if (op == "Or" || op == "or") {
            return Variant(toBool(left) || toBool(right));
        }
        
        throw new RuntimeException("Unknown operator: " ~ op);
    }
    
    /// Evaluate unary expression
    private VBAValue evaluateUnaryExpression(UnaryExpression expr) {
        VBAValue operand = evaluateExpression(expr.operand);
        
        if (expr.operator == "-") {
            return Variant(-toDouble(operand));
        } else if (expr.operator == "Not" || expr.operator == "not") {
            return Variant(!toBool(operand));
        }
        
        throw new RuntimeException("Unknown unary operator: " ~ expr.operator);
    }
    
    /// Evaluate function/procedure call
    private VBAValue evaluateCall(CallExpression expr) {
        string funcName = expr.functionName.toLower;
        
        // Built-in functions
        if (funcName == "msgbox") {
            if (expr.arguments.length > 0) {
                VBAValue message = evaluateExpression(expr.arguments[0]);
                writeln("MsgBox: ", toString(message));
            }
            return Variant(1); // vbOK
        } else if (funcName == "inputbox") {
            if (expr.arguments.length > 0) {
                VBAValue prompt = evaluateExpression(expr.arguments[0]);
                writeln("InputBox: ", toString(prompt));
                write("Input: ");
                string input = readln();
                return Variant(input);
            }
            return Variant("");
        } else if (funcName == "len") {
            if (expr.arguments.length > 0) {
                VBAValue str = evaluateExpression(expr.arguments[0]);
                return Variant(toString(str).length);
            }
            return Variant(0);
        } else if (funcName == "ucase") {
            if (expr.arguments.length > 0) {
                VBAValue str = evaluateExpression(expr.arguments[0]);
                return Variant(toUpper(toString(str)));
            }
            return Variant("");
        } else if (funcName == "lcase") {
            if (expr.arguments.length > 0) {
                VBAValue str = evaluateExpression(expr.arguments[0]);
                return Variant(toLower(toString(str)));
            }
            return Variant("");
        }
        
        // User-defined procedures
        if (funcName in procedures) {
            executeProcedure(procedures[funcName], expr.arguments);
            return Variant(null);
        }
        
        // User-defined functions
        if (funcName in functions) {
            return executeFunction(functions[funcName], expr.arguments);
        }
        
        throw new RuntimeException("Unknown function: " ~ expr.functionName);
    }
    
    /// Execute a procedure
    private void executeProcedure(SubStatement proc, Expression[] args) {
        // Save current variable state
        auto savedVars = variables.dup;
        
        // Bind parameters
        foreach (i, param; proc.parameters) {
            if (i < args.length) {
                variables[param.toLower] = evaluateExpression(args[i]);
            }
        }
        
        // Execute procedure body
        bool savedExitFlag = exitFlag;
        exitFlag = false;
        
        foreach (stmt; proc.body) {
            executeStatement(stmt);
            if (exitFlag) break;
        }
        
        exitFlag = savedExitFlag;
        
        // Restore variables
        variables = savedVars;
    }
    
    /// Execute a function
    private VBAValue executeFunction(FunctionStatement func, Expression[] args) {
        // Save current variable state
        auto savedVars = variables.dup;
        
        // Bind parameters
        foreach (i, param; func.parameters) {
            if (i < args.length) {
                variables[param.toLower] = evaluateExpression(args[i]);
            }
        }
        
        // Initialize function return value
        variables[func.name.toLower] = Variant(0);
        
        // Execute function body
        bool savedExitFlag = exitFlag;
        exitFlag = false;
        
        foreach (stmt; func.body) {
            executeStatement(stmt);
            if (exitFlag) break;
        }
        
        exitFlag = savedExitFlag;
        
        // Get return value
        VBAValue returnValue = variables[func.name.toLower];
        
        // Restore variables
        variables = savedVars;
        
        return returnValue;
    }
    
    /// Convert VBAValue to bool
    private bool toBool(VBAValue value) {
        if (value.type == typeid(bool)) {
            return value.get!bool;
        } else if (value.type == typeid(long) || value.type == typeid(int)) {
            return value.coerce!long != 0;
        } else if (value.type == typeid(double) || value.type == typeid(float)) {
            return value.coerce!double != 0.0;
        }
        return false;
    }
    
    /// Convert VBAValue to double
    private double toDouble(VBAValue value) {
        if (value.type == typeid(double)) {
            return value.get!double;
        } else if (value.type == typeid(float)) {
            return value.get!float;
        } else if (value.type == typeid(long)) {
            return cast(double)value.get!long;
        } else if (value.type == typeid(int)) {
            return cast(double)value.get!int;
        } else if (value.type == typeid(string)) {
            return value.get!string.to!double;
        }
        return 0.0;
    }
    
    /// Convert VBAValue to string
    private string toString(VBAValue value) {
        if (value.type == typeid(string)) {
            return value.get!string;
        } else if (value.type == typeid(double)) {
            return value.get!double.to!string;
        } else if (value.type == typeid(long)) {
            return value.get!long.to!string;
        } else if (value.type == typeid(int)) {
            return value.get!int.to!string;
        } else if (value.type == typeid(bool)) {
            return value.get!bool ? "True" : "False";
        }
        return "";
    }
    
    /// Get variable value (for testing/debugging)
    VBAValue getVariable(string name) {
        string key = name.toLower;
        if (key in variables) {
            return variables[key];
        }
        throw new RuntimeException("Variable not found: " ~ name);
    }
}
