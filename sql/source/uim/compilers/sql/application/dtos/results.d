module uim.compilers.sql.application.dtos.results;

import std.typecons : Nullable;

/// Compiler message, ready for serialization.
struct DiagnosticDto {
  string severity;
  uint line;
  uint column;
  string message;
}

/// Outcome of a compilation.
struct CompileResult {
  bool succeeded;
  DiagnosticDto[] diagnostics;
  string listing; /// Execution plans
}

/// Column of a result table.
struct ColumnDto {
  string name;
  string type;
}

/// Outcome of one statement: a table or a message.
struct StatementResult {
  bool isTable;
  string message;
  ColumnDto[] columns;
  Nullable!string[][] rows; /// Values as text, null for NULL
}

/// Outcome of a script run.
struct RunResult {
  string status;      /// Name of an ExecutionStatus
  StatementResult[] results; /// Filled by callers that collect the results
  string error;       /// Runtime error message, empty on success
  uint errorLine;
  DiagnosticDto[] diagnostics;
  ulong steps;
  double milliseconds = 0;
}
