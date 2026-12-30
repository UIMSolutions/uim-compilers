module uim.compilers.sql.domain.tests.constraints;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

private void fails(string source, string message, size_t line = __LINE__) {
  auto error = collectException!SqlRuntimeException(run(source));
  assert(error !is null, source);
  check(error.msg, message, line);
}

// Values
unittest {
  enum table = "CREATE TABLE t (a SMALLINT PRIMARY KEY, b VARCHAR(3) DEFAULT 'x', c DECIMAL(4, 1) CHECK (c > 0), d BOOLEAN);";
  check(run(table ~ "INSERT INTO t (a) VALUES (1); INSERT INTO t VALUES (2, DEFAULT, 1.25, 1), (3, 'abc', '2', FALSE);
    SELECT * FROM t"), "1|x|~|~\n2|x|1.3|true\n3|abc|2.0|false\n");
  fails(table ~ "INSERT INTO t VALUES (40000)", "40000 is out of range for SMALLINT");
  fails(table ~ "INSERT INTO t VALUES (1, 'abcd')", "'abcd' is too long for VARCHAR(3)");
  fails(table ~ "INSERT INTO t VALUES (1, 'a', 1000)", "1000 is out of range for DECIMAL(4, 1)");
  fails(table ~ "INSERT INTO t VALUES (1, 'a', -1)", "The row violates the check t_check1 of t: c > 0.");
  fails(table ~ "INSERT INTO t (b) VALUES ('a')", "Column a of t must not be NULL");
  fails(table ~ "INSERT INTO t (a) VALUES (1), (1)", "Duplicate key (1) in t (t_pkey)");
  fails("SELECT 1 / 0", "Division by zero");
  fails("SELECT (SELECT 1 UNION SELECT 2)", "A query used as a value returned more than one row");
}

// Unique keys
unittest {
  enum table = "CREATE TABLE t (a INT UNIQUE, b INT); INSERT INTO t VALUES (1, 1), (2, 2), (NULL, 3), (NULL, 4);";
  check(run(table ~ "UPDATE t SET a = a + 1 WHERE a IS NOT NULL; SELECT a FROM t WHERE a = 3"), "3\n");
  check(run(table ~ "UPDATE t SET a = 3 - a WHERE a IS NOT NULL; SELECT a, b FROM t WHERE a < 9 ORDER BY 1"), "1|2\n2|1\n");
  fails(table ~ "UPDATE t SET a = 1 WHERE b = 2", "Duplicate key (1) in t (t_a_key)");
  fails(table ~ "INSERT INTO t VALUES (5, 1); CREATE UNIQUE INDEX i ON t (b)", "Duplicate key (1) in t (i)");
  check(run(table ~ "DELETE FROM t WHERE a = 1; INSERT INTO t VALUES (1, 9); SELECT b FROM t WHERE a = 1"), "9\n");
}

// Identity
unittest {
  check(run("CREATE TABLE t (id INT PRIMARY KEY AUTO_INCREMENT, x TEXT); INSERT INTO t (x) VALUES ('a'), ('b');
    INSERT INTO t VALUES (10, 'c'), (NULL, 'd'); INSERT INTO t DEFAULT VALUES; SELECT id FROM t"), "1\n2\n10\n11\n12\n");
}

// Foreign keys
unittest {
  fails(shop ~ "INSERT INTO orders VALUES (20, 9, 1, NULL)",
    "There is no row with the key (9) in customers (orders_customer_id_fkey)");
  fails(shop ~ "DELETE FROM customers WHERE id = 1",
    "Rows of orders still refer to (1) in customers (orders_customer_id_fkey)");
  fails(shop ~ "UPDATE customers SET id = 9 WHERE id = 1",
    "Rows of orders still refer to (1) in customers (orders_customer_id_fkey)");
  check(run(shop ~ "DELETE FROM customers WHERE id = 3; SELECT COUNT(*) FROM customers"), "3\n");

  enum tree = "CREATE TABLE n (id INT PRIMARY KEY, up INT REFERENCES n ON DELETE CASCADE);
    CREATE TABLE note (n INT REFERENCES n (id) ON DELETE SET NULL, x INT);
    INSERT INTO n VALUES (1, NULL), (2, 1), (3, 2), (4, NULL); INSERT INTO note VALUES (3, 1), (4, 2);";
  check(run(tree ~ "DELETE FROM n WHERE id = 1; SELECT id FROM n; SELECT * FROM note"), "4\n~|1\n4|2\n");
  // Parent and child in the same statement
  check(run("CREATE TABLE n (id INT PRIMARY KEY, up INT REFERENCES n); INSERT INTO n VALUES (2, 1), (1, NULL);
    DELETE FROM n WHERE id > 0; SELECT COUNT(*) FROM n"), "0\n");
  // The order of the columns differs from the primary key
  enum pairs = "CREATE TABLE p (a INT, b INT, PRIMARY KEY (a, b)); CREATE TABLE c (x INT, y INT, FOREIGN KEY (y, x) REFERENCES p (b, a));
    INSERT INTO p VALUES (1, 2);";
  check(run(pairs ~ "INSERT INTO c VALUES (1, 2); SELECT * FROM c"), "1|2\n");
  fails(pairs ~ "INSERT INTO c VALUES (2, 1)", "There is no row with the key (2, 1) in p (c_y_x_fkey)");
}

// Transactions
unittest {
  enum table = "CREATE TABLE t (a INT PRIMARY KEY, b INT); INSERT INTO t VALUES (1, 1), (2, 2);";
  check(run(table ~ "BEGIN; UPDATE t SET a = 3 - a WHERE TRUE; DELETE FROM t WHERE b = 1; INSERT INTO t VALUES (7, 7);
    UPDATE t SET b = 9 WHERE a = 1; ROLLBACK; SELECT * FROM t; SELECT b FROM t WHERE a = 1; SELECT b FROM t WHERE a = 7"),
    "1|1\n2|2\n1\n");
  check(run(table ~ "BEGIN; DELETE FROM t WHERE a = 1; COMMIT; BEGIN; ROLLBACK; SELECT * FROM t"), "2|2\n");
}

// Changed definitions
unittest {
  enum table = "CREATE TABLE t (a INT PRIMARY KEY, b INT, c INT); INSERT INTO t VALUES (1, 2, 3);";
  check(run(table ~ "ALTER TABLE t DROP COLUMN b; ALTER TABLE t ADD d TEXT NOT NULL DEFAULT 'n';
    INSERT INTO t VALUES (4, 5, 'm'); SELECT * FROM t; SELECT c FROM t WHERE a = 4"), "1|3|n\n4|5|m\n5\n");
  check(run(table ~ "ALTER TABLE t RENAME b TO x; ALTER TABLE t RENAME TO u; SELECT x FROM u; CREATE TABLE t (z INT);
    SELECT COUNT(*) FROM t"), "2\n0\n");
  fails(table ~ "ALTER TABLE t ADD d INT NOT NULL", "Column d of t must not be NULL");
  check(run(table ~ "CREATE INDEX i ON t (b); SELECT a FROM t WHERE b = 2; DROP INDEX i; SELECT a FROM t WHERE b = 2"),
    "1\n1\n");
  check(run("CREATE TABLE IF NOT EXISTS t (a INT); CREATE TABLE IF NOT EXISTS t (b INT); SELECT a FROM t;
    DROP TABLE t; DROP TABLE IF EXISTS t; CREATE TABLE t (c INT); SELECT c FROM t"), "");
}

// Errors carry the line of their statement
unittest {
  auto error = collectException!SqlRuntimeException(run("SELECT 1;\n\nSELECT\n 1 / 0"));
  assert(error.sourceLine == 3);
}
