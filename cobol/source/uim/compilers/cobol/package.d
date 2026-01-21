module uim.compilers.cobol;

public {
    import uim.compilers;

    import uim.compilers.cobol.token;
    import uim.compilers.cobol.lexer;
    import uim.compilers.cobol.ast;
    import uim.compilers.cobol.parser;
}

/**
 * Compile COBOL source code and return the AST
 */
ProgramNode compile(string source) {
    // Lexical analysis
    auto lexer = new Lexer(source);
    Token[] tokens = lexer.tokenize();
    
    // Syntax analysis
    auto parser = new Parser(tokens);
    ProgramNode ast = parser.parse();
    
    return ast;
}

/**
 * Compile COBOL source code and print the result
 */
void compileAndPrint(string source) {
    try {
        ProgramNode ast = compile(source);
        
        if (ast !is null) {
            writeln("=== COBOL Compilation Successful ===");
            writeln(ast.toString());
        } else {
            writeln("=== COBOL Compilation Failed ===");
            writeln("No program found in source");
        }
    } catch (Exception e) {
        writeln("=== COBOL Compilation Error ===");
        writeln(e.msg);
    }
}

/**
 * Tokenize COBOL source code and print tokens
 */
void tokenize(string source) {
    auto lexer = new Lexer(source);
    Token[] tokens = lexer.tokenize();
    
    writeln("=== COBOL Tokens ===");
    foreach (token; tokens) {
        writeln(token.toString());
    }
}
