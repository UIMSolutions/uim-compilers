module uim.compilers.python.application.services.diagnosticmapper;

import std.conv : to;
import uim.compilers.python.application.dtos;
import uim.compilers.python.domain.types;

@safe:

/// Convert compiler messages into their transport format.
DiagnosticDto[] toDtos(Diagnostic[] diagnostics) {
  DiagnosticDto[] result;
  foreach (item; diagnostics) {
    result ~= DiagnosticDto(item.severity.to!string, item.position.line, item.position.column, item.message);
  }
  return result;
}
