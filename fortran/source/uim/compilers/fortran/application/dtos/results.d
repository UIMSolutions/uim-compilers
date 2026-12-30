module uim.compilers.fortran.application.dtos.results;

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
  string listing; /// Disassembled bytecode
}

/// Outcome of a program run.
struct RunResult {
  string status;      /// Name of an ExecutionStatus
  string output;      /// Filled by callers that collect the output
  string error;       /// Runtime error message, empty on success
  uint errorLine;
  DiagnosticDto[] diagnostics;
  ulong steps;
  double milliseconds = 0;
}
