module uim.compilers.sql.domain.tests.planning;

version (unittest):

import std.algorithm : canFind;
import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

private void plans(string query, string expected, size_t line = __LINE__) {
  const plan = planOf(shop ~ query);
  assert(plan.canFind(expected), plan);
}

unittest {
  plans("SELECT name FROM customers WHERE 1 = id AND city = 'x'",
    "search customers by customers_pkey = (1) where city = 'x'");
  plans("SELECT name FROM customers WHERE id = 1 + 2 * 3", "= (7)");
  // The table with a known key comes first, the other one is found by its foreign key
  plans("SELECT 1 FROM orders o JOIN customers c ON o.customer_id = c.id WHERE c.id = 1",
    "loop join\n      search c by customers_pkey = (1)\n      search o by orders_customer_id_fkey = (c.id)");
  plans("SELECT 1 FROM customers a JOIN customers b ON a.city = b.city WHERE b.name = 'x'",
    "hash join on a.city = b.city\n      scan a\n      scan b where b.name = 'x'");
  // Never all combinations of a and b, although they come first
  plans("SELECT 1 FROM customers a, customers b, orders o WHERE a.id = o.id AND b.id = o.customer_id",
    "loop join\n      loop join\n        scan a\n        search o by orders_pkey = (a.id)\n      search b");
  plans("SELECT 1 FROM customers a LEFT JOIN orders o ON o.customer_id = a.id WHERE a.city = 'x' AND o.id IS NULL",
    "filter o.id IS NULL\n      left loop join\n        scan a where a.city = 'x'\n        search o");
  plans("SELECT 1 FROM customers WHERE 1 = 2", "only if FALSE");
  plans("SELECT (SELECT MAX(id) FROM orders)", "(once)");
  plans("SELECT 1 FROM customers c WHERE EXISTS (SELECT 1 FROM orders WHERE customer_id = c.id)", "(for every row)");
  plans("UPDATE customers SET city = 'x' WHERE id = 1", "search customers by customers_pkey");
}

// The size of a table hardly matters if an index can be used
unittest {
  enum script = "CREATE TABLE t (id INT PRIMARY KEY, x INT);
    INSERT INTO t WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 20000) SELECT i, i % 7 FROM n;
    SELECT COUNT(*) FROM t a JOIN t b ON a.id = b.id JOIN t c ON c.id = b.id + 1;
    SELECT id FROM t ORDER BY x DESC, id LIMIT 2";
  ExecutionLimits limits;
  limits.maxSteps = 1_500_000;
  check(run(script, limits), "19999\n6\n13\n");
}
