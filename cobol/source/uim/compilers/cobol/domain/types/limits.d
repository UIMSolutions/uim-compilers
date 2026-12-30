module uim.compilers.cobol.domain.types.limits;

/// Sandbox limits of one program run.
struct ExecutionLimits {
  ulong maxSteps = 50_000_000;      /// Executed instructions, operations on long texts count more
  size_t maxOutputBytes = 1_048_576; /// Displayed text
  size_t maxCells = 2_000_000;      /// Characters in the storage of all programs
  size_t maxTextLength = 1_000_000; /// Characters of a temporary text, such as a function result
  uint maxCallDepth = 1_000;        /// Nested PERFORM and CALL statements
}
