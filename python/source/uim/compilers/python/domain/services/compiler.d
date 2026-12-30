module uim.compilers.python.domain.services.compiler;

import std.array : replace;
import std.string : startsWith;
import uim.compilers.python.domain.services.analyzer;
import uim.compilers.python.domain.services.codegenerator;
import uim.compilers.python.domain.services.lexer;
import uim.compilers.python.domain.services.parser;
import uim.compilers.python.domain.types;

@safe:

/// Result of a compilation. `bytecode` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Bytecode bytecode;
}

/// Compile Python source text, which has to be valid UTF-8.
Compilation compilePython(string source) {
  if (source.startsWith("\uFEFF")) {
    source = source["\uFEFF".length .. $];
  }
  source = source.replace("\r\n", "\n");

  auto diagnostics = new DiagnosticBag;
  auto tokens = Lexer(source, diagnostics).tokenize();
  auto tree = Parser(tokens, diagnostics).parse();

  // Analyzing an incomplete tree would only report follow-up errors.
  if (!diagnostics.hasErrors) {
    Analyzer(tree, diagnostics).analyze();
  }

  Compilation result;
  result.succeeded = !diagnostics.hasErrors;
  if (result.succeeded) {
    result.bytecode = CodeGenerator(tree).generate();
  }
  result.diagnostics = diagnostics.items;
  return result;
}
