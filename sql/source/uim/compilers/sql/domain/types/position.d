module uim.compilers.sql.domain.types.position;

/// One-based location in the source text.
struct Position {
  uint line;
  uint column;
}
