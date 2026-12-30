-- A transaction can be undone
CREATE TABLE accounts (
  owner TEXT PRIMARY KEY,
  balance DECIMAL(12, 2) NOT NULL CHECK (balance >= 0)
);
INSERT INTO accounts VALUES ('Ann', 100), ('Bob', 20);

BEGIN;
UPDATE accounts SET balance = balance - 30 WHERE owner = 'Ann';
UPDATE accounts SET balance = balance + 30 WHERE owner = 'Bob';
COMMIT;
SELECT * FROM accounts ORDER BY owner;

BEGIN;
DELETE FROM accounts WHERE balance > 0;
ROLLBACK;
SELECT SUM(balance) AS total FROM accounts;
