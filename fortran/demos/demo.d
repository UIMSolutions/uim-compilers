module fortran.demos.demo;

import std.stdio;
import fortrancompiler;

void main() {
    writeln("=== Fortran Compiler Demo ===\n");
    
    // Example 1: Simple arithmetic and variables
    writeln("Example 1: Variables and Arithmetic");
    string example1 = q"FORTRAN
PROGRAM Test1
    INTEGER :: x, y, z
    x = 5
    y = 3
    z = x + y * 2
    PRINT *, z
END PROGRAM Test1
FORTRAN";
    
    try {
        auto lexer1 = new Lexer(example1);
        auto tokens1 = lexer1.tokenize();
        auto parser1 = new Parser(tokens1);
        auto program1 = parser1.parse();
        auto interp1 = new Interpreter();
        interp1.execute(program1);
    } catch (Exception e) {
        writeln("Error: ", e.msg);
    }
    
    // Example 2: IF statement
    writeln("\nExample 2: IF Statement");
    string example2 = q"FORTRAN
PROGRAM Test2
    INTEGER :: age
    age = 25
    IF (age >= 18) THEN
        PRINT *, 1
    ELSE
        PRINT *, 0
    END IF
END PROGRAM Test2
FORTRAN";
    
    try {
        auto lexer2 = new Lexer(example2);
        auto tokens2 = lexer2.tokenize();
        auto parser2 = new Parser(tokens2);
        auto program2 = parser2.parse();
        auto interp2 = new Interpreter();
        interp2.execute(program2);
    } catch (Exception e) {
        writeln("Error: ", e.msg);
    }
    
    // Example 3: DO loop
    writeln("\nExample 3: DO Loop (sum 1 to 5)");
    string example3 = q"FORTRAN
PROGRAM Test3
    INTEGER :: i, sum
    sum = 0
    DO i = 1, 5
        sum = sum + i
    END DO
    PRINT *, sum
END PROGRAM Test3
FORTRAN";
    
    try {
        auto lexer3 = new Lexer(example3);
        auto tokens3 = lexer3.tokenize();
        auto parser3 = new Parser(tokens3);
        auto program3 = parser3.parse();
        auto interp3 = new Interpreter();
        interp3.execute(program3);
    } catch (Exception e) {
        writeln("Error: ", e.msg);
    }
    
    // Example 4: Power operator
    writeln("\nExample 4: Power Operator (2^10)");
    string example4 = q"FORTRAN
PROGRAM Test4
    INTEGER :: result
    result = 2 ** 10
    PRINT *, result
END PROGRAM Test4
FORTRAN";
    
    try {
        auto lexer4 = new Lexer(example4);
        auto tokens4 = lexer4.tokenize();
        auto parser4 = new Parser(tokens4);
        auto program4 = parser4.parse();
        auto interp4 = new Interpreter();
        interp4.execute(program4);
    } catch (Exception e) {
        writeln("Error: ", e.msg);
    }
    
    // Example 5: Logical operators
    writeln("\nExample 5: Logical Operators");
    string example5 = q"FORTRAN
PROGRAM Test5
    INTEGER :: a, b
    a = 10
    b = 20
    IF (a .LT. 15 .AND. b .GT. 15) THEN
        PRINT *, 1
    ELSE
        PRINT *, 0
    END IF
END PROGRAM Test5
FORTRAN";
    
    try {
        auto lexer5 = new Lexer(example5);
        auto tokens5 = lexer5.tokenize();
        auto parser5 = new Parser(tokens5);
        auto program5 = parser5.parse();
        auto interp5 = new Interpreter();
        interp5.execute(program5);
    } catch (Exception e) {
        writeln("Error: ", e.msg);
    }
    
    writeln("\n=== All examples completed ===");
}
