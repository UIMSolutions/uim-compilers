module uim.compilers.python.domain.types.limits;

/// Sandbox limits of one program run.
struct ExecutionLimits {
  ulong maxSteps = 50_000_000;       /// Executed instructions, operations on large values count more
  size_t maxOutputBytes = 1_048_576; /// Printed text
  size_t maxCells = 2_000_000;       /// Live memory in units of one value (24 bytes)
  size_t maxTextBytes = 1_048_576;   /// Length of a single string
  uint maxCallDepth = 1_000;         /// Nested function calls
}
