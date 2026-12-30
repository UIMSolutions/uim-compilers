# Supported Fortran

A subset of Fortran 90 to 2008 in free form. Keywords and names are not
case-sensitive and keywords are not reserved.

## Statements

| Topic | Supported |
|---|---|
| Program units | `PROGRAM`, `CONTAINS`, `SUBROUTINE`, `FUNCTION` with `RESULT`, `RECURSIVE`, `PURE`, external procedures |
| Modules | `MODULE` with variables, constants and procedures, `USE` with `ONLY` and new names, `PRIVATE`, `PUBLIC` |
| Types | `INTEGER`, `REAL`, `DOUBLE PRECISION`, `LOGICAL`, `CHARACTER` with `LEN=n`, `LEN=*` and `LEN=:` |
| Attributes | `PARAMETER`, `DIMENSION`, `ALLOCATABLE`, `INTENT`, `SAVE`; `IMPLICIT NONE` and implicit types |
| Conditions | `IF` on one line, `IF`/`ELSE IF`/`ELSE`/`END IF`, `SELECT CASE` with values and ranges |
| Loops | `DO` with a variable, `DO WHILE`, endless `DO`, `DO 10 ... 10 CONTINUE`, `EXIT` and `CYCLE` with construct names |
| Jumps | `GOTO`, `RETURN`, `STOP`, `ERROR STOP` |
| Output | `PRINT`, `WRITE` to `*` or a string, `ADVANCE='NO'`, implied `DO` |
| Input | `READ` from `*` or a string with the formats `*` and `'(A)'`, `IOSTAT` |
| Arrays | Up to 7 dimensions, own lower bounds, `ALLOCATE`, `DEALLOCATE`, constructors, whole-array expressions, sections such as `a(2:5)`, `a(:, j)`, `a(::2)` and `a([1, 3])` |
| Built-in subroutines | `RANDOM_NUMBER`, `RANDOM_SEED()`, `CPU_TIME`, `SYSTEM_CLOCK` |

Formats: `I F E D ES G A L X T / :`, literals, repeat counts, groups and `*( )`.

## Functions

- Numbers: `ABS ACOS AINT ANINT ASIN ATAN ATAN2 CEILING COS COSH DIM EXP FLOOR INT LOG LOG10 MAX MIN MOD MODULO NINT REAL SIGN SIN SINH SQRT TAN TANH`
- Bits: `BTEST IAND IEOR IOR ISHFT NOT`
- Strings: `ACHAR ADJUSTL ADJUSTR CHAR IACHAR ICHAR INDEX LEN LEN_TRIM REPEAT TRIM`
- Arrays: `ALL ALLOCATED ANY COUNT DOT_PRODUCT LBOUND MAXVAL MINVAL PRODUCT SIZE SUM UBOUND`
- Other: `EPSILON HUGE KIND MERGE SELECTED_INT_KIND SELECTED_REAL_KIND TINY`

Older names such as `DSQRT`, `DBLE` and `MAX0` work as well.

## Differences from other compilers

- All kinds of `INTEGER` and `REAL` have 64 bits. Kinds are accepted, but have no effect.
- Integer overflow, infinite results, invalid subscripts and substrings always stop the program.
- Variables without a value start as 0, `.FALSE.` or blanks.
- Output with `*` separates values with one blank and shows up to 15 digits.
- `CHARACTER` counts Unicode characters, not bytes.
- Scalar arguments are copied back when a procedure returns. This only makes a
  difference if a procedure changes the same variable in two ways, which
  Fortran forbids.
- Array sections are copied. A procedure works on the copy, which is stored back when it returns.
- Modules have to be in the same source text and in front of their first use.
- `SQRT(4)` and similar calls convert the argument and give a warning.
- `RANDOM_NUMBER` produces the same sequence in every run until `RANDOM_SEED()` is called.

## Not supported

Derived types, pointers, `COMPLEX`,
files, `FORMAT` statements, `INTERFACE`, submodules, functions that
return arrays, `ELEMENTAL`, `WHERE`, optional and keyword arguments, `DATA`,
`COMMON` and fixed-form source. These are reported as errors.
