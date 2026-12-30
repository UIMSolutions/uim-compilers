# Supported BASIC

A structured dialect close to QBasic that also accepts classic programs with
line numbers. Keywords and names are not case-sensitive.

## Statements

| Topic | Statements |
|---|---|
| Variables | `LET`, `DIM`, `DIM SHARED`, `REDIM`, `CONST`, `SWAP`, `AS INTEGER/LONG/SINGLE/DOUBLE/STRING` |
| Output | `PRINT` or `?` with `;` `,` `TAB(n)` `SPC(n)` |
| Input | `INPUT`, `LINE INPUT`, `READ`, `DATA`, `RESTORE` |
| Conditions | `IF ... THEN ... ELSE` on one line, `IF`/`ELSEIF`/`ELSE`/`END IF`, `SELECT CASE` with values, `a TO b`, `IS > a` |
| Loops | `FOR`/`NEXT` with `STEP`, `WHILE`/`WEND`, `DO`/`LOOP` with `WHILE` or `UNTIL`, `EXIT FOR/DO/WHILE` |
| Jumps | `GOTO`, `GOSUB`, `RETURN`, `ON n GOTO`, `ON n GOSUB`, line numbers, `label:` |
| Procedures | `SUB`, `FUNCTION`, `CALL`, `SHARED`, `EXIT SUB/FUNCTION` |
| Other | `RANDOMIZE`, `STOP`, `END`, `REM`, `'` |

Operators, from the strongest: `^`, sign, `* /`, `\`, `MOD`, `+ -`,
`= <> < <= > >=`, `NOT`, `AND`, `OR`, `XOR`. True is -1 and false is 0.

## Functions

- Numbers: `ABS ATN CINT COS EXP FIX INT LOG RND SGN SIN SQR TAN TIMER VAL`
- Strings: `ASC CHR$ HEX$ INSTR LCASE$ LEFT$ LEN LTRIM$ MID$ OCT$ RIGHT$ RTRIM$ SPACE$ STR$ STRING$ TRIM$ UCASE$`

## Differences from QBasic

- Numbers without a suffix are 64 bit floating point. `INTEGER` and `LONG` are both 32 bit.
- Strings are Unicode. `ASC` and `CHR$` use code points, `LEN` counts characters.
- Simple arguments are passed by value, arrays (`name()`) by reference.
- `NEXT` has to follow its `FOR` in the source text. Loops cannot share a `NEXT`,
  except with `NEXT j, i`.
- `RND` produces the same sequence in every run until `RANDOMIZE` is used.
- Numbers below 1 are printed with a leading zero.
- Not supported: files, graphics, sound, `PRINT USING`, `ON ERROR`, `TYPE`,
  `DEF FN`, `DEFINT` and similar, `PEEK`, `POKE`.
