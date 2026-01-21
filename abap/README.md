# ABAP Compiler written in D

A comprehensive ABAP (Advanced Business Application Programming) compiler library written in D (Dlang) featuring a lexer and parser for ABAP code.

## Features

- **Lexer**: Complete tokenization of ABAP statements with support for:

  - Keywords (DATA, TYPES, IF, LOOP, SELECT, FORM, CLASS, etc.)
  - Data types (STRING, INTEGER, CHAR, DATE, etc.)
  - Operators (=, <>, +, -, *, /, EQ, NE, LT, GT, etc.)
  - Literals (numbers, strings)
  - Identifiers and field symbols (<field_name>)
  - Comments (lines starting with * or ")
- **Parser**: Full parsing support for common ABAP statements:

  - DATA declarations with TYPE and VALUE clauses
  - Control structures (IF/ENDIF, LOOP/ENDLOOP, DO/ENDDO, WHILE/ENDWHILE)
  - Database operations (SELECT, INSERT, UPDATE, DELETE)
  - Subroutines (FORM/ENDFORM, PERFORM)
  - Object-oriented programming (CLASS DEFINITION/IMPLEMENTATION)
  - I/O operations (WRITE, READ)
  - Data movement (MOVE)
- **AST (Abstract Syntax Tree)**: Complete AST node definitions for representing parsed ABAP statements

## Installation

This is part of the compiler library DUB package. The ABAP compiler modules are included alongside the SQL compiler.

## Usage

### Basic Example

```d
import std.stdio;
import abapcompiler;

void main() {
    // Create a lexer with ABAP code
    string code = "DATA lv_count TYPE INTEGER VALUE 10.";
    auto lexer = new Lexer(code);
  
    // Tokenize the input
    auto tokens = lexer.tokenize();
  
    // Create a parser with the tokens
    auto parser = new Parser(tokens);
  
    // Parse the ABAP code
    auto program = parser.parse();
  
    // Print the parsed AST
    writeln(program.toString());
}
```

### Running the Demo

```bash
cd compiler
dub run --config=abap-demo
```

## Supported ABAP Statements

### DATA Declaration

```abap
DATA lv_name TYPE STRING VALUE 'John'.
DATA lv_count TYPE INTEGER.
DATA lv_price TYPE PACKED(10,2) VALUE 99.99.
```

### Control Structures

```abap
IF lv_count GT 5.
  WRITE 'Count is greater than 5'.
ELSE.
  WRITE 'Count is 5 or less'.
ENDIF.

LOOP AT lt_data.
  WRITE sy-tabix.
ENDLOOP.

DO 10.
  WRITE 'Iteration'.
ENDDO.

WHILE lv_count LT 100.
  lv_count = lv_count + 1.
ENDWHILE.
```

### Database Operations

```abap
SELECT * FROM users INTO lv_user WHERE age GT 18.

SELECT name email FROM customers INTO (lv_name, lv_email) WHERE id EQ 100.
```

### Subroutines

```abap
FORM calculate_sum USING p_a p_b.
  DATA lv_result TYPE INTEGER.
  lv_result = p_a + p_b.
  WRITE lv_result.
ENDFORM.

PERFORM calculate_sum USING 10 20.
```

### Object-Oriented Programming

```abap
CLASS lcl_calculator DEFINITION.
  PUBLIC SECTION.
    METHODS add.
    METHODS subtract.
  PRIVATE SECTION.
    METHODS validate.
ENDCLASS.

CLASS lcl_calculator IMPLEMENTATION.
  METHOD add.
    " Implementation
  ENDMETHOD.
ENDCLASS.
```

### I/O Operations

```abap
WRITE 'Hello, ABAP!'.
WRITE lv_variable.
MOVE 'Value' TO lv_target.
```

## API Reference

### Lexer

```d
class Lexer {
    this(string input);
    Token nextToken();        // Get the next token
    Token[] tokenize();       // Tokenize entire input
}
```

### Parser

```d
class Parser {
    this(Token[] tokens);
    Statement parseStatement();  // Parse a single statement
    Program parse();             // Parse complete program
}
```

### AST Nodes

- **Statements**

  - `DataStatement` - Variable declarations
  - `WriteStatement` - Output statements
  - `MoveStatement` - Data movement
  - `IfStatement` - Conditional logic
  - `LoopStatement` - Loop constructs
  - `DoStatement` - DO loops
  - `WhileStatement` - WHILE loops
  - `SelectStatement` - Database queries
  - `PerformStatement` - Subroutine calls
  - `FormStatement` - Subroutine definitions
  - `ClassStatement` - Class definitions
  - `MethodStatement` - Method definitions
  - `ReportStatement` - Report declarations
- **Expressions**

  - `LiteralExpression` - Literal values
  - `VariableExpression` - Variable references
  - `FieldSymbolExpression` - Field symbol references
  - `BinaryExpression` - Binary operations
  - `UnaryExpression` - Unary operations

## ABAP Language Features

### Keywords Supported

- **Declaration**: DATA, TYPES, CONSTANTS, STATICS, FIELD-SYMBOLS, PARAMETERS
- **Control**: IF, ELSEIF, ELSE, ENDIF, CASE, WHEN, ENDCASE, DO, ENDDO, WHILE, ENDWHILE, LOOP, ENDLOOP
- **Database**: SELECT, FROM, WHERE, INTO, INSERT, UPDATE, DELETE, MODIFY
- **Subroutines**: PERFORM, FORM, ENDFORM, USING, CHANGING, RETURNING
- **OOP**: CLASS, ENDCLASS, PUBLIC, PRIVATE, PROTECTED, SECTION, DEFINITION, IMPLEMENTATION, METHODS
- **Logical**: AND, OR, NOT, EQ, NE, LT, LE, GT, GE
- **I/O**: WRITE, READ, OPEN, CLOSE

### Data Types Supported

- STRING, INTEGER, CHAR, PACKED, FLOAT, DATE, TIME
- Custom types via TYPE clause

### Comments

- Line comments starting with `"` (double quote)
- Line comments starting with `*` (asterisk) at the beginning of a line

## Building

```bash
dub build
```

## Testing

Run the ABAP demo:

```bash
dub run --config=abap-demo
```

## License

MIT

## Future Enhancements

- Support for more ABAP features:
  - CASE statements
  - Internal tables (APPEND, INSERT, DELETE)
  - Field symbols and data references
  - Exception handling (TRY/CATCH)
  - Modern ABAP syntax (inline declarations, constructor expressions)
  - ABAP SQL enhancements
  - CDS views
- Semantic analysis and type checking
- Code generation and optimization
- Integration with ABAP Development Tools (ADT)
