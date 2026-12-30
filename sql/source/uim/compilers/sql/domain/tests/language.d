module uim.compilers.sql.domain.tests.language;

version (unittest):

import uim.compilers.sql.domain;
import uim.compilers.sql.domain.tests.runner;

@safe:

// Numbers
unittest {
  check(query("1 + 2 * 3, (1 + 2) * 3, 7 / 2, -7 / 2, 7 % 3, 7.0 / 2, 1 - -1"), "7|9|3|-3|1|3.500000|2");
  check(query("0.1 + 0.2, 1.10 * 3, 1e3, 1.5e0 * 2, .5"), "0.3|3.30|1000|3|0.5");
  check(query("ROUND(2.345, 2), ROUND(-2.5), ROUND(1234, -2), CEIL(1.2), FLOOR(-1.2), ABS(-3), SIGN(-0.5)"),
    "2.35|-3|1200|2|-2|3|-1");
  check(query("POWER(2, 10), SQRT(16), MOD(10, 4), GREATEST(1, 3, 2), LEAST(1.5, 2)"), "1024|4|2|3|1.5");
}

// Texts
unittest {
  check(query("'it''s', 'a' || 'b' || 1, UPPER('äb'), LENGTH('äöü'), REVERSE('äb')"), "it's|ab1|ÄB|3|bä");
  check(query("SUBSTR('hello', 2, 3), SUBSTRING('hello' FROM 2), SUBSTRING('hello' FROM 0 FOR 3), LEFT('äöü', 2), "
      ~ "RIGHT('äöü', 2)"), "ell|ello|he|äö|öü");
  check(query("SUBSTR('ab', 5), SUBSTR('ab', 9223372036854775807, 9223372036854775807), LEFT('ab', -1)"), "||");
  check(query("TRIM('  a '), LTRIM('xxa', 'x'), REPLACE('aXbX', 'X', '--'), INSTR('äbc', 'c'), REPEAT('ab', 3)"),
    "a|a|a--b--|3|ababab");
  check(query("LPAD('7', 3, '0'), RPAD('ab', 5, 'xy'), LPAD('abc', 2), CONCAT('a', NULL, 1)"), "007|abxyx|ab|a1");
}

// NULL and three-valued logic
unittest {
  check(query("NULL IS NULL, 1 + NULL, NULL = NULL, NULL IS DISTINCT FROM 1, NULL IS NOT DISTINCT FROM NULL"),
    "true|~|~|true|true");
  check(query("NULL AND FALSE, NULL AND TRUE, NULL OR TRUE, NOT NULL, TRUE IS NOT FALSE"), "false|~|true|~|true");
  check(query("1 IN (1, NULL), 2 IN (1, NULL), 2 NOT IN (1, NULL), 2 NOT IN (1, 3), NULL IN (1)"), "true|~|~|true|~");
  check(query("2 BETWEEN 1 AND 3, 0 BETWEEN 1 AND NULL, 2 BETWEEN 1 AND NULL, 2 NOT BETWEEN 1 AND 3"),
    "true|false|~|false");
  check(query("COALESCE(NULL, NULL, 3), NULLIF(1, 1), NULLIF(1, 2)"), "3|~|1");
}

// Conditions
unittest {
  check(query("'abc' LIKE 'a%', 'abc' LIKE 'A%', 'abc' ILIKE 'A%', '5%' LIKE '5!%' ESCAPE '!', 'x' NOT LIKE '_'"),
    "true|false|true|true|false");
  check(query("CASE WHEN 1 > 2 THEN 'a' WHEN 2 > 1 THEN 'b' END, CASE 3 WHEN 1 THEN 'x' ELSE 'y' END, "
      ~ "CASE NULL WHEN NULL THEN 1 END"), "b|y|~");
  check(query("NOT 1 = 2 AND 3 > 2, 1 < 2 OR 1 / 0 = 1"), "true|true");
}

// Dates
unittest {
  check(query("DATE '2026-02-28' + 1, DATE '2026-03-01' - DATE '2026-02-01', EXTRACT(YEAR FROM DATE '2026-02-28')"),
    "2026-03-01|28|2026");
  check(query("CURRENT_DATE, CURRENT_TIMESTAMP, MONTH(NOW()), DATE '2026-01-31' < CURRENT_TIMESTAMP"),
    "2026-01-31|2026-01-31 12:30:15|1|true");
}

// Conversions
unittest {
  check(query("CAST('12' AS INT) + 1, CAST(1.005 AS DECIMAL(5, 2)), CAST(2.5 AS INT), CAST(3 AS TEXT) || '!'"),
    "13|1.01|3|3!");
  check(query("CAST('true' AS BOOLEAN), CAST(DATE '2026-01-01' AS TIMESTAMP), CAST(1 AS DOUBLE PRECISION) / 4"),
    "true|2026-01-01 00:00:00|0.25");
  check(query("1 = '1', DATE '2026-01-01' = '2026-01-01'"), "true|true");
}

// Names
unittest {
  check(run("CREATE TABLE \"Order\" (\"select\" INT, date DATE, `a b` INT);
    INSERT INTO \"order\" VALUES (1, NULL, 2);
    SELECT o.\"select\", \"A B\" FROM \"Order\" o"), "1|2\n");
}

// The formatter writes scripts with the same meaning
unittest {
  static string format(string source) {
    import std.algorithm : map;
    import std.array : join;

    auto diagnostics = new DiagnosticBag;
    auto statements = parseSql(source, diagnostics);
    assert(!diagnostics.hasErrors, source ~ "\n" ~ errorsOf(source));
    return statements.map!(s => toSql(s)).join(";\n");
  }

  foreach (source; [
      "select a+b*2 as x, -(-c), t.* from t u where not (a = 1 or b is not null) and c not in (1,2) order by 1 desc nulls last, x",
      "select distinct count(*), sum(distinct a) from a left join (b join c using (id)) on a.x = b.x group by a having count(*) > 1 limit 2 offset 1",
      "with recursive t(n) as (values (1) union all select n+1 from t where n < 5) select * from t",
      "(select 1 union select 2) intersect all (select 2 order by 1 limit 1)",
      "select case a when 1 then 'it''s' else null end, cast(a as decimal(4,2)), extract(year from d), exists (select 1), 1e0, 2., date '2026-01-01', current_date from (select 1) as s (a), v",
      "select a like 'x' escape '!', a not between 1 and 2, a is distinct from b, a in (select 1) from t",
      "insert into t (a, \"select\") values (1, default), (2, 3)", "insert into t default values", "insert into t select * from u",
      "update t as x set a = a + 1, b = default where a = 1", "delete from t where a = 1",
      "create table if not exists t (a int primary key auto_increment, b varchar(5) not null default 'x' unique, c int references u (d) on delete cascade, constraint k check (a > 1), foreign key (a, b) references u)",
      "create unique index if not exists i on t (a, b)", "create view v (a) as select 1", "drop table if exists t",
      "alter table t add column a int not null default 1 check (a > 0) unique", "alter table t rename a to b",
      "alter table t rename to u", "alter table t drop a", "begin; commit; rollback", "explain select 1"]) {
    const once = format(source);
    check(format(once), once);
  }
  check(format("select a from t where (a=1)"), "SELECT a\nFROM t\nWHERE a = 1");
}
