module uim.compilers.python.domain.types.position;

/// One-based location in the source text.
struct Position {
  uint line;
  uint column;
}
