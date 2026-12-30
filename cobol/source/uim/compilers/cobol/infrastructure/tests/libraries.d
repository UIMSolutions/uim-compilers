module uim.compilers.cobol.infrastructure.tests.libraries;

version (unittest):

import std.algorithm : canFind;
import std.conv : to;
import uim.compilers.cobol;

@safe:

private enum data = "PROGRAM-ID. T. DATA DIVISION. WORKING-STORAGE SECTION. 01 A PIC X(6) VALUE 'ab'. 01 N PIC S9(3)V9 VALUE -1.5.
  01 I PIC 9(3) VALUE 7. 01 E PIC ZZ9.9. 01 G. 05 T PIC 9(2) OCCURS 3 VALUE 1. 01 K PIC 9 VALUE 2.
  PROCEDURE DIVISION.\n";

private void addThree(ref int number, out string text, const(char)[] suffix) {
  number += 3;
  text = "<" ~ suffix.idup ~ ">";
}

private bool isKnown;

private RunResult run(string source, ExecutionLimits limits = ExecutionLimits.init) {
  auto library = new FunctionLibrary;
  library
    .add(externalFunction!addThree("ADD-THREE"))
    .add(externalFunction!((string text) => "[" ~ text ~ "]")("QUOTE-IT"))
    .add(externalFunction!((double x) => x / 2)("HALF"))
    .add(externalFunction!((byte x) => x)("TINY"))
    .add(externalFunction!((Decimal x) => x)("SAME"))
    .add(externalFunction!(() { isKnown = true; })("REMEMBER"))
    .add(externalFunction!(function string(string text) { throw new Exception("no " ~ text); })("THROWS"))
    .add(externalFunction!(function int() { throw new LimitExceededException("Timeout"); })("TIMEOUT"));
  auto console = new BufferedConsole(null);
  auto result = new RunProgram(new SystemClock, library).run(source, console, limits);
  result.output = console.output;
  return result;
}

private void prints(string statements, string expected, size_t line = __LINE__) {
  const result = run(data ~ statements);
  assert(result.output == expected && result.error.length == 0, line.to!string ~ ": " ~ result.output ~ result.error
      ~ result.diagnostics.to!string);
}

private void rejects(string statements, string message) {
  const result = run(data ~ statements);
  assert(result.status == "compileError" && result.diagnostics[0].message.canFind(message),
    statements ~ result.diagnostics.to!string);
}

// Expressions
unittest {
  prints("DISPLAY FUNCTION QUOTE-IT(A) FUNCTION QUOTE-IT(' x ') FUNCTION QUOTE-IT(N) FUNCTION QUOTE-IT(A)(2:2).",
    "[ab][ x ][-1.5]ab\n");
  prints("COMPUTE N = FUNCTION HALF(N * 4) + 1 DISPLAY N DISPLAY FUNCTION HALF(1).", "-002.0\n0.5\n");
  prints("DISPLAY FUNCTION SAME(12345678901234567890123456789.5).", "12345678901234567890123456789.5\n");
  prints("IF FUNCTION HALF(8) = 4 AND FUNCTION QUOTE-IT(A) = '[ab]' DISPLAY 'yes'.", "yes\n");
  prints("DISPLAY FUNCTION LENGTH(FUNCTION QUOTE-IT(A)).", "4\n");
}

// CALL
unittest {
  prints("CALL 'ADD-THREE' USING I A 'x' DISPLAY I A '|'.", "010<x>   |\n");
  prints("CALL 'ADD-THREE' USING T(K) A(3:3) 'x' DISPLAY G A '|'.", "010401ab<x> |\n");
  prints("CALL 'ADD-THREE' USING BY CONTENT I BY REFERENCE A 'x' DISPLAY I A '|'.", "007<x>   |\n");
  prints("CALL 'ADD-THREE' USING 1 A A DISPLAY A '|'.", "<ab>  |\n");
  prints("CALL 'half' USING 5 RETURNING E DISPLAY E CALL 'HALF' USING 5 GIVING A DISPLAY A '|'.", "  2.5\n2.5   |\n");
  prints("CALL 'QUOTE-IT' USING I GIVING G DISPLAY G '|' CALL 'QUOTE-IT' USING I.", "[7]   |\n");
  isKnown = false;
  prints("CALL 'REMEMBER' DISPLAY 'done'.", "done\n");
  assert(isKnown);
}

