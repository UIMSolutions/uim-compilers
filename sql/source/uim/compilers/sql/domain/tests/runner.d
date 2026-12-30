module uim.compilers.sql.domain.tests.runner;

version (unittest):

import std.algorithm : map;
import std.array : join;
import std.conv : to;
import std.datetime : DateTime, SysTime, UTC;
import std.typecons : Nullable;
import uim.compilers.sql.domain;

@safe:

/// Run a script. Returns one line per row with `|` between the cells and `~` for NULL. Messages are left out.
string run(string source, ExecutionLimits limits = ExecutionLimits.init) {
  auto compilation = compileSql(source);
  assert(compilation.succeeded, errorsOf(source));

  string output;
  EngineHost host;
  host.writeRow = (Nullable!string[] cells) {
    output ~= cells.map!(cell => cell.isNull ? "~" : cell.get).join("|") ~ "\n";
  };
  host.now = () => SysTime(DateTime(2026, 1, 31, 12, 30, 15), UTC());
  new Engine(compilation.script, limits, host).run();
  return output;
}

/// Run one query without tables, returns its rows.
string query(string expressions) {
  const result = run("SELECT " ~ expressions);
  return result.length ? result[0 .. $ - 1] : result;
}

/// All diagnostics of a script, one per line.
string errorsOf(string source) {
  return compileSql(source).diagnostics.map!(d => d.toString).join("\n");
}

/// Execution plans of the last statement
string planOf(string source) {
  auto compilation = compileSql(source);
  assert(compilation.succeeded, errorsOf(source));
  return explain(Script(compilation.script.statements[$ - 1 .. $]));
}

/// Compare and show both sides on failure.
void check(string actual, string expected, size_t line = __LINE__) {
  assert(actual == expected, "line " ~ line.to!string ~ "\nexpected: " ~ [expected].to!string
      ~ "\nactual:   " ~ [actual].to!string);
}

/// Tables that several tests use
enum shop = "
CREATE TABLE customers (id INT PRIMARY KEY, name VARCHAR(20) NOT NULL, city TEXT);
CREATE TABLE orders (id INT PRIMARY KEY, customer_id INT REFERENCES customers, amount DECIMAL(8, 2), placed DATE);
INSERT INTO customers VALUES (1, 'Ann', 'Rome'), (2, 'Bob', 'Oslo'), (3, 'Cid', NULL), (4, 'Dee', 'Rome');
INSERT INTO orders VALUES (10, 1, 20, '2026-01-05'), (11, 1, 5.50, '2026-01-07'), (12, 2, 100, '2026-02-01'),
  (13, NULL, 1, '2026-02-02');
";
