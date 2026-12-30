module uim.compilers.sql.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

private void rejects(string source, string message) {
  assert(!compileSql(source).succeeded, source);
  assert(errorsOf(source).canFind(message), errorsOf(source));
}

// Syntax
unittest {
  check(errorsOf("SELECT 1 +;\nSELECT FROM t;\nSELECT 1"),
    "1:11: error: Expected an expression but found ';'\n2:8: error: Expected an expression but found 'FROM'");
  rejects("SELECT 1.2.3", "Invalid number '1.2.3'");
  rejects("SELECT 'abc", "1:8: error: Missing closing quote");
  rejects("SELECT # FROM t", "Unexpected character '#'");
  rejects("/* x", "Missing end of the comment");
  rejects("SELEC 1", "Expected a statement but found 'SELEC'");
  rejects("SELECT 1 2", "Expected ';' but found '2'");
  rejects("SELECT 99999999999999999999", "out of range");
  rejects("SELECT DATE '2026-02-30'", "is not a valid date");
  rejects("SELECT ROW_NUMBER() OVER (ORDER BY 1)", "Window functions are not supported");
  rejects("CREATE TABLE t (a INT REFERENCES u ON UPDATE CASCADE)", "ON UPDATE only supports");
}

// Names and types
unittest {
  // One error for a table, not one for each of its uses
  check(errorsOf("CREATE TABLE t (a FOO); INSERT INTO t VALUES (1); SELECT * FROM t; DROP TABLE t"),
    "1:19: error: Unknown data type FOO");
  rejects("SELECT * FROM t", "Table 't' does not exist");
  rejects(shop ~ "SELECT nam FROM customers", "Column 'nam' does not exist");
  rejects(shop ~ "SELECT o.x FROM orders o", "Column 'x' does not exist in 'o'");
  rejects(shop ~ "SELECT customers.id FROM customers c", "Table 'customers' is not part of the query");
  rejects(shop ~ "SELECT id FROM customers, orders", "Column 'id' is ambiguous");
  rejects(shop ~ "SELECT 1 FROM orders, orders", "Add an alias");
  rejects(shop ~ "SELECT 1 FROM customers a, customers b LEFT JOIN orders o ON o.id = a.id", "'a' is not part");
  rejects(shop ~ "SELECT name + 1 FROM customers", "Cannot calculate text + integer");
  rejects(shop ~ "SELECT 1 FROM customers WHERE id = 'x'", "'x' is not a valid integer");
  rejects(shop ~ "SELECT 1 FROM customers WHERE id = name", "Cannot compare integer and text");
  rejects(shop ~ "SELECT 1 FROM customers WHERE id", "WHERE needs a condition but found integer");
  rejects("SELECT FOO(1)", "Unknown function FOO");
  rejects("SELECT LENGTH(1, 2)", "LENGTH needs 1 argument");
  rejects("SELECT ROUND('x')", "is not a valid decimal");
  rejects("SELECT CAST(TRUE AS DATE)", "Cannot convert boolean to DATE");
}

// Groups and queries
unittest {
  rejects(shop ~ "SELECT name, COUNT(*) FROM customers", "Column 'name' has to be in GROUP BY");
  rejects(shop ~ "SELECT city FROM customers GROUP BY city ORDER BY name", "Column 'name' has to be in GROUP BY");
  rejects(shop ~ "SELECT 1 FROM customers WHERE COUNT(*) > 1", "COUNT cannot be used here");
  rejects(shop ~ "SELECT SUM(COUNT(*)) FROM customers", "COUNT cannot be used here");
  rejects(shop ~ "SELECT DISTINCT city FROM customers ORDER BY name", "can only use result columns");
  rejects("SELECT 1 UNION SELECT 1, 2", "the same number of columns");
  rejects("SELECT 1 UNION SELECT 'x' || 'y' ORDER BY 1", "is integer in the first query but text");
  rejects("SELECT 1 WHERE 1 IN (SELECT 1, 2)", "has to return one column");
  rejects("WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT (SELECT MAX(n) FROM t)) SELECT * FROM t",
    "directly in FROM");
  rejects("WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT n + 0.5 FROM t) SELECT * FROM t", "Use CAST");
}

// Definitions
unittest {
  rejects(shop ~ "CREATE TABLE orders (a INT)", "'orders' exists already");
  rejects(shop ~ "INSERT INTO customers (id, id) VALUES (1, 2)", "is given twice");
  rejects(shop ~ "INSERT INTO customers (id) VALUES (1, 2)", "Expected 1 values but found 2");
  rejects(shop ~ "INSERT INTO customers (id) SELECT name FROM customers", "Use CAST");
  rejects(shop ~ "DROP TABLE customers", "is referenced by the table 'orders'");
  rejects(shop ~ "CREATE VIEW v AS SELECT id FROM orders; ALTER TABLE orders DROP placed", "used by the view 'v'");
  rejects(shop ~ "CREATE VIEW v AS SELECT id FROM orders; DELETE FROM v WHERE id = 1", "is a view");
  rejects(shop ~ "ALTER TABLE customers DROP id", "is used by an index or a constraint");
  rejects(shop ~ "DROP INDEX customers_pkey", "belongs to a constraint");
  rejects(shop ~ "CREATE TABLE x (a INT REFERENCES customers (city))", "have to be");
  rejects("CREATE TABLE t (a INT PRIMARY KEY, b INT PRIMARY KEY)", "more than one primary key");
  rejects("BEGIN; CREATE TABLE t (a INT)", "inside of a transaction");
  rejects("COMMIT", "There is no transaction");
}

// Warnings
unittest {
  check(errorsOf("CREATE TABLE t (a INT);\nDELETE FROM t"),
    "2:1: warning: Without WHERE, this changes all rows of the table");
  check(errorsOf("SELECT 1 = NULL"), "1:10: warning: A comparison with NULL is never true. Use IS NULL");
}

// Nested scripts must not exhaust the stack or the time of the host
unittest {
  foreach (source; ["(".replicate(5000), "SELECT " ~ "(".replicate(5000) ~ "1", "SELECT " ~ "- ".replicate(5000) ~ "1",
      "SELECT " ~ "NOT ".replicate(5000) ~ "TRUE", "SELECT " ~ "(SELECT ".replicate(5000) ~ "1",
      "SELECT * FROM " ~ "(".replicate(5000) ~ "t", "SELECT " ~ "CASE ".replicate(5000)]) {
    rejects(source, "nested too deeply");
  }
  rejects("SELECT 1" ~ " + 1".replicate(5000), "too complex");
  rejects("SELECT TRUE" ~ " IS NULL".replicate(5000), "too complex");
  rejects("SELECT 1" ~ " UNION SELECT 1".replicate(5000), "too many queries");
  rejects("CREATE TABLE t (a INT); SELECT 1 FROM t" ~ ", t".replicate(5000), "too many tables");
  rejects("CREATE TABLE t (a" ~ " INT, a".replicate(500) ~ " INT)", "exists already");
  rejects("CREATE TABLE t (a INT); " ~ ("SELECT " ~ "a,".replicate(900) ~ "a FROM t;").replicate(2000), "script is too complex");
  // Every level would double the work if operands were copied
  const nested = "SELECT " ~ "(".replicate(50) ~ "1" ~ " BETWEEN 1 AND 2)".replicate(50);
  assert(!compileSql(nested).succeeded);
  check(run("SELECT " ~ "COALESCE((SELECT ".replicate(20) ~ "MAX(1)" ~ "), 0)".replicate(20)), "1\n");
}
