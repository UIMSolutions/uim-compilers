/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module vba.demos.vba_demo;

import std.stdio;
import uim.compilers.vba;

void main()
{
    writeln("=== VBA Interpreter Demo ===\n");
    
    // Example 1: Variable declaration
    writeln("Example 1: Variable declaration");
    string code1 = "Dim x As Integer\nx = 42";
    auto lexer1 = new Lexer(code1);
    auto tokens1 = lexer1.tokenize();
    auto parser1 = new Parser(tokens1);
    auto program1 = parser1.parse();
    auto interpreter1 = new Interpreter();
    interpreter1.execute(program1);
    writeln("Result: x = ", interpreter1.getVariable("x"));
    writeln();

    // Example 2: Arithmetic operations
    writeln("Example 2: Arithmetic operations");
    string code2 = "Dim result As Integer\nresult = 10 + 5 * 2";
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
    string code3 = "Dim age As Integer\nDim status As String\nage = 25\nIf age >= 18 Then\nstatus = \"Adult\"\nElse\nstatus = \"Minor\"\nEnd If";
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
    string code4 = "Dim i As Integer\nDim sum As Integer\nsum = 0\nFor i = 1 To 5\nsum = sum + i\nNext i";
    auto lexer4 = new Lexer(code4);
    auto tokens4 = lexer4.tokenize();
    auto parser4 = new Parser(tokens4);
    auto program4 = parser4.parse();
    auto interpreter4 = new Interpreter();
    interpreter4.execute(program4);
    writeln("Result: sum = ", interpreter4.getVariable("sum"));
    writeln();

    // Example 5: DO loop
    writeln("Example 5: DO...LOOP");
    string code5 = "Dim counter As Integer\ncounter = 0\nDo While counter < 5\ncounter = counter + 1\nLoop";
    auto lexer5 = new Lexer(code5);
    auto tokens5 = lexer5.tokenize();
    auto parser5 = new Parser(tokens5);
    auto program5 = parser5.parse();
    auto interpreter5 = new Interpreter();
    interpreter5.execute(program5);
    writeln("Result: counter = ", interpreter5.getVariable("counter"));
    writeln();

    // Example 6: Function definition and call
    writeln("Example 6: Function definition");
    string code6 = "Function Add(a As Integer, b As Integer) As Integer\nAdd = a + b\nEnd Function\nDim result As Integer\nresult = Add(10, 20)";
    auto lexer6 = new Lexer(code6);
    auto tokens6 = lexer6.tokenize();
    auto parser6 = new Parser(tokens6);
    auto program6 = parser6.parse();
    auto interpreter6 = new Interpreter();
    interpreter6.execute(program6);
    writeln("Result: result = ", interpreter6.getVariable("result"));
    writeln();

    // Example 7: Sub procedure
    writeln("Example 7: Sub procedure");
    string code7 = "Sub SetValue()\nDim x As Integer\nx = 100\nEnd Sub\nCall SetValue()";
    auto lexer7 = new Lexer(code7);
    auto tokens7 = lexer7.tokenize();
    auto parser7 = new Parser(tokens7);
    auto program7 = parser7.parse();
    writeln("VBA Code:\n", code7);
    writeln("\nParsed AST:");
    writeln(program7.toString());
    auto interpreter7 = new Interpreter();
    interpreter7.execute(program7);
    writeln("\nSub executed successfully");
    writeln();

    // Example 8: String operations
    writeln("Example 8: String concatenation");
    string code8 = "Dim firstName As String\nDim lastName As String\nDim fullName As String\nfirstName = \"John\"\nlastName = \"Doe\"\nfullName = firstName & \" \" & lastName";
    auto lexer8 = new Lexer(code8);
    auto tokens8 = lexer8.tokenize();
    auto parser8 = new Parser(tokens8);
    auto program8 = parser8.parse();
    auto interpreter8 = new Interpreter();
    interpreter8.execute(program8);
    writeln("Result: fullName = ", interpreter8.getVariable("fullName"));
    writeln();

    // Example 9: Boolean logic
    writeln("Example 9: Boolean logic");
    string code9 = "Dim a As Boolean\nDim b As Boolean\nDim result As Boolean\na = True\nb = False\nresult = a And b";
    auto lexer9 = new Lexer(code9);
    auto tokens9 = lexer9.tokenize();
    auto parser9 = new Parser(tokens9);
    auto program9 = parser9.parse();
    auto interpreter9 = new Interpreter();
    interpreter9.execute(program9);
    writeln("Result: result = ", interpreter9.getVariable("result"));
    writeln();

    // Example 10: MsgBox function
    writeln("Example 10: MsgBox function");
    string code10 = "Dim message As String\nmessage = \"Hello, VBA!\"\nMsgBox(message)";
    auto lexer10 = new Lexer(code10);
    auto tokens10 = lexer10.tokenize();
    auto parser10 = new Parser(tokens10);
    auto program10 = parser10.parse();
    writeln("VBA Code:\n", code10);
    writeln("\nExecuting:");
    auto interpreter10 = new Interpreter();
    interpreter10.execute(program10);
    writeln();

    writeln("=== Demo Complete ===");
}
