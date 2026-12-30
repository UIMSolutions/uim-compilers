module uim.compilers.sql.domain.tests.queries;

version (unittest):

import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

private void checkShop(string query, string expected, size_t line = __LINE__) {
  check(run(shop ~ query), expected, line);
}

// Filters and order
unittest {
  checkShop("SELECT name FROM customers WHERE city = 'Rome' ORDER BY name DESC", "Dee\nAnn\n");
  checkShop("SELECT name, city FROM customers ORDER BY city, name", "Bob|Oslo\nAnn|Rome\nDee|Rome\nCid|~\n");
  checkShop("SELECT name FROM customers ORDER BY city NULLS FIRST, id DESC", "Cid\nBob\nDee\nAnn\n");
  checkShop("SELECT id * 2 AS double FROM customers ORDER BY double DESC LIMIT 2 OFFSET 1", "6\n4\n");
  checkShop("SELECT name FROM customers ORDER BY LENGTH(city) + id LIMIT 1", "Ann\n");
  checkShop("SELECT DISTINCT city FROM customers ORDER BY 1", "Oslo\nRome\n~\n");
  checkShop("SELECT * FROM customers WHERE id = 2", "2|Bob|Oslo\n");
  checkShop("SELECT id FROM customers LIMIT 0", "");
  checkShop("SELECT id FROM customers FETCH FIRST 1 ROW ONLY", "1\n");
}

