module uim.compilers.sql.domain.enumerations.executionstatus;

/// Outcome of running a script.
enum ExecutionStatus {
  completed,     /// Reached the last statement
  compileError,  /// Never started, see the diagnostics
  runtimeError,  /// Aborted by a failed statement
  limitExceeded  /// Aborted by a sandbox limit
}
