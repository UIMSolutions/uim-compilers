/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module uim.compilers.fortran.interpreter;

import uim.compilers.fortran;

mixin(ShowModule!());

@safe:

/// Runtime exception
class RuntimeException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) {
        super(msg, file, line);
    }
}

/// Fortran Interpreter
class Interpreter {
    private FortranValue[string] variables;
    private SubroutineStatement[string] subroutines;
    private FunctionStatement[string] functions;
    private bool exitLoop;
    private bool cycleLoop;
    private bool shouldReturn;
    
    this() {
        exitLoop = false;
        cycleLoop = false;
        shouldReturn = false;
    }
    
    /// Execute a program
    void execute(Program program) {
        // First pass: collect subroutine and function definitions
        foreach (stmt; program.statements) {
            if (auto subStmt = cast(SubroutineStatement)stmt) {
                subroutines[subStmt.name.toLower] = subStmt;
            } else if (auto funcStmt = cast(FunctionStatement)stmt) {
                functions[funcStmt.name.toLower] = funcStmt;
            }
        }
        
        // Second pass: execute top-level statements
        foreach (stmt; program.statements) {
            if (!cast(SubroutineStatement)stmt && !cast(FunctionStatement)stmt) {
                executeStatement(stmt);
            }
        }
    }
    
    /// Execute a single statement
    private void executeStatement(Statement stmt) {
        if (shouldReturn || exitLoop) return;
        
        if (auto declStmt = cast(DeclarationStatement)stmt) {
            executeDeclaration(declStmt);
        } else if (auto assignStmt = cast(AssignmentStatement)stmt) {
            executeAssignment(assignStmt);
        } else if (auto ifStmt = cast(IfStatement)stmt) {
            executeIf(ifStmt);
        } else if (auto doStmt = cast(DoStatement)stmt) {
            executeDo(doStmt);
        } else if (auto printStmt = cast(PrintStatement)stmt) {
            executePrint(printStmt);
        } else if (auto callStmt = cast(CallStatement)stmt) {
            executeCall(callStmt);
        } else if (auto stopStmt = cast(StopStatement)stmt) {
            // Stop program execution
            return;
        } else if (auto exitStmt = cast(ExitStatement)stmt) {
            exitLoop = true;
        } else if (auto cycleStmt = cast(CycleStatement)stmt) {
            cycleLoop = true;
        } else if (auto returnStmt = cast(ReturnStatement)stmt) {
            shouldReturn = true;
        }
    }
    
    /// Execute declaration statement
    private void executeDeclaration(DeclarationStatement stmt) {
        foreach (i, varName; stmt.variables) {
            FortranValue initialValue;
            
            if (i < stmt.initializers.length && stmt.initializers[i] !is null) {
                initialValue = evaluateExpression(stmt.initializers[i]);
            } else {
                // Default values based on type
                string typeName = stmt.typeName.toLower;
                if (typeName == "integer") {
                    initialValue = FortranValue(0);
                } else if (typeName == "real" || typeName == "double precision") {
                    initialValue = FortranValue(0.0);
                } else if (typeName == "logical") {
                    initialValue = FortranValue(false);
                } else if (typeName == "character") {
                    initialValue = FortranValue("");
                } else {
                    initialValue = FortranValue(0);
                }
            }
            
            variables[varName.toLower] = initialValue;
        }
    }
    
    /// Execute assignment statement
    private void executeAssignment(AssignmentStatement stmt) {
        FortranValue value = evaluateExpression(stmt.value);
        
        if (auto varExpr = cast(VariableExpression)stmt.target) {
            variables[varExpr.name.toLower] = value;
        } else if (auto arrExpr = cast(ArrayExpression)stmt.target) {
            // For simplicity, treat as simple variable
            variables[arrExpr.name.toLower] = value;
        } else {
            throw new RuntimeException("Invalid assignment target");
        }
    }
    
    /// Execute IF statement
    private void executeIf(IfStatement stmt) {
        FortranValue condition = evaluateExpression(stmt.condition);
        
        if (isTruthy(condition)) {
            foreach (s; stmt.thenBlock) {
                executeStatement(s);
                if (shouldReturn || exitLoop) break;
            }
        } else if (stmt.elseBlock.length > 0) {
            foreach (s; stmt.elseBlock) {
                executeStatement(s);
                if (shouldReturn || exitLoop) break;
            }
        }
    }
    
