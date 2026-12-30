-- Tables with constraints, joins, groups and a view
CREATE TABLE customers (
  id INT PRIMARY KEY,
  name VARCHAR(40) NOT NULL,
  city TEXT
);
CREATE TABLE orders (
  id INT PRIMARY KEY AUTO_INCREMENT,
  customer_id INT NOT NULL REFERENCES customers ON DELETE CASCADE,
  amount DECIMAL(10, 2) CHECK (amount > 0),
  placed DATE
);

INSERT INTO customers VALUES (1, 'Ada', 'London'), (2, 'Grace', 'New York'), (3, 'Edsger', NULL);
INSERT INTO orders (customer_id, amount, placed) VALUES
  (1, 19.90, '2026-01-05'),
  (1, 5.10, '2026-02-11'),
  (2, 42, '2026-02-12');

CREATE VIEW totals AS
SELECT c.name, COUNT(o.id) AS orders, COALESCE(SUM(o.amount), 0) AS total
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.id
GROUP BY c.name;

SELECT * FROM totals ORDER BY total DESC;

SELECT EXTRACT(MONTH FROM placed) AS month, SUM(amount) AS total, AVG(amount) AS average
FROM orders
GROUP BY month
ORDER BY month;

DELETE FROM customers WHERE name = 'Ada';
SELECT COUNT(*) AS remaining_orders FROM orders;
