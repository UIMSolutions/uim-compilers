module sql.demos.demo;

import std.stdio;
import sqlcompiler;

void main() {
    writeln("=== SQL Compiler Library Demo ===\n");
    
    // Example 1: Simple SELECT query
    writeln("Example 1: Simple SELECT");
    {
        string sql = "SELECT id, name, email FROM users WHERE age > 18";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        writeln("Tokens:");
        foreach (token; tokens) {
            if (token.type != TokenType.EOF) {
                writeln("  ", token);
            }
        }
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("\nParsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 2: INSERT statement
    writeln("Example 2: INSERT statement");
    {
        string sql = "INSERT INTO users (name, email, age) VALUES ('John Doe', 'john@example.com', 25)";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 3: CREATE TABLE statement
    writeln("Example 3: CREATE TABLE statement");
    {
        string sql = "CREATE TABLE products (id INT PRIMARY KEY, name VARCHAR(100) NOT NULL, price DECIMAL, in_stock BOOLEAN DEFAULT 1)";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 4: UPDATE statement
    writeln("Example 4: UPDATE statement");
    {
        string sql = "UPDATE products SET price = 99.99, in_stock = 0 WHERE id = 5";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 5: DELETE statement
    writeln("Example 5: DELETE statement");
    {
        string sql = "DELETE FROM users WHERE age < 13";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 6: Complex SELECT with GROUP BY and ORDER BY
    writeln("Example 6: Complex SELECT");
    {
        string sql = "SELECT DISTINCT name, COUNT(id) FROM users WHERE age > 18 GROUP BY name ORDER BY name LIMIT 10";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    // Example 7: DROP TABLE
    writeln("Example 7: DROP TABLE");
    {
        string sql = "DROP TABLE old_data";
        
        auto lexer = new Lexer(sql);
        auto tokens = lexer.tokenize();
        
        writeln("SQL: ", sql);
        
        auto parser = new Parser(tokens);
        auto statements = parser.parse();
        
        writeln("Parsed AST:");
        foreach (stmt; statements) {
            writeln("  ", stmt.toString());
        }
        writeln();
    }
    
    writeln("=== Demo Complete ===");
}
