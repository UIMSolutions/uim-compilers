module uim.compilers.fortran.domain.services.compiler;

import uim.compilers.fortran.domain.services.analyzer;
import uim.compilers.fortran.domain.services.codegenerator;
import uim.compilers.fortran.domain.services.lexer;
import uim.compilers.fortran.domain.services.parser;
import uim.compilers.fortran.domain.types;

@safe:

/// Result of a compilation. `bytecode` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Bytecode bytecode;
}

/// Compile Fortran source text, which has to be valid UTF-8.
Compilation compileFortran(string source) {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(source, diagnostics).tokenize();
  auto tree = Parser(tokens, diagnostics).parse();

  // Analyzing an incomplete tree would only report follow-up errors.
  Analysis analysis;
  if (!diagnostics.hasErrors) {
    analysis = Analyzer(tree, diagnostics).analyze();
  }

  Compilation result;
  result.succeeded = !diagnostics.hasErrors;
  if (result.succeeded) {
    result.bytecode = CodeGenerator(tree, analysis).generate();
  }
  result.diagnostics = diagnostics.items;
  return result;
}
