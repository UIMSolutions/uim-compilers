# Supported SQL

The language follows the SQL standard, with details from PostgreSQL. Statements are separated by `;`.

## Statements

| Statement | Notes |
|---|---|
| `SELECT`, `VALUES`, `WITH [RECURSIVE]` | See below |
| `INSERT INTO t [(columns)] VALUES ... \| query \| DEFAULT VALUES` | `DEFAULT` is allowed as a value |
| `UPDATE t SET ... [WHERE]`, `DELETE FROM t [WHERE]` | A missing `WHERE` gives a warning |
| `CREATE TABLE [IF NOT EXISTS]` | `PRIMARY KEY`, `UNIQUE`, `NOT NULL`, `DEFAULT`, `CHECK`, `REFERENCES ... ON DELETE CASCADE \| SET NULL \| RESTRICT`, `AUTO_INCREMENT` or `GENERATED ... AS IDENTITY` |
| `ALTER TABLE` | `ADD`, `DROP` and `RENAME` a column, `RENAME TO` |
| `CREATE [UNIQUE] INDEX`, `CREATE VIEW` | Indexes are hash tables. They help with `=`, not with ranges |
| `DROP TABLE \| VIEW \| INDEX [IF EXISTS]` | Not while something else depends on it |
| `BEGIN`, `COMMIT`, `ROLLBACK` | Definitions cannot change inside of a transaction |
| `EXPLAIN query` | Returns the execution plan |

An error ends the script. Names, types and definitions are checked for the whole script before the first statement runs.

## Queries

- `DISTINCT`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY ... [NULLS FIRST | LAST]`, `LIMIT`, `OFFSET`, `FETCH FIRST`
- `INNER`, `LEFT`, `RIGHT`, `FULL` and `CROSS JOIN` with `ON` or `USING`, and joins with commas
- Subqueries in `FROM`, as a value, with `IN` and with `EXISTS`; they can use columns of the outer query, except in `FROM`
- `UNION`, `INTERSECT`, `EXCEPT`, each with `ALL`
- `GROUP BY` and `ORDER BY` also accept the number or label of a result column

## Types

| Type | Notes |
|---|---|
| `SMALLINT`, `INT`, `BIGINT` | 16, 32 and 64 bits |
| `DECIMAL(p, s)` | Exact, up to 18 digits |
| `FLOAT`, `REAL`, `DOUBLE PRECISION` | 64 bits |
| `CHAR(n)`, `VARCHAR(n)`, `TEXT` | Too long texts are an error. `CHAR` is not padded |
| `BOOLEAN`, `DATE`, `TIMESTAMP` | Without time zones, the current time is in UTC |

Numbers with a point such as `0.1` are exact decimals, those with an exponent such as `1e0` are not.
Dividing two integers gives an integer: `7 / 2` is `3`.
Text literals adapt to the other operand (`placed > '2026-01-31'`), everything else needs `CAST`.

## Operators and functions

- `+ - * / %`, `||`, `= <> != < <= > >=`, `AND OR NOT`, `IS [NOT] NULL | TRUE | FALSE`, `IS [NOT] DISTINCT FROM`,
  `[NOT] BETWEEN`, `IN`, `LIKE [ESCAPE]`, `ILIKE`, `CASE`, `CAST`; `date + days` and `date - date`
- Aggregates: `COUNT`, `SUM`, `AVG`, `MIN`, `MAX`, `STRING_AGG` or `GROUP_CONCAT`, each with `DISTINCT`
- Text: `LENGTH`, `UPPER`, `LOWER`, `TRIM`, `LTRIM`, `RTRIM`, `SUBSTRING`, `LEFT`, `RIGHT`, `REPLACE`, `INSTR`, `REPEAT`,
  `REVERSE`, `LPAD`, `RPAD`, `CONCAT`
- Numbers: `ABS`, `SIGN`, `ROUND`, `CEIL`, `FLOOR`, `MOD`, `POWER`, `SQRT`, `EXP`, `LN`, `LOG10`
- Dates: `CURRENT_DATE`, `CURRENT_TIMESTAMP`, `NOW`, `EXTRACT(part FROM x)`, `YEAR`, `MONTH`, `DAY`
- Other: `COALESCE`, `NULLIF`, `GREATEST`, `LEAST`

## Names and texts

Texts have single quotes, and a quote inside is written twice: `'it''s'`. Double quotes and backticks are for
names, such as `"order"`. Names are compared without regard to case, even quoted ones.

## Not supported

Window functions, `INTERVAL`, `RETURNING`, `ON CONFLICT`, `MERGE`, `NATURAL JOIN`, `LATERAL`, savepoints, schemas,
triggers, stored procedures, parameters and `ON UPDATE CASCADE`.
