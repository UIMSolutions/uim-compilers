module uim.compilers.sql.application.services.resultcollector;

import uim.compilers.sql.application.dtos;
import uim.compilers.sql.ports.gateways;

@safe:

/// Keeps all results in memory, used by the HTTP adapters.
final class ResultCollector : IResultWriter {
  private StatementResult[] _results;

  void beginTable(const string[] names, const string[] kinds) {
    StatementResult result;
    result.isTable = true;
    foreach (i, name; names) {
      result.columns ~= ColumnDto(name, kinds[i]);
    }
    _results ~= result;
  }

  void writeRow(Cell[] cells) {
    _results[$ - 1].rows ~= cells;
  }

  void endTable() {
  }

  void writeMessage(string text) {
    StatementResult result;
    result.message = text;
    _results ~= result;
  }

  /// Results in the order of the statements
  StatementResult[] results() {
    return _results;
  }
}

unittest {
  auto collector = new ResultCollector;
  collector.writeMessage("Table t created");
  collector.beginTable(["a"], ["integer"]);
  collector.writeRow([Cell("1")]);
  collector.writeRow([Cell.init]);
  collector.endTable();
  auto results = collector.results;
  assert(results.length == 2 && !results[0].isTable && results[0].message == "Table t created");
  assert(results[1].columns == [ColumnDto("a", "integer")] && results[1].rows[1][0].isNull);
}
