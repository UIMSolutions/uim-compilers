module uim.compilers.basic.domain.types.position;

/// One-based location in the source text.
struct Position {
  uint line;
  uint column;
}
