module uim.compilers.basic.domain.services.compiler;

import uim.compilers.basic.domain.services.analyzer;
import uim.compilers.basic.domain.services.codegenerator;
import uim.compilers.basic.domain.services.lexer;
import uim.compilers.basic.domain.services.parser;
import uim.compilers.basic.domain.types;

@safe:

/// Result of a compilation. `bytecode` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Bytecode bytecode;
}

/// Compile BASIC source text, which has to be valid UTF-8.
Compilation compileBasic(string source) {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(source, diagnostics).tokenize();
  auto tree = Parser(tokens, diagnostics).parse();

  // Analyzing an incomplete tree would only report follow-up errors.
  Procedure[] procedures;
  if (!diagnostics.hasErrors) {
    procedures = Analyzer(tree, diagnostics).analyze();
  }

  Compilation result;
  result.succeeded = !diagnostics.hasErrors;
  if (result.succeeded) {
    result.bytecode = CodeGenerator(tree, procedures).generate();
  }
  result.diagnostics = diagnostics.items;
  return result;
}
