module cobol.demos.cobol_demo;

import std.stdio;
import uim.compilers.cobol;

void main() {
    writeln("=== COBOL Compiler Demo ===\n");
    
    // Example 1: Simple COBOL program
    writeln("Example 1: Simple COBOL Program");
    writeln("--------------------------------");
    string cobolProgram1 = `
        IDENTIFICATION DIVISION.
        PROGRAM-ID. HELLO.
        
        PROCEDURE DIVISION.
            DISPLAY "Hello, COBOL!".
            STOP RUN.
    `;














































































































}    tokenize(simpleCode);        `;            DISPLAY "Testing".        PROCEDURE DIVISION.        PROGRAM-ID. TEST.        IDENTIFICATION DIVISION.    string simpleCode = `    writeln("-----------------------------");    writeln("Example 6: Tokenization Demo");    // Example 6: Tokenization demo        writeln("\n");    compileAndPrint(cobolProgram5);        `;            GOBACK.            DISPLAY RESULT.            COMPUTE RESULT = X + Y.        PROCEDURE DIVISION.                    01 RESULT PIC 9(5).            01 Y PIC 9(3) VALUE 5.            01 X PIC 9(3) VALUE 10.        WORKING-STORAGE SECTION.        DATA DIVISION.                PROGRAM-ID. COMPUTE-DEMO.        IDENTIFICATION DIVISION.    string cobolProgram5 = `    writeln("-----------------------------");    writeln("Example 5: COMPUTE Statement");    // Example 5: Program with COMPUTE statement        writeln("\n");    compileAndPrint(cobolProgram4);        `;            STOP RUN.            DISPLAY PRODUCT.            DISPLAY "Product: ".            DISPLAY SUM.            DISPLAY "Sum: ".            MULTIPLY A BY B GIVING PRODUCT.            ADD A TO B GIVING SUM.        PROCEDURE DIVISION.                    01 PRODUCT PIC 9(5).            01 SUM PIC 9(4).            01 B PIC 9(3) VALUE 5.            01 A PIC 9(3) VALUE 10.        WORKING-STORAGE SECTION.        DATA DIVISION.                PROGRAM-ID. MATH.        IDENTIFICATION DIVISION.    string cobolProgram4 = `    writeln("---------------------------------");    writeln("Example 4: Arithmetic Operations");    // Example 4: Program with arithmetic operations        writeln("\n");    compileAndPrint(cobolProgram3);        `;            STOP RUN.            END-IF.                DISPLAY "NUM2 is greater"            ELSE                DISPLAY "NUM1 is greater"            IF NUM1 > NUM2 THEN        PROCEDURE DIVISION.                    01 NUM2 PIC 9(3) VALUE 50.            01 NUM1 PIC 9(3) VALUE 100.        WORKING-STORAGE SECTION.        DATA DIVISION.                PROGRAM-ID. COMPARE.        IDENTIFICATION DIVISION.    string cobolProgram3 = `    writeln("------------------------------------------");    writeln("Example 3: Program with Conditional Logic");    // Example 3: Program with IF statement        writeln("\n");    compileAndPrint(cobolProgram2);        `;            STOP RUN.            DISPLAY RESULT.            ADD NUM1 TO NUM2 GIVING RESULT.        PROCEDURE DIVISION.                    01 RESULT PIC 9(4).            01 NUM2 PIC 9(3) VALUE 50.            01 NUM1 PIC 9(3) VALUE 100.        WORKING-STORAGE SECTION.        DATA DIVISION.                PROGRAM-ID. CALCULATOR.        IDENTIFICATION DIVISION.    string cobolProgram2 = `    writeln("----------------------------------");    writeln("Example 2: Program with Variables");    // Example 2: Program with variables        writeln("\n");    
    compileAndPrint(cobolProgram1);