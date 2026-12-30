module uim.compilers.python.domain.enumerations.executionstatus;

/// Outcome of running a program.
enum ExecutionStatus {
  completed,     /// Reached the last statement
  stopped,       /// Left early with exit()
  compileError,  /// Never started, see the diagnostics
  runtimeError,  /// Aborted by an uncaught exception
  limitExceeded  /// Aborted by a sandbox limit
}
