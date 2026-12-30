module uim.compilers.basic.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import uim.compilers.basic.domain;
import uim.compilers.basic.domain.tests.runner;

@safe:

private void rejects(string source, string message) {
  assert(!compileBasic(source).succeeded, source);
  assert(errorsOf(source).canFind(message), errorsOf(source));
}

unittest {
  check(errorsOf("PRINT 1\nx = \"a\" + 1"), "2:9: error: Type mismatch: '+' combines a string and a number");
  check(errorsOf("x = 1 +\ny = )\nPRINT 1"),
    "1:8: error: Expected an expression but found the end of the line\n"
      ~ "2:5: error: Expected an expression but found ')'");
  check(errorsOf("PRINT x"), "1:7: warning: Variable X is never assigned");

  rejects("PRINT \"abc", "Missing closing quote");
  rejects("PRINT 1 @ 2", "Unexpected character '@'");
  rejects("x = 1E999", "Number out of range");
  rejects("GOTO nowhere", "Undefined label NOWHERE");
  rejects("a: PRINT 1\na: PRINT 2", "Duplicate label A");
  rejects("FOR i = 1 TO 2", "Expected NEXT but found the end of the program (block starts on line 1)");
  rejects("FOR i = 1 TO 2\nNEXT j", "NEXT J does not match FOR I");
  rejects("FOR i = 1 TO 2\nNEXT i, j", "NEXT without matching start");
  rejects("WHILE 1\nNEXT", "Expected WEND but found NEXT");
  rejects("NEXT", "NEXT without matching start");
  rejects("END IF", "END IF without matching start");
  rejects("PRINT 1 ELSE", "ELSE without IF");
  rejects("EXIT FOR", "EXIT FOR outside of a FOR loop");
  rejects("EXIT SUB", "EXIT SUB outside of a SUB");
  rejects("POKE 1, 2", "Unknown statement or SUB POKE");
  rejects("x$ = 1", "Expected a string but found a number");
  rejects("LEN = 1", "cannot be used as a variable");
  rejects("PRINT LEFT$(\"a\")", "LEFT$ needs 2 argument(s)");
  rejects("PRINT MID$(\"a\")", "MID$ needs 2 to 3 argument(s)");
  rejects("DIM a(2)\nPRINT a(1, 2)", "has 1 dimension(s), not 2");
  rejects("DIM a: DIM a", "already declared");
  rejects("CONST a = 1: a = 2", "A is a constant");
  rejects("CONST a = b", "is not constant");
  rejects("SUB a\nEND SUB\nSUB a\nEND SUB", "already in use");
  rejects("SUB a(x)\nEND SUB\na", "A needs 1 argument(s), not 0");
  rejects("SUB a(x())\nEND SUB\na 1", "Expected an array");
  rejects("IF 1 THEN\nSUB a\nEND SUB\nEND IF", "top level");
  rejects("SUB a\nDATA 1\nEND SUB", "DATA is only allowed in the main program");
  rejects("SELECT CASE 1\nCASE ELSE\nCASE 1\nEND SELECT", "CASE ELSE has to be the last case");
}

// Hostile nesting must be rejected instead of overflowing the stack
unittest {
  rejects("x = " ~ "(".replicate(50_000), "too complex");
  rejects("x = " ~ "-".replicate(50_000) ~ "1", "too complex");
  rejects("x = " ~ "NOT ".replicate(50_000) ~ "1", "too complex");
  rejects("x = 1" ~ "+a".replicate(50_000), "too complex");
  rejects("x = 1" ~ "^2".replicate(50_000), "too complex");
  rejects("x = " ~ "a(".replicate(50_000), "too complex");
  rejects("DO\n".replicate(50_000), "nested too deeply");
  rejects("IF 1 THEN ".replicate(50_000), "nested too deeply");
}

// Every prefix of a program is handled without crashing
unittest {
  enum source = "10 DIM a(2, 1 TO 3) AS INTEGER\nDATA 1, \"x\"\nFOR i = 1 TO 3 STEP 2: IF i THEN PRINT TAB(3); \"ä\" ELSE 10\n"
    ~ "NEXT i\nSELECT CASE i\nCASE 1 TO 2, IS > 4\nON i GOSUB 10\nEND SELECT\nSUB s(x())\nEND SUB";
  foreach (i; 0 .. source.length) {
    if ((source[i] & 0xC0) != 0x80) {
      compileBasic(source[0 .. i]);
      compileBasic(source[i .. $]);
    }
  }
}
