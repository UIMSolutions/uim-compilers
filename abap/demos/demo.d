/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module abap.demos.demo;

import uim.compilers.abap;

void main() {
    writeln("=== ABAP Compiler Library Demo ===\n");
    
    // Example 1: DATA declaration
    writeln("Example 1: DATA declaration");
    string code1 = "DATA lv_count TYPE INTEGER VALUE 10.";
    
    auto lexer1 = new Lexer(code1);
    auto tokens1 = lexer1.tokenize();
    
    writeln("ABAP Code: ", code1);
    writeln("Tokens:");
    foreach (token; tokens1) {
        if (token.type != TokenType.EOF) {
            writeln("  ", token);
        }
    }
    
    auto parser1 = new Parser(tokens1);
    auto program1 = parser1.parse();
    
    writeln("\nParsed AST:");
    writeln("  ", program1.toString());
    writeln();
    
    // Example 2: WRITE statement
    writeln("Example 2: WRITE statement");
    string code2 = "WRITE 'Hello, ABAP!'.";
    
    auto lexer2 = new Lexer(code2);
    auto tokens2 = lexer2.tokenize();
    
    writeln("ABAP Code: ", code2);
    
    auto parser2 = new Parser(tokens2);
    auto program2 = parser2.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program2.toString());
    writeln();
    
    // Example 3: IF statement
    writeln("Example 3: IF statement");
    string code3 = "IF lv_count GT 5.\n  WRITE 'Count is greater than 5'.\nENDIF.";
    
    auto lexer3 = new Lexer(code3);
    auto tokens3 = lexer3.tokenize();
    
    writeln("ABAP Code: ", code3);
    
    auto parser3 = new Parser(tokens3);
    auto program3 = parser3.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program3.toString());
    writeln();
    
    // Example 4: LOOP statement
    writeln("Example 4: LOOP statement");
    string code4 = "LOOP AT lt_data.\n  WRITE lv_line.\nENDLOOP.";
    
    auto lexer4 = new Lexer(code4);
    auto tokens4 = lexer4.tokenize();
    
    writeln("ABAP Code: ", code4);
    
    auto parser4 = new Parser(tokens4);
    auto program4 = parser4.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program4.toString());
    writeln();
    
    // Example 5: DO statement
    writeln("Example 5: DO statement");
    string code5 = "DO 5.\n  WRITE 'Iteration'.\nENDDO.";
    
    auto lexer5 = new Lexer(code5);
    auto tokens5 = lexer5.tokenize();
    
    writeln("ABAP Code: ", code5);
    
    auto parser5 = new Parser(tokens5);
    auto program5 = parser5.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program5.toString());
    writeln();
    
    // Example 6: SELECT statement
    writeln("Example 6: SELECT statement");
    string code6 = "SELECT * FROM users INTO lv_user WHERE age GT 18.";
    
    auto lexer6 = new Lexer(code6);
    auto tokens6 = lexer6.tokenize();
    
    writeln("ABAP Code: ", code6);
    
    auto parser6 = new Parser(tokens6);
    auto program6 = parser6.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program6.toString());
    writeln();
    
    // Example 7: PERFORM statement
    writeln("Example 7: PERFORM statement");
    string code7 = "PERFORM calculate_sum USING 10 20.";
    
    auto lexer7 = new Lexer(code7);
    auto tokens7 = lexer7.tokenize();
    
    writeln("ABAP Code: ", code7);
    
    auto parser7 = new Parser(tokens7);
    auto program7 = parser7.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program7.toString());
    writeln();
    
    // Example 8: REPORT statement
    writeln("Example 8: REPORT statement");
    string code8 = "REPORT ztest_report.";
    
    auto lexer8 = new Lexer(code8);
    auto tokens8 = lexer8.tokenize();
    
    writeln("ABAP Code: ", code8);
    
    auto parser8 = new Parser(tokens8);
    auto program8 = parser8.parse();
    
    writeln("Parsed AST:");
    writeln("  ", program8.toString());
    writeln();
    
    writeln("=== Demo Complete ===");
}
