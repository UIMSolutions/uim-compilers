module uim.compilers.java.domain.tests.library;

version (unittest):

import std.algorithm : map;
import std.array : join;
import uim.compilers.java.domain.services;
import uim.compilers.java.domain.types;

@safe:

/// Programs only analyze the parts of the library that they use, so do it for everything once.
unittest {
  auto diagnostics = new DiagnosticBag;
  auto tree = Parser(Lexer("class Empty {}", diagnostics).tokenize(), diagnostics).parse();
  auto table = new ClassTable(tree, diagnostics);
  auto analyzer = new Analyzer(tree, table, diagnostics);
  analyzer.analyzeLibrary(libraryClassNames);
  const messages = diagnostics.items.map!(item => item.toString).join("\n");
  assert(!diagnostics.hasErrors, messages);
}
