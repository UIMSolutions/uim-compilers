# Supported COBOL

A subset of COBOL 85 with common additions from later standards. Words are not
case-sensitive.

## Source format

Fixed and free format are supported. A source text counts as fixed if every line
has only blanks or digits in columns 1 to 6, a valid indicator in column 7 and at
most 80 characters. Then, text after column 72 is ignored with a warning.
`>>SOURCE FORMAT IS FREE` or `FIXED` overrides this. Comments start with `*>`, or
with `*` in column 7.

## Data

| Topic | Supported |
|---|---|
| Sections | `WORKING-STORAGE`, `LOCAL-STORAGE`, `LINKAGE` |
| Levels | 1 to 49, 77, condition-names (88) with ranges and `WHEN SET TO FALSE` |
| Pictures | `X A 9 S V`, edited with `Z * $ + - , . B 0 / CR DB`, up to 31 digits |
| Usages | `DISPLAY`, `COMP` (also `COMP-4`, `COMP-5`, `BINARY`), `COMP-3` (`PACKED-DECIMAL`), `INDEX` |
| Clauses | `VALUE`, `REDEFINES`, `OCCURS` with `DEPENDING ON`, `KEY` and `INDEXED BY`, `SIGN`, `JUSTIFIED`, `BLANK WHEN ZERO` |
| References | Subscripts, `OF` and `IN`, parts such as `A(2:3)` |

## Statements

`ACCEPT ADD CALL COMPUTE CONTINUE DISPLAY DIVIDE EVALUATE EXIT GOBACK GO TO IF
INITIALIZE INSPECT MOVE MULTIPLY NEXT SENTENCE PERFORM SEARCH SET SORT STOP RUN
STRING SUBTRACT UNSTRING`

- `PERFORM` works with paragraphs, sections, `THRU` and inline, with `TIMES`, `UNTIL`, `VARYING ... AFTER` and `TEST AFTER`.
- `ON SIZE ERROR`, `ON OVERFLOW` and `ON EXCEPTION` have their `NOT` forms.
- Conditions can be abbreviated: `A = 1 OR 2`, `A > 1 AND < 5`.
- `SEARCH ALL` is a binary search, so the table has to be sorted.
- `SORT` sorts tables.
- `CALL` runs programs of the same source text, with arguments `BY REFERENCE` and `BY CONTENT`.

## Functions

- Numbers: `ABS ACOS ASIN ATAN COS EXP FACTORIAL FRACTION-PART INTEGER INTEGER-PART LOG LOG10 MAX MEAN MEDIAN MIN MOD PI RANDOM REM SIGN SIN SQRT SUM TAN`
- Texts: `CHAR CONCATENATE LENGTH LOWER-CASE NUMVAL NUMVAL-C ORD REVERSE TRIM UPPER-CASE`
- Dates: `CURRENT-DATE DATE-OF-INTEGER INTEGER-OF-DATE`

`FUNCTION` can be omitted after `REPOSITORY. FUNCTION ALL INTRINSIC.`

## D functions

`CALL "NAME" USING ... RETURNING ... ON EXCEPTION ...` and `FUNCTION NAME(...)` can
use functions written in D, see [dlang.md](dlang.md). A COBOL program with the
same name has priority in `CALL`.

## Arithmetic

Calculations are exact with up to 37 digits. Only divisions, functions such as
`SQRT` (15 digits) and powers with fractions are rounded or cut.
Without `ON SIZE ERROR`, a result that is too large loses its first digits, while
a division by zero stops the program.

## Differences from other compilers

- One character of a picture is one Unicode character, not a byte.
- Items without a `VALUE` start as zeros or blanks.
- Calculating with an item that does not contain a number stops the program, as do invalid subscripts and parts.
- All binary items are limited to the digits of their picture, including `COMP-5`.
- The length of a group with `DEPENDING ON` is always its largest one.
- `ACCEPT` at the end of the input stops the program unless there is `ON EXCEPTION`.
- `FUNCTION RANDOM` produces the same sequence in every run.

## Not supported

Files and reports, `COPY` and `REPLACE`, `ALTER`, `DECLARATIVES`, `RENAMES`,
floating-point items, `DECIMAL-POINT IS COMMA`, `P` in pictures, `CORRESPONDING`
except for `MOVE`, dynamic `CALL`, and recursive programs.
