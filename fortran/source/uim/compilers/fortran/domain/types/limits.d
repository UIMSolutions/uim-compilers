module uim.compilers.fortran.domain.types.limits;

/// Sandbox limits of one program run.
struct ExecutionLimits {
  ulong maxSteps = 50_000_000;            /// Executed instructions, operations on arrays and long strings count more
  size_t maxOutputBytes = 1_048_576;      /// Printed text
  size_t maxCells = 2_000_000;            /// Live array elements and local variables
  size_t maxTextBytes = 65_535;           /// Length of a single string
  size_t maxTextTotal = 256 * 1_048_576;  /// Bytes of all strings created during the run
  uint maxCallDepth = 1_000;              /// Nested procedure calls
}
