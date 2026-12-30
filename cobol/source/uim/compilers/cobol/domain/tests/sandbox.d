module uim.compilers.cobol.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import std.exception : collectException;
import uim.compilers.cobol.domain;
import uim.compilers.cobol.domain.tests.runner;

@safe:

private enum data = "01 N PIC 9(3) VALUE 0. 01 A PIC X(3) VALUE 'abc'. 01 G. 05 T PIC 9 OCCURS 3 INDEXED BY X.
  01 R REDEFINES G PIC X(3). 01 L PIC X(60000). 01 B PIC S9(9) COMP. 01 D. 05 E PIC 9 OCCURS 1 TO 5 DEPENDING ON N.";

private void fails(string statements, string message, uint line = 5, string[] input = null) {
  auto error = collectException!CobolRuntimeException(run(data, statements, input));
  assert(error !is null, statements);
  assert(error.msg.canFind(message), statements ~ "\n" ~ error.msg);
  assert(error.sourceLine == line, statements);
}

private void exceeds(string source, string message) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  auto error = collectException!LimitExceededException(run(source, null, limits));
  assert(error !is null, source);
  assert(error.msg.canFind(message), source ~ "\n" ~ error.msg);
}

// Runtime errors carry the source line
unittest {
  fails("DIVIDE 1 BY N GIVING N.", "Division by zero");
  fails("COMPUTE B = 9999999999999999999 ** 2.", "too large");
  fails("DISPLAY T(N).", "The subscript 0 of 'T' is outside of 1 to 3");
  fails("SET X TO 4\nDISPLAY T(X).", "The subscript 4", 6);
  fails("MOVE 9 TO N DISPLAY E(1).", "The size 9 of the table 'E'");
  fails("DISPLAY A(4:1).", "The part 4:1 is outside of the 3 characters");
  fails("DISPLAY A(1:N).", "The part 1:0");
  fails("MOVE 'x' TO R ADD 1 TO T(1).", "'T' does not contain a number");
  fails("MOVE A TO N.", "The text 'abc' is not a number");
  fails("ACCEPT N.", "Reading past the end of the input");
  fails("ACCEPT N.", "The input 'x' is not a number", 5, ["x"]);
  fails("DISPLAY FUNCTION SQRT(-1).", "The function SQRT has no result");
  fails("INSPECT A REPLACING ALL 'a' BY 'xy'.", "cannot replace 1 characters by 2");
}

// Subprograms
unittest {
  enum head = "ID DIVISION. PROGRAM-ID. M. DATA DIVISION. WORKING-STORAGE SECTION. 01 A PIC X.\n";
  enum sub = "END PROGRAM M. ID DIVISION. PROGRAM-ID. S. DATA DIVISION. LINKAGE SECTION. 01 P PIC X(3). 01 Q PIC X.\n";
  string message(string source) {
    return collectException!CobolRuntimeException(run(source)).msg;
  }

  assert(message(head ~ "PROCEDURE DIVISION. CALL 'S' USING A. " ~ sub ~ "PROCEDURE DIVISION USING P. DISPLAY P.")
      .canFind("has 1 characters instead of 3"));
  assert(message(head ~ "PROCEDURE DIVISION. CALL 'S' USING 'abc'. " ~ sub ~ "PROCEDURE DIVISION USING P. DISPLAY Q.")
      .canFind("'Q' is not an argument"));
  assert(message(head ~ "PROCEDURE DIVISION. CALL 'S' USING 'abc'. " ~ sub
      ~ "PROCEDURE DIVISION USING P. CALL 'S' USING P.").canFind("already running"));
}

// Limits
unittest {
  exceeds(program("", "A. GO TO A."), "too many steps");
  exceeds(program("", "PERFORM UNTIL 1 = 2 CONTINUE END-PERFORM."), "too many steps");
  exceeds(program("", "PERFORM 9999999999 TIMES CONTINUE END-PERFORM."), "too many steps");
  exceeds(program("", "PERFORM UNTIL 1 = 2 DISPLAY 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' END-PERFORM."), "printed too much");
  exceeds(program("", "A. PERFORM A."), "nested PERFORM");
  exceeds(program("01 A PIC X(3000000).", "STOP RUN."), "too much memory");
  exceeds(program("01 A PIC X(900000).", "DISPLAY FUNCTION LENGTH(FUNCTION CONCATENATE(A A))."), "text is too long");
  // Expensive statements count as many steps
  foreach (statement; ["MOVE A TO B", "INSPECT A REPLACING ALL SPACES BY 'x'", "INITIALIZE A", "IF A = B CONTINUE END-IF",
      "SORT T DESCENDING KEY K", "MOVE FUNCTION REVERSE(A) TO B", "STRING A DELIMITED BY 'x' INTO B",
      "UNSTRING A DELIMITED BY 'x' INTO B"]) {
    exceeds(program("01 A. 05 F PIC X(500000). 01 B PIC X(500000). 01 G. 05 T OCCURS 100000. 10 K PIC 9.",
      "PERFORM UNTIL 1 = 2 " ~ statement ~ " END-PERFORM."), "too many steps");
  }
}

// The host can abort a running program
unittest {
  MachineHost host;
  host.write = (const(char)[] text) {};
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto machine = VirtualMachine(compileCobol(program("", "A. GO TO A.")).bytecode, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(machine.run()).msg == "Timeout");
}
