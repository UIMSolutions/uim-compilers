-- A recursive query walks through a tree of any depth
CREATE TABLE employees (
  id INT PRIMARY KEY,
  name TEXT NOT NULL,
  manager_id INT REFERENCES employees
);
INSERT INTO employees VALUES
  (1, 'Maria', NULL), (2, 'Jonas', 1), (3, 'Elif', 1), (4, 'Sven', 2), (5, 'Rosa', 4);

WITH RECURSIVE tree (id, name, level, path) AS (
  SELECT id, name, 0, name FROM employees WHERE manager_id IS NULL
  UNION ALL
  SELECT e.id, e.name, t.level + 1, t.path || ' > ' || e.name
  FROM tree t
  JOIN employees e ON e.manager_id = t.id
)
SELECT REPEAT('  ', level) || name AS employee, path FROM tree ORDER BY path;
