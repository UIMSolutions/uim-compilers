module uim.compilers.sql.domain.services.explainer;

import std.conv : to;
import uim.compilers.sql.domain.services.compiler;
import uim.compilers.sql.domain.services.plans;

@safe:

/// Readable execution plans of all statements
string explain(Script script) {
  PlanWriter writer;
  foreach (statement; script.statements) {
    writer.line("line " ~ statement.line.to!string);
    writer.nested(() => statement.describe(writer));
  }
  return writer.text;
}