// Joins
unittest {
  checkShop("SELECT c.name, o.id FROM customers c JOIN orders o ON o.customer_id = c.id ORDER BY o.id",
    "Ann|10\nAnn|11\nBob|12\n");
  checkShop("SELECT c.name, o.id FROM orders o, customers c WHERE o.customer_id = c.id AND o.amount > 10 ORDER BY 2",
    "Ann|10\nBob|12\n");
  checkShop("SELECT c.name, o.id FROM customers c LEFT JOIN orders o ON o.customer_id = c.id ORDER BY 1, 2",
    "Ann|10\nAnn|11\nBob|12\nCid|~\nDee|~\n");
  checkShop("SELECT c.name FROM customers c LEFT JOIN orders o ON o.customer_id = c.id WHERE o.id IS NULL ORDER BY 1",
    "Cid\nDee\n");
  checkShop("SELECT c.name, o.id FROM customers c LEFT JOIN orders o ON o.customer_id = c.id AND o.amount > 50 ORDER BY 1",
    "Ann|~\nBob|12\nCid|~\nDee|~\n");
  checkShop("SELECT c.name, o.id FROM customers c LEFT JOIN orders o ON o.customer_id = c.id AND c.id = 1 ORDER BY 1, 2",
    "Ann|10\nAnn|11\nBob|~\nCid|~\nDee|~\n");
  checkShop("SELECT c.name, o.id FROM customers c RIGHT JOIN orders o ON o.customer_id = c.id ORDER BY 2",
    "Ann|10\nAnn|11\nBob|12\n~|13\n");
  checkShop("SELECT c.name, o.id FROM customers c FULL JOIN orders o ON o.customer_id = c.id ORDER BY 2, 1",
    "Ann|10\nAnn|11\nBob|12\n~|13\nCid|~\nDee|~\n");
  checkShop("SELECT a.name, b.name FROM customers a JOIN customers b ON a.city = b.city AND a.id < b.id", "Ann|Dee\n");
  checkShop("SELECT a.id, b.id FROM customers a JOIN customers b ON a.id > b.id + 1 ORDER BY 1, 2", "3|1\n4|1\n4|2\n");
  checkShop("SELECT COUNT(*) FROM customers CROSS JOIN orders", "16\n");
  // The outer join inside of the parentheses stays complete
  checkShop("SELECT a.id, b.id, o.id FROM customers a LEFT JOIN (customers b JOIN orders o ON o.customer_id = b.id)
    ON a.id = b.id WHERE a.id > 1 ORDER BY 1", "2|2|12\n3|~|~\n4|~|~\n");
}

// USING
unittest {
  enum tables = "CREATE TABLE a (id INT, x INT); CREATE TABLE b (id INT, y INT);
    INSERT INTO a VALUES (1, 10), (2, 20); INSERT INTO b VALUES (2, 200), (3, 300);";
  check(run(tables ~ "SELECT * FROM a JOIN b USING (id)"), "2|20|200\n");
  check(run(tables ~ "SELECT id, x, y FROM a RIGHT JOIN b USING (id) ORDER BY id"), "2|20|200\n3|~|300\n");
  check(run(tables ~ "SELECT id, b.id FROM a LEFT JOIN b USING (id) ORDER BY id"), "1|~\n2|2\n");
}

// Groups
unittest {
  checkShop("SELECT COUNT(*), COUNT(city), COUNT(DISTINCT city), MIN(name), MAX(id) FROM customers", "4|3|2|Ann|4\n");
  checkShop("SELECT SUM(amount), AVG(amount), SUM(id) FROM orders", "126.50|31.625000|46\n");
  checkShop("SELECT COUNT(*), SUM(id), AVG(id) FROM orders WHERE id = 0", "0|~|~\n");
  checkShop("SELECT city, COUNT(*) n FROM customers GROUP BY city HAVING COUNT(*) > 1", "Rome|2\n");
  checkShop("SELECT c.city, SUM(o.amount) FROM customers c JOIN orders o ON o.customer_id = c.id GROUP BY c.city
    ORDER BY SUM(o.amount) DESC", "Oslo|100.00\nRome|25.50\n");
  checkShop("SELECT MONTH(placed) AS m, COUNT(*) FROM orders GROUP BY m ORDER BY m", "1|2\n2|2\n");
  checkShop("SELECT id % 2, COUNT(*) + 1 FROM customers GROUP BY id % 2 ORDER BY id % 2", "0|3\n1|3\n");
  checkShop("SELECT STRING_AGG(name, '-'), GROUP_CONCAT(DISTINCT city) FROM customers", "Ann-Bob-Cid-Dee|Rome,Oslo\n");
  checkShop("SELECT city FROM customers GROUP BY city ORDER BY COUNT(*) DESC, city", "Rome\nOslo\n~\n");
}

// Subqueries
unittest {
  checkShop("SELECT name FROM customers WHERE id IN (SELECT customer_id FROM orders) ORDER BY 1", "Ann\nBob\n");
  // NULL in the list: nobody is certainly missing
  checkShop("SELECT name FROM customers WHERE id NOT IN (SELECT customer_id FROM orders)", "");
  checkShop("SELECT name FROM customers c WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = c.id) ORDER BY 1",
    "Cid\nDee\n");
  checkShop("SELECT name, (SELECT SUM(amount) FROM orders o WHERE o.customer_id = c.id) FROM customers c ORDER BY c.id",
    "Ann|25.50\nBob|100.00\nCid|~\nDee|~\n");
  checkShop("SELECT id FROM orders WHERE amount > (SELECT AVG(amount) FROM orders)", "12\n");
  checkShop("SELECT x.n FROM (SELECT city, COUNT(*) AS n FROM customers GROUP BY city) x WHERE x.city = 'Rome'", "2\n");
  // Outer columns of a grouped query, two levels up
  checkShop("SELECT city, (SELECT COUNT(*) FROM customers d WHERE EXISTS (SELECT 1 WHERE d.city = c.city)) FROM customers c
    GROUP BY city ORDER BY 1", "Oslo|1\nRome|2\n~|0\n");
  checkShop("SELECT a FROM (VALUES (1, 'x'), (2, 'y')) AS v (a, b) WHERE b = 'y'", "2\n");
  checkShop("SELECT 1 WHERE 2.0 IN (SELECT id FROM customers)", "1\n");
}

// Set operations
unittest {
  check(run("SELECT 1 UNION SELECT 1 UNION ALL SELECT 2.5 ORDER BY 1 DESC"), "2.5\n1\n");
  enum values = " (VALUES (1), (1), (2)) t";
  check(run("SELECT * FROM" ~ values ~ " INTERSECT SELECT 1"), "1\n");
  check(run("SELECT * FROM" ~ values ~ " EXCEPT SELECT 2"), "1\n");
  check(run("SELECT * FROM" ~ values ~ " EXCEPT ALL SELECT 1"), "1\n2\n");
  check(run("SELECT * FROM" ~ values ~ " INTERSECT ALL VALUES (1), (1), (1)"), "1\n1\n");
  check(run("SELECT 1 UNION SELECT 2 INTERSECT SELECT 3"), "1\n");
  check(run("(SELECT 1 UNION SELECT 2) INTERSECT SELECT 2"), "2\n");
}

// Common table expressions and views
unittest {
  check(run("WITH RECURSIVE t (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM t WHERE n < 5) SELECT SUM(n), COUNT(*) FROM t"),
    "15|5\n");
  check(run("CREATE TABLE edge (a INT, b INT); INSERT INTO edge VALUES (1, 2), (2, 3), (3, 1), (4, 5);
    WITH RECURSIVE reach (n) AS (SELECT 1 UNION SELECT b FROM edge JOIN reach ON a = n) SELECT n FROM reach ORDER BY n"),
    "1\n2\n3\n");
  checkShop("WITH r AS (SELECT * FROM customers WHERE city = 'Rome'), n AS (SELECT COUNT(*) AS c FROM r)
    SELECT r.name, n.c FROM r, n ORDER BY 1", "Ann|2\nDee|2\n");
  checkShop("CREATE VIEW totals (id, total) AS SELECT customer_id, SUM(amount) FROM orders GROUP BY customer_id;
    CREATE VIEW best AS SELECT * FROM totals WHERE total > 50;
    SELECT total FROM best; UPDATE orders SET amount = 60 WHERE id = 10; SELECT total FROM best ORDER BY 1",
    "100.00\n65.50\n100.00\n");
  // A view does not see the common tables of its users
  checkShop("CREATE VIEW v AS SELECT COUNT(*) AS n FROM customers;
    WITH customers AS (SELECT 1 AS id) SELECT v.n, customers.id FROM v, customers", "4|1\n");
}
