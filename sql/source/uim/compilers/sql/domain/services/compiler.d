module uim.compilers.sql.domain.services.compiler;

import std.string : startsWith;
import uim.compilers.sql.domain.services.lexer;
import uim.compilers.sql.domain.services.parser;
import uim.compilers.sql.domain.services.statementbinder;
import uim.compilers.sql.domain.services.statements;
import uim.compilers.sql.domain.types;

@safe:

/// Checked and planned statements
struct Script {
  StatementPlan[] statements;
}

/// Result of a compilation. `script` is only usable if `succeeded` is set.
struct Compilation {
  bool succeeded;
  Diagnostic[] diagnostics;
  Script script;
}

/// Parse a script without checking its names. Errors are added to the diagnostics.
Statement[] parseSql(string source, DiagnosticBag diagnostics) {
  if (source.startsWith("\uFEFF")) {
    source = source["\uFEFF".length .. $];
  }
  return Parser(Lexer(source, diagnostics).tokenize(), diagnostics).parse();
}

/// Compile a script, which has to be valid UTF-8.
Compilation compileSql(string source) {
  auto diagnostics = new DiagnosticBag;
  auto statements = parseSql(source, diagnostics);

  Compilation result;
  // Checking an incomplete script would only report follow-up errors.
  if (!diagnostics.hasErrors) {
    result.script = Script(new StatementBinder(diagnostics).bindScript(statements));
  }
  result.succeeded = !diagnostics.hasErrors;
  result.diagnostics = diagnostics.items;
  return result;
}
