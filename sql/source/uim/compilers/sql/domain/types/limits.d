module uim.compilers.sql.domain.types.limits;

/// Sandbox limits of one script run.
struct ExecutionLimits {
  ulong maxSteps = 50_000_000;       /// Visited rows and evaluated operations
  size_t maxOutputBytes = 1_048_576; /// Text of all results
  size_t maxCells = 2_000_000;       /// Stored and buffered values in units of 32 bytes
  size_t maxTextBytes = 1_048_576;   /// Length of a single text
}
