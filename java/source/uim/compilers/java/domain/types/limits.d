module uim.compilers.java.domain.types.limits;

/// Sandbox limits of one program run.
struct ExecutionLimits {
  ulong maxSteps = 200_000_000;      /// Executed instructions, operations on large values count more
  size_t maxOutputBytes = 1_048_576; /// Printed text
  size_t maxCells = 4_000_000;       /// Live memory in units of one value (16 bytes)
  size_t maxTextLength = 1_048_576;  /// UTF-16 units of a single string
  uint maxCallDepth = 9_000;         /// Nested method calls
}