    /// Execute DO loop
    private void executeDo(DoStatement stmt) {
        // Evaluate loop bounds
        FortranValue startVal = evaluateExpression(stmt.start);
        FortranValue endVal = evaluateExpression(stmt.end);
        
        double stepVal = 1.0;
        if (stmt.step !is null) {
            FortranValue stepValue = evaluateExpression(stmt.step);
            stepVal = toNumber(stepValue);
        }
        
        double start = toNumber(startVal);
        double end = toNumber(endVal);
        
        // Execute loop
        for (double i = start; stepVal > 0 ? i <= end : i >= end; i += stepVal) {
            variables[stmt.loopVar.toLower] = FortranValue(i);
            
            foreach (s; stmt.body) {
                cycleLoop = false;
                executeStatement(s);
                
                if (exitLoop) {
                    exitLoop = false;
                    return;
                }
                
                if (cycleLoop) {
                    break;
                }
                
                if (shouldReturn) {
                    return;
                }
            }
        }
    }
    
    /// Execute PRINT statement
    private void executePrint(PrintStatement stmt) {
        foreach (expr; stmt.expressions) {
            FortranValue value = evaluateExpression(expr);
            write(valueToString(value), " ");
        }
        writeln();
    }
    
    /// Execute CALL statement
    private void executeCall(CallStatement stmt) {
        string subName = stmt.name.toLower;
        
        if (subName in subroutines) {
            SubroutineStatement sub = subroutines[subName];
            
            // Save current variables
            FortranValue[string] savedVars = variables.dup;
            
            // Bind parameters
            foreach (i, param; sub.parameters) {
                if (i < stmt.arguments.length) {
                    FortranValue argValue = evaluateExpression(stmt.arguments[i]);
                    variables[param.toLower] = argValue;
                }
            }
            
            // Execute subroutine body
            bool oldReturn = shouldReturn;
            shouldReturn = false;
            
            foreach (s; sub.body) {
                executeStatement(s);
                if (shouldReturn) break;
            }
            
            shouldReturn = oldReturn;
            
            // Restore variables (simplified - in real Fortran, parameters can be modified)
            variables = savedVars;
        } else {
            throw new RuntimeException("Unknown subroutine: " ~ stmt.name);
        }
    }
    
    /// Evaluate an expression
    private FortranValue evaluateExpression(Expression expr) {
        if (auto literal = cast(LiteralExpression)expr) {
            return literal.value;
        } else if (auto varExpr = cast(VariableExpression)expr) {
            string varName = varExpr.name.toLower;
            if (varName in variables) {
                return variables[varName];
            }
            throw new RuntimeException("Undefined variable: " ~ varExpr.name);
        } else if (auto binary = cast(BinaryExpression)expr) {
            return evaluateBinaryExpression(binary);
        } else if (auto unary = cast(UnaryExpression)expr) {
            return evaluateUnaryExpression(unary);
        } else if (auto call = cast(CallExpression)expr) {
            return evaluateCall(call);
        } else if (auto arrExpr = cast(ArrayExpression)expr) {
            // For simplicity, treat as variable access
            string varName = arrExpr.name.toLower;
            if (varName in variables) {
                return variables[varName];
            }
            throw new RuntimeException("Undefined array: " ~ arrExpr.name);
        }
        
        throw new RuntimeException("Unknown expression type");
    }
    
    /// Evaluate binary expression
    private FortranValue evaluateBinaryExpression(BinaryExpression binary) {
        FortranValue left = evaluateExpression(binary.left);
        FortranValue right = evaluateExpression(binary.right);
        
        string op = binary.operator.toLower;
        
        switch (op) {
            case "+":
                return FortranValue(toNumber(left) + toNumber(right));
            case "-":
                return FortranValue(toNumber(left) - toNumber(right));
            case "*":
                return FortranValue(toNumber(left) * toNumber(right));
            case "/":
                return FortranValue(toNumber(left) / toNumber(right));
            case "**":
                return FortranValue(pow(toNumber(left), toNumber(right)));
            case "==":
            case ".eq.":
                return FortranValue(isEqual(left, right));
            case "/=":
            case ".ne.":
                return FortranValue(!isEqual(left, right));
            case "<":
            case ".lt.":
                return FortranValue(toNumber(left) < toNumber(right));
            case "<=":
            case ".le.":
                return FortranValue(toNumber(left) <= toNumber(right));
            case ">":
            case ".gt.":
                return FortranValue(toNumber(left) > toNumber(right));
            case ">=":
            case ".ge.":
                return FortranValue(toNumber(left) >= toNumber(right));
            case ".and.":
                return FortranValue(isTruthy(left) && isTruthy(right));
            case ".or.":
                return FortranValue(isTruthy(left) || isTruthy(right));
            default:
                throw new RuntimeException("Unknown binary operator: " ~ binary.operator);
        }
    }
    