// Failures
unittest {
  prints("CALL 'THROWS' USING A RETURNING A ON EXCEPTION DISPLAY 'caught' NOT ON EXCEPTION DISPLAY 'fine' END-CALL
    CALL 'HALF' USING 1 RETURNING N ON EXCEPTION DISPLAY 'caught' NOT ON EXCEPTION DISPLAY 'fine' END-CALL DISPLAY A.",
    "caught\nfine\nab    \n");
  auto result = run(data ~ "DISPLAY 1.\nDISPLAY FUNCTION THROWS(A).");
  assert(result.status == "runtimeError" && result.error == "The D function THROWS failed: no ab" && result.errorLine == 5);
  result = run(data ~ "DISPLAY FUNCTION TINY(128).");
  assert(result.error.canFind("does not fit into the D type byte"), result.error);
  // A limit cannot be caught by the program
  result = run(data ~ "CALL 'TIMEOUT' ON EXCEPTION DISPLAY 'caught' END-CALL.");
  assert(result.status == "limitExceeded" && result.error == "Timeout");
  ExecutionLimits limits;
  limits.maxTextLength = 5;
  assert(run(data ~ "DISPLAY FUNCTION QUOTE-IT('abcd').", limits).status == "limitExceeded");
}

// Checks of the compiler
unittest {
  rejects("CALL 'HALF' RETURNING N.", "HALF(number): number needs 1 arguments instead of 0");
  rejects("CALL 'HALF' USING A RETURNING N.", "'A' is not a numeric item");
  rejects("CALL 'REMEMBER' RETURNING N.", "has no result");
  rejects("DISPLAY FUNCTION ADD-THREE(1 A 'x').", "Use CALL");
  rejects("DISPLAY FUNCTION HALF(1 2).", "wrong number of arguments");
  rejects("COMPUTE N = FUNCTION QUOTE-IT(A).", "does not return a number");
  // Without a library, the functions do not exist
  assert(!(new CompileProgram).compile(data ~ "CALL 'HALF' USING 1.").succeeded);
}

// A COBOL program hides the D function
unittest {
  prints("CALL 'HALF' ON EXCEPTION DISPLAY 'never' NOT ON EXCEPTION DISPLAY 'called' END-CALL. END PROGRAM T.
    PROGRAM-ID. HALF. PROCEDURE DIVISION. DISPLAY 'cobol'.", "cobol\ncalled\n");
}

// The default functions, with published test values
unittest {
  string evaluate(string call) {
    auto console = new BufferedConsole(null);
    const result = new RunProgram(new SystemClock, defaultLibrary)
      .run("PROGRAM-ID. T. PROCEDURE DIVISION. DISPLAY FUNCTION " ~ call ~ ".", console, ExecutionLimits.init);
    return result.error.length ? result.error : console.output;
  }

  assert(evaluate("SHA256('abc')") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\n");
  assert(evaluate("CRC32('123456789')") == "cbf43926\n", evaluate("CRC32('123456789')"));
  assert(evaluate("BASE64-ENCODE('foobar')") == "Zm9vYmFy\n" && evaluate("BASE64-DECODE('Zm9vYg==')") == "foob\n");
  assert(evaluate("BASE64-DECODE('/w==')").canFind("failed"));
  assert(evaluate("GCD(48 18)") == "6\n" && evaluate("HYPOT(3 4)") == "5\n" && evaluate("CBRT(27)") == "3\n");
  assert(evaluate("GCD(-4 6)") == "2\n" && evaluate("GCD(0 0)") == "0\n" && evaluate("CBRT(-8)") == "-2\n");
  assert(evaluate("GCD(-9223372036854775808 0)") == "9223372036854775808\n");

  // Hostile arguments must cause an exception at most, because an Error would end the server
  foreach (item; defaultLibrary.functions) {
    foreach (argument; item.parameters[0].isText
        ? ["''", "'a'", "'='", "'===='", "'ab=c'", "'a==='", "'€'", "'gICA'", "HIGH-VALUES", "LOW-VALUES", "ALL 'ab'"]
        : ["0", "-1", "0.5", "-9223372036854775808", "9999999999999999999999999999999999999"]) {
      evaluate(item.name ~ "(" ~ argument ~ (item.parameters.length > 1 ? ", " ~ argument : "") ~ ")");
    }
  }
  assert(evaluate("URL-ENCODE('a b/ä')") == "a%20b%2F%C3%A4\n");
}
