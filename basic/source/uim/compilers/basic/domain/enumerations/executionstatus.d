module uim.compilers.basic.domain.enumerations.executionstatus;

/// Outcome of running a program.
enum ExecutionStatus {
  completed,     /// Reached END or the last statement
  stopped,       /// Reached STOP
  compileError,  /// Never started, see the diagnostics
  runtimeError,  /// Aborted by a BASIC error such as division by zero
  limitExceeded  /// Aborted by a sandbox limit
}