    /// Evaluate unary expression
    private FortranValue evaluateUnaryExpression(UnaryExpression unary) {
        FortranValue operand = evaluateExpression(unary.operand);
        
        string op = unary.operator.toLower;
        
        switch (op) {
            case "+":
                return operand;
            case "-":
                return FortranValue(-toNumber(operand));
            case ".not.":
                return FortranValue(!isTruthy(operand));
            default:
                throw new RuntimeException("Unknown unary operator: " ~ unary.operator);
        }
    }
    
    /// Evaluate function call
    private FortranValue evaluateCall(CallExpression call) {
        string funcName = call.name.toLower;
        
        // Check for built-in functions
        if (funcName == "sqrt" && call.arguments.length == 1) {
            import std.math : sqrt;
            double arg = toNumber(evaluateExpression(call.arguments[0]));
            return FortranValue(sqrt(arg));
        }
        if (funcName == "abs" && call.arguments.length == 1) {
            import std.math : abs;
            double arg = toNumber(evaluateExpression(call.arguments[0]));
            return FortranValue(abs(arg));
        }
        
        // Check for user-defined functions
        if (funcName in functions) {
            FunctionStatement func = functions[funcName];
            
            // Save current variables
            FortranValue[string] savedVars = variables.dup;
            
            // Bind parameters
            foreach (i, param; func.parameters) {
                if (i < call.arguments.length) {
                    FortranValue argValue = evaluateExpression(call.arguments[i]);
                    variables[param.toLower] = argValue;
                }
            }
            
            // Execute function body
            bool oldReturn = shouldReturn;
            shouldReturn = false;
            
            foreach (s; func.body) {
                executeStatement(s);
                if (shouldReturn) break;
            }
            
            shouldReturn = oldReturn;
            
            // Get return value (assigned to function name)
            FortranValue result = variables[funcName];
            
            // Restore variables
            variables = savedVars;
            
            return result;
        }
        
        throw new RuntimeException("Unknown function: " ~ call.name);
    }
    
    // === Helper methods ===
    
    /// Check if value is truthy
    private bool isTruthy(FortranValue value) {
        if (value.type == typeid(bool)) {
            return value.get!bool;
        } else if (value.type == typeid(double)) {
            return value.get!double != 0;
        } else if (value.type == typeid(long)) {
            return value.get!long != 0;
        }
        return false;
    }
    
    /// Convert value to number
    private double toNumber(FortranValue value) {
        if (value.type == typeid(double)) {
            return value.get!double;
        } else if (value.type == typeid(long)) {
            return cast(double)value.get!long;
        } else if (value.type == typeid(bool)) {
            return value.get!bool ? 1.0 : 0.0;
        }
        return 0.0;
    }
    
    /// Check equality
    private bool isEqual(FortranValue left, FortranValue right) {
        if (left.type == right.type) {
            if (left.type == typeid(double)) {
                return left.get!double == right.get!double;
            } else if (left.type == typeid(bool)) {
                return left.get!bool == right.get!bool;
            } else if (left.type == typeid(string)) {
                return left.get!string == right.get!string;
            }
        }
        return toNumber(left) == toNumber(right);
    }
    
    /// Convert value to string
    private string valueToString(FortranValue value) {
        if (value.type == typeid(double)) {
            return value.get!double.to!string;
        } else if (value.type == typeid(long)) {
            return value.get!long.to!string;
        } else if (value.type == typeid(bool)) {
            return value.get!bool ? ".TRUE." : ".FALSE.";
        } else if (value.type == typeid(string)) {
            return value.get!string;
        }
        return "UNDEFINED";
    }
    
    /// Get variable value (for testing)
    FortranValue getVariable(string name) {
        string varName = name.toLower;
        if (varName in variables) {
            return variables[varName];
        }
        return FortranValue(0);
    }
}
