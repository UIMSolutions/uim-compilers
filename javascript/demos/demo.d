module javascript.demos.demo;

import std.stdio;
import jscompiler;

void main()
{
    writeln("=== JavaScript Interpreter Demo ===\n");
    
    // Example 1: Variable declarations
    writeln("Example 1: Variable declarations");
    string code1 = "let x = 42; const y = 10; var z = x + y;";
    auto lexer1 = new Lexer(code1);
    auto tokens1 = lexer1.tokenize();
    auto parser1 = new Parser(tokens1);
    auto program1 = parser1.parse();
    auto interpreter1 = new Interpreter();
    interpreter1.execute(program1);
    writeln("Result: x = ", interpreter1.getVariable("x"));
    writeln("Result: y = ", interpreter1.getVariable("y"));
    writeln("Result: z = ", interpreter1.getVariable("z"));
    writeln();

    // Example 2: Arithmetic operations
    writeln("Example 2: Arithmetic operations");
    string code2 = "let result = 10 + 5 * 2 - 3;";
    auto lexer2 = new Lexer(code2);
    auto tokens2 = lexer2.tokenize();
    auto parser2 = new Parser(tokens2);
    auto program2 = parser2.parse();
    auto interpreter2 = new Interpreter();
    interpreter2.execute(program2);
    writeln("Result: result = ", interpreter2.getVariable("result"));
    writeln();

    // Example 3: IF statement
    writeln("Example 3: IF statement");
    string code3 = "let age = 25; let status; if (age >= 18) { status = \"Adult\"; } else { status = \"Minor\"; }";
    auto lexer3 = new Lexer(code3);
    auto tokens3 = lexer3.tokenize();
    auto parser3 = new Parser(tokens3);
    auto program3 = parser3.parse();
    auto interpreter3 = new Interpreter();
    interpreter3.execute(program3);
    writeln("Result: status = ", interpreter3.getVariable("status"));
    writeln();

    // Example 4: FOR loop
    writeln("Example 4: FOR loop");
    string code4 = "let sum = 0; for (let i = 1; i <= 5; i = i + 1) { sum = sum + i; }";
    auto lexer4 = new Lexer(code4);
    auto tokens4 = lexer4.tokenize();
    auto parser4 = new Parser(tokens4);
    auto program4 = parser4.parse();
    auto interpreter4 = new Interpreter();
    interpreter4.execute(program4);
    writeln("Result: sum = ", interpreter4.getVariable("sum"));
    writeln();

    // Example 5: Function definition and call
    writeln("Example 5: Function definition and call");
    string code5 = "function add(a, b) { return a + b; } let result = add(10, 20);";
    auto lexer5 = new Lexer(code5);
    auto tokens5 = lexer5.tokenize();
    auto parser5 = new Parser(tokens5);
    auto program5 = parser5.parse();
    auto interpreter5 = new Interpreter();
    interpreter5.execute(program5);
    writeln("Result: result = ", interpreter5.getVariable("result"));
    writeln();

    writeln("=== All tests completed successfully! ===");
}
