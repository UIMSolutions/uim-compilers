module uim.compilers.java.domain.services.compiler;

import std.array : replace;
import std.string : startsWith;
import uim.compilers.java.domain.services.analyzer;
import uim.compilers.java.domain.services.classtable;
import uim.compilers.java.domain.services.codegenerator;
import uim.compilers.java.domain.services.dlibrary;
import uim.compilers.java.domain.services.lexer;
import uim.compilers.java.domain.services.parser;
import uim.compilers.java.domain.types;

@safe:

/// Result of a compilation. `bytecode` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Bytecode bytecode;
}

/// Compile Java source text, which has to be valid UTF-8. The program can use the classes of the D library.
Compilation compileJava(string source, DLibrary library = null) {
  if (source.startsWith("\uFEFF")) {
    source = source["\uFEFF".length .. $];
  }
  source = source.replace("\r\n", "\n");

  Compilation result;
  auto diagnostics = new DiagnosticBag;
  try {
    auto tokens = Lexer(source, diagnostics).tokenize();
    auto tree = Parser(tokens, diagnostics).parse();
    // Analyzing an incomplete tree would only report follow-up errors
    if (!diagnostics.hasErrors) {
      auto table = new ClassTable(tree, diagnostics, library);
      auto program = new Analyzer(tree, table, diagnostics).analyze();
      result.succeeded = !diagnostics.hasErrors;
      if (result.succeeded) {
        result.bytecode = CodeGenerator(program, table).generate();
      }
    }
  } catch (TooManyErrorsException) {
    // The diagnostics tell enough
  }
  result.diagnostics = diagnostics.items;
  return result;
}
