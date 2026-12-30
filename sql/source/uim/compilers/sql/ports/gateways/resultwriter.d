module uim.compilers.sql.ports.gateways.resultwriter;

import std.typecons : Nullable;

@safe:

/// Text of a value, null for NULL
alias Cell = Nullable!string;

/// Driven port: receives the results of a running script.
interface IResultWriter {
  /// Start a table. The kinds are names such as `integer` or `text`.
  void beginTable(const string[] names, const string[] kinds);

  /// Every row has one cell for each column.
  void writeRow(Cell[] cells);

  void endTable();

  /// Outcome of a statement without a table, such as `3 rows inserted`
  void writeMessage(string text);
}
