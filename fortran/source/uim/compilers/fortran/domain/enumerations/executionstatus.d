module uim.compilers.fortran.domain.enumerations.executionstatus;

/// Outcome of running a program.
enum ExecutionStatus {
  completed,     /// Reached the end of the main program
  stopped,       /// Reached STOP
  compileError,  /// Never started, see the diagnostics
  runtimeError,  /// Aborted by an error such as division by zero
  limitExceeded  /// Aborted by a sandbox limit
}
