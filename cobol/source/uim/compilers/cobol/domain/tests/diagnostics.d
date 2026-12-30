module uim.compilers.cobol.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind, startsWith;
import std.array : replicate;
import uim.compilers.cobol.domain.tests.runner;

@safe:

private void reports(string source, string message, size_t line = __LINE__) {
  const errors = errorsOf(source);
  assert(errors.canFind(message), source ~ "\n" ~ errors);
}

private void dataReports(string data, string message) {
  reports(program(data, "STOP RUN."), message);
}

private void codeReports(string statements, string message) {
  reports(program("01 N PIC 9(3). 01 A PIC X(3). 01 G. 05 T PIC 9 OCCURS 3. 05 U PIC X. 88 C VALUE 'c'.", statements),
    message);
}

// Syntax
unittest {
  reports("", "The program is empty");
  reports("DISPLAY 1.", "Expected PROGRAM-ID instead of 'DISPLAY'");
  codeReports("DISPLAY 1", "Expected a statement or '.' instead of the end of the program");
  codeReports("DISPLAY.", "4:8: error: Expected a value instead of '.'");
  codeReports("IF N = 1 DISPLAY 1 END-IF END-IF.", "There is no open statement for END-IF");
  codeReports("IF N DISPLAY 1.", "'N' is not a condition-name");
  codeReports("PERFORM UNTIL N = 1 ADD 1 TO N.", "Expected END-PERFORM");
  codeReports("OPEN INPUT F.", "Files are not supported");
  codeReports("ALTER X.", "The statement ALTER is not supported");
  codeReports("MOVE 1 TO COUNT-X MOVE 2 TO MOVE.", "'MOVE' is a reserved word");
  codeReports("DISPLAY FUNCTION FOO(1).", "The function FOO is not supported");
  codeReports("DISPLAY FUNCTION MOD(1).", "wrong number of arguments");
  // Both sentences are reported
  codeReports("MOVE 1.\nADD 1.", "4:7: error: Expected TO instead of '.'\n5:6: error: Expected TO or GIVING instead of '.'");
  codeReports("COMPUTE N = " ~ "(".replicate(10_000) ~ "1.", "nested too deeply");
  codeReports("IF N = 1 ".replicate(10_000) ~ ".", "nested too deeply");
  codeReports("COMPUTE N = " ~ "- ".replicate(10_000) ~ "N.", "nested too deeply");
}

// Data items
unittest {
  dataReports("01 A.", "The item 'A' needs a picture");
  dataReports("01 A PIC Q.", "2:1: error: Unexpected character 'Q' in the picture");
  dataReports("01 A PIC 9(40).", "more than 31 digits");
  dataReports("01 A PIC 9 VALUE 'x'.", "has to be a number");
  dataReports("01 A PIC X VALUE 1.", "has to be a text");
  dataReports("01 A PIC X VALUE 'ab'.", "warning: The value is longer");
  dataReports("01 A PIC 9 VALUE 10.", "warning: The value does not fit");
  dataReports("05 A PIC X.", "The level number does not belong");
  dataReports("88 A VALUE 1.", "needs a data item in front of it");
  dataReports("66 A RENAMES B.", "RENAMES is not supported");
  dataReports("01 A PIC X. 01 B REDEFINES C PIC X.", "REDEFINES needs an item");
  dataReports("01 G. 05 A PIC X. 05 B REDEFINES A PIC X(2).", "larger than the one it redefines");
  dataReports("01 A COMP-1.", "Floating-point items are not supported");
  dataReports("01 A PIC X OCCURS 3.", "cannot have the level 1");
  dataReports("01 A PIC X COMP.", "needs a picture for a number");
  dataReports("01 A PIC X(99999999). 01 B PIC X(99999999).", "larger than 100,000,000");
  dataReports("01 A. 02 B OCCURS 99999999. 03 C OCCURS 99999999. 04 D PIC X(9).", "larger than 100,000,000");
  dataReports("01 VALUE PIC X. ", "Expected a literal");
}

// Meaning
unittest {
  codeReports("DISPLAY X.", "4:9: error: The data item 'X' does not exist");
  codeReports("DISPLAY C.", "is a condition-name");
  codeReports("ADD 1 TO A.", "'A' is not a numeric item");
  codeReports("COMPUTE N = A + 1.", "'A' is not a numeric item");
  codeReports("MOVE SPACES TO N.", "cannot be moved to the numeric item");
  codeReports("MOVE 'abc' TO N.", "The text is not a number");
  codeReports("DISPLAY T.", "'T' needs a subscript");
  codeReports("DISPLAY N(1).", "'N' needs no subscript");
  codeReports("DISPLAY T(4).", "The subscript 4 is outside of 1 to 3");
  codeReports("PERFORM X.", "The paragraph 'X' does not exist");
  codeReports("EXIT PERFORM.", "needs an inline PERFORM");
  codeReports("CALL 'X'.", "The program 'X' does not exist");
  codeReports("X. DISPLAY 1. X. DISPLAY 2.", "The name 'X' exists twice");
  codeReports("SEARCH T WHEN N = 1 DISPLAY 1.", "INDEXED BY");
  codeReports("SORT T.", "SORT needs a key");
  codeReports("SET C TO FALSE.", "no WHEN SET TO FALSE");
  codeReports("IF SPACES = ZEROS DISPLAY 1.", "The comparison needs a data item");
  codeReports("MOVE CORRESPONDING N TO G.", "needs two groups");
  reports(program("01 A. 05 X PIC 9. 01 B. 05 X PIC 9.", "DISPLAY X."), "ambiguous");
  assert(errorsOf(program("01 A. 05 X PIC 9. 01 B. 05 X PIC 9.", "DISPLAY X OF B.")) == "");
}

// Short sources that would need huge amounts of code
unittest {
  codeReports("IF N" ~ " + 1 - N".replicate(3_000) ~ " = 1" ~ " OR 2".replicate(3_000) ~ " DISPLAY 1.", "too large");
}
