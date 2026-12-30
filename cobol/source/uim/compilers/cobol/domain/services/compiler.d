module uim.compilers.cobol.domain.services.compiler;

import uim.compilers.cobol.domain.services.codegenerator;
import uim.compilers.cobol.domain.services.layouter;
import uim.compilers.cobol.domain.services.lexer;
import uim.compilers.cobol.domain.services.parser;
import uim.compilers.cobol.domain.types;

@safe:

/// Result of a compilation. `bytecode` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Bytecode bytecode;
}

/**
 * Compile COBOL source text, which has to be valid UTF-8.
 *
 * Params: externals = D functions that the program may call
 */
Compilation compileCobol(string source, ExternalFunction[] externals = null) {
  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(source, diagnostics).tokenize();
  ProgramUnit[] units;
  if (!diagnostics.hasErrors) {
    units = Parser(tokens, diagnostics, externals).parse();
  }

  Compilation result;
  // Checking an incomplete tree would only report follow-up errors.
  if (!diagnostics.hasErrors) {
    result.bytecode = CodeGenerator(units, diagnostics, externals).generate();
  }
  result.succeeded = !diagnostics.hasErrors;
  if (!result.succeeded) {
    result.bytecode = Bytecode.init;
  }
  result.diagnostics = diagnostics.items;
  return result;
}
