module uim.compilers.sql.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

private enum endless = "WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT 1 FROM t) SELECT COUNT(*) FROM t";

private void exceeds(string source, string message) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  auto error = collectException!LimitExceededException(run(source, limits));
  assert(error !is null, source);
  assert(error.msg.canFind(message), source ~ ": " ~ error.msg);
}

unittest {
  enum numbers = "WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM t WHERE n < 1000) SELECT ";
  exceeds(endless, "too much memory");
  exceeds(numbers ~ "COUNT(*) FROM t a, t b, t c", "too many steps");
  exceeds("SELECT REPEAT('x', 1000000000000)", "too long");
  exceeds("SELECT LPAD('x', 9223372036854775807)", "too long");
  exceeds(numbers ~ "REPEAT('x', 10000) FROM t", "results are too large");
  exceeds(numbers ~ "STRING_AGG(REPEAT('x', 10000)) FROM t", "too long");
  exceeds("SELECT REPEAT('a', 1000000) LIKE REPEAT('%a', 100000) || 'b'", "too many steps");
}

// Memory of finished statements is available again
unittest {
  import std.array : replicate;

  enum insert = "INSERT INTO x WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM t WHERE n < 50000) SELECT n FROM t;
    UPDATE x SET n = n + 1 WHERE n > 0; BEGIN; UPDATE x SET n = 0 WHERE n > 0; ROLLBACK; DELETE FROM x WHERE n > 0;";
  ExecutionLimits limits;
  limits.maxCells = 700_000;
  check(run("CREATE TABLE x (n INT PRIMARY KEY);".dup.idup ~ "DROP TABLE x; CREATE TABLE x (n INT);" ~ insert.replicate(8)
      ~ "SELECT COUNT(*) FROM x", limits), "0\n");
}

// The host can abort a running script
unittest {
  EngineHost host;
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto engine = new Engine(compileSql(endless).script, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(engine.run()).msg == "Timeout");
}

// A compiled script always starts with an empty database
unittest {
  auto script = compileSql("CREATE TABLE t (a INT PRIMARY KEY); INSERT INTO t VALUES (1)").script;
  foreach (_; 0 .. 2) {
    new Engine(script, ExecutionLimits.init, EngineHost.init).run();
  }
}
