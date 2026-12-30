module uim.compilers.basic.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.basic.domain;
import uim.compilers.basic.domain.tests.runner;

@safe:

private void fails(string source, string message, uint line, string[] input = null) {
  auto error = collectException!BasicRuntimeException(run(source, input));
  assert(error !is null, source);
  assert(error.msg == message, error.msg);
  assert(error.sourceLine == line, source);
}

private void exceeds(string source, string message) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  auto error = collectException!LimitExceededException(run(source, null, limits));
  assert(error !is null, source);
  assert(error.msg.canFind(message), error.msg);
}

// Runtime errors carry the source line
unittest {
  fails("a = 1\nPRINT a / 0", "Division by zero", 2);
  fails("PRINT 1 \\ 0", "Division by zero", 1);
  fails("PRINT SQR(-1)", "Illegal function call", 1);
  fails("PRINT ASC(\"\")", "Illegal function call", 1);
  fails("PRINT CHR$(55296)", "Illegal function call", 1);
  fails("PRINT MID$(\"a\", 0)", "Illegal function call", 1);
  fails("a% = 3000000000", "Overflow", 1);
  fails("a = 1E300: PRINT a * a", "Overflow", 1);
  fails("DIM a(2)\nPRINT a(3)", "Subscript out of range", 2);
  fails("DIM a(2)\nPRINT a(-1)", "Subscript out of range", 2);
  fails("DIM a(-2)", "Subscript out of range", 1);
  fails("10 DIM a(2)\nGOTO 10", "The array is already dimensioned", 1);
  fails("RETURN", "RETURN without GOSUB", 1);
  fails("GOSUB 10\n10 s\nSUB s\nRETURN\nEND SUB", "RETURN without GOSUB", 4);
  fails("READ a", "Out of DATA", 1);
  fails("READ a\nDATA x", "DATA item 'x' is not a number", 1);
  fails("INPUT a", "Input past the end of the available input", 1);
}

// Limits
unittest {
  exceeds("10 GOTO 10", "too many steps");
  exceeds("DO: LOOP", "too many steps");
  exceeds("10 PRINT \"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"\nGOTO 10", "printed too much");
  exceeds("DIM a(3000000)", "too much memory");
  exceeds("DIM a(2000000000, 2000000000, 2000000000)", "too much memory");
  exceeds("DIM a(-2000000000 TO 2000000000)", "too much memory");
  exceeds("s\nSUB s\nDIM a(10000)\ns\nEND SUB", "too much memory");
  exceeds("s\nSUB s\ns\nEND SUB", "nested calls");
  exceeds("10 GOSUB 10", "nested calls");
  exceeds("a$ = \"x\"\n10 a$ = a$ + a$\nGOTO 10", "string is too long");
  exceeds("a$ = STRING$(2000000000, \"x\")", "string is too long");
  exceeds("PRINT SPC(2000000000)", "string is too long");
  exceeds("10 a$ = SPACE$(60000): GOTO 10", "too many");
}

// Memory of finished calls is available again
unittest {
  check(run("FOR i = 1 TO 500: s: NEXT: PRINT \"ok\"\nSUB s\nDIM a(10000)\na(1) = 1\nEND SUB"), "ok\n");
  check(run("FOR i = 1 TO 500: REDIM a(10000): NEXT: PRINT \"ok\""), "ok\n");
}

// The host can abort a running program
unittest {
  MachineHost host;
  host.write = (const(char)[] text) {};
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto machine = VirtualMachine(compileBasic("10 GOTO 10").bytecode, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(machine.run()).msg == "Timeout");
}
