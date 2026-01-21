# SQL Compiler Library for D

A comprehensive SQL compiler library written in D (Dlang) featuring a lexer and parser for SQL statements.

## Features

- **Lexer**: Complete tokenization of SQL statements with support for:
  - Keywords (SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, etc.)
  - Operators (+, -, *, /, =, !=, <, >, <=, >=, etc.)
  - Literals (numbers, strings)
  - Identifiers (table names, column names)
  - Comments (single-line `--` and multi-line `/* */`)
  
- **Parser**: Full parsing support for common SQL statements:
  - SELECT (with WHERE, GROUP BY, HAVING, ORDER BY, LIMIT, OFFSET, DISTINCT)
  - INSERT INTO ... VALUES
  - UPDATE ... SET ... WHERE
  - DELETE FROM ... WHERE
  - CREATE TABLE with column definitions and constraints
  - DROP TABLE

- **AST (Abstract Syntax Tree)**: Complete AST node definitions for representing parsed SQL statements

## Project Structure

```
compiler/
├── dub.json                          # DUB package configuration
├── source/
│   └── sqlcompiler/
│       ├── package.d                 # Main module export
│       ├── token.d                   # Token definitions
│       ├── lexer.d                   # Lexer implementation
│       ├── ast.d                     # AST node definitions
│       └── parser.d                  # Parser implementation
├── examples/
│   └── demo.d                        # Example usage
└── README.md                         # This file
```

## Installation

This is a DUB package. Add it to your project's dependencies in `dub.json`:

```json
{
    "dependencies": {
        "sql-compiler": "~>1.0.0"
    }
}
```

Or use it locally by placing it in your project directory.

## Usage

### Basic Example

```d
import std.stdio;
import sqlcompiler;

void main() {
    // Create a lexer with SQL input
    string sql = "SELECT id, name FROM users WHERE age > 18";
    auto lexer = new Lexer(sql);
    
    // Tokenize the input
    auto tokens = lexer.tokenize();
    
    // Create a parser with the tokens
    auto parser = new Parser(tokens);
    
    // Parse the SQL statement
    auto statements = parser.parse();
    
    // Print the parsed AST
    foreach (stmt; statements) {
        writeln(stmt.toString());
    }
}
```

### Running the Demo

```bash
cd compiler
dub run --single examples/demo.d
```

## Supported SQL Statements

### SELECT
```sql
SELECT column1, column2 FROM table_name WHERE condition;
SELECT DISTINCT column1 FROM table_name ORDER BY column1 LIMIT 10;
SELECT * FROM table1, table2 WHERE table1.id = table2.id GROUP BY column1;
```

### INSERT
```sql
INSERT INTO table_name (column1, column2) VALUES (value1, value2);
INSERT INTO table_name VALUES (value1, value2, value3);
```

### UPDATE
```sql
UPDATE table_name SET column1 = value1, column2 = value2 WHERE condition;
```

### DELETE
```sql
DELETE FROM table_name WHERE condition;
```

### CREATE TABLE
```sql
CREATE TABLE table_name (
    id INT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    age INT,
    email VARCHAR(255) UNIQUE
);
```

### DROP TABLE
```sql
DROP TABLE table_name;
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
    Statement[] parse();         // Parse all statements
}
```

### AST Nodes

- `Statement` - Base class for all statements
  - `SelectStatement`
  - `InsertStatement`
  - `UpdateStatement`
  - `DeleteStatement`
  - `CreateTableStatement`
  - `DropTableStatement`

- `Expression` - Base class for expressions
  - `LiteralExpression`
  - `ColumnExpression`
  - `BinaryExpression`
  - `UnaryExpression`
  - `FunctionCallExpression`

## Building

```bash
dub build
```

## Testing

Run the example demo:

```bash
dub run --single examples/demo.d
```

## License

MIT

## Contributing

Contributions are welcome! Please feel free to submit pull requests or open issues.

## Future Enhancements

- Support for more SQL features (UNION, subqueries, CTEs)
- SQL code generation from AST
- Query optimization passes
- Type checking and semantic analysis
- Support for more database-specific syntax (PostgreSQL, MySQL, etc.)
