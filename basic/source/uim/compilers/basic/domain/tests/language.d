module uim.compilers.basic.domain.tests.language;

version (unittest):

import uim.compilers.basic.domain.tests.runner;

@safe:

// Printing and expressions
unittest {
  check(run(`PRINT "Hello"; " "; "World"`), "Hello World\n");
  check(run(`PRINT 1; -2; 0.5; 1E20`), " 1 -2  0.5  1E+20 \n");
  check(run(`PRINT "a", "b"`), "a             b\n");
  check(run(`PRINT "abc"; TAB(6); "x"; SPC(2); "y"; TAB(2); "z"`), "abc  x  y\n z\n");
  check(run("PRINT \"a\";\nPRINT \"b\",\nPRINT \"c\""), "ab            c\n");
  check(run(`? 2 + 3 * 4 ^ 2; (2 + 3) * 4; -2 ^ 2; 2 ^ -1; 2 ^ 3 ^ 2`), " 50  20 -4  0.5  64 \n");
  check(run(`PRINT 7 \ 2; -7 MOD 3; 7 / 2; 10 - 3 - 2`), " 3 -1  3.5  5 \n");
  check(run(`PRINT 1 < 2; 1 = 2; NOT 0; 6 AND 3; 6 OR 3; 6 XOR 3; "a" < "b"`), "-1  0 -1  2  7  5 -1 \n");
  check(run(`PRINT &HFF; &O17; 1.5E3`), " 255  15  1500 \n");
  // The same with variables, which cannot be folded
  check(run("a = 7: b = 2: c = -7\nPRINT a \\ b; c MOD 3; a / b; a ^ b; -a; NOT a; a AND b; a OR b; a XOR b"),
    " 3 -1  3.5  49 -7 -8  2  7  5 \n");
}

// Variables
unittest {
  check(run("a% = 2.5: b% = 3.5: PRINT a%; b%"), " 2  4 \n");
  check(run("DIM n AS INTEGER, s AS STRING\nn = 1.7: s = \"x\"\nPRINT n; s"), " 2 x\n");
  check(run("LET x = 1: X = x + 1: PRINT x"), " 2 \n");
  check(run("CONST Pi = 3.14\nCONST Two = Pi * 2\nPRINT Two"), " 6.28 \n");
  check(run("a = 1: b = 2: SWAP a, b: PRINT a; b"), " 2  1 \n");
  check(run("DIM a(3)\na(1) = 5: a(2) = 7: i = 1\nSWAP a(i), a(i + 1): PRINT a(1); a(2)"), " 7  5 \n");
  check(run("DIM a(-1 TO 1, 2) AS STRING\na(-1, 2) = \"x\": PRINT a(-1, 2); a(0, 0); \".\""), "x.\n");
  check(run("a(10) = 3: PRINT a(10)"), " 3 \n");
  check(run("DIM a(2)\na(1) = 9\nREDIM a(5)\nPRINT a(1); a(5)"), " 0  0 \n");
}

// Conditions
unittest {
  check(run("IF 1 THEN PRINT \"y\" ELSE PRINT \"n\""), "y\n");
  check(run("x = 0: IF x THEN PRINT \"y\": PRINT \"z\" ELSE PRINT \"n\": PRINT \"m\""), "n\nm\n");
  check(run("x = 1: y = 0\nIF x THEN IF y THEN PRINT 1 ELSE PRINT 2"), " 2 \n");
  enum source = "x = %\nIF x = 1 THEN\n PRINT \"one\"\nELSEIF x = 2 THEN\n PRINT \"two\"\nELSE\n PRINT \"many\"\nEND IF";
  import std.array : replace;

  check(run(source.replace("%", "1")), "one\n");
  check(run(source.replace("%", "2")), "two\n");
  check(run(source.replace("%", "3")), "many\n");

  enum select = "FOR i = 1 TO 9\nSELECT CASE i\nCASE 1, 3: PRINT \"a\";\nCASE 4 TO 6: PRINT \"b\";\n"
    ~ "CASE IS > 8\nPRINT \"c\";\nCASE ELSE\nPRINT \"-\";\nEND SELECT\nNEXT";
  check(run(select), "a-abbb--c");
  check(run("SELECT CASE \"m\"\nCASE \"a\" TO \"k\": PRINT 1\nCASE \"l\" TO \"z\": PRINT 2\nEND SELECT"), " 2 \n");
}

// Loops
unittest {
  check(run("FOR i = 1 TO 3: PRINT i;: NEXT i: PRINT i"), " 1  2  3  4 \n");
  check(run("FOR i = 3 TO 1 STEP -1: PRINT i;: NEXT"), " 3  2  1 ");
  check(run("s = -2: FOR i = 5 TO 1 STEP s: PRINT i;: NEXT"), " 5  3  1 ");
  check(run("FOR i = 1 TO 0: PRINT i: NEXT: PRINT \"done\""), "done\n");
  check(run("n = 2: FOR i = 1 TO n: n = 5: PRINT i;: NEXT"), " 1  2 ");
  check(run("i = 3: FOR i = i TO i + 1: PRINT i;: NEXT"), " 3  4 ");
  check(run("FOR i = 1 TO 2\nFOR j = 1 TO 2\nPRINT i * 10 + j;\nNEXT j, i\nPRINT \"x\""), " 11  12  21  22 x\n");
  check(run("FOR i% = 1 TO 2.4\nPRINT i%;\nNEXT"), " 1  2 ");
  check(run("WHILE i < 3: i = i + 1: WEND: PRINT i"), " 3 \n");
  check(run("DO: i = i + 1: LOOP UNTIL i = 4: PRINT i"), " 4 \n");
  check(run("DO: i = i + 1: LOOP WHILE i < 4: PRINT i"), " 4 \n");
  check(run("DO UNTIL i = 4: i = i + 1: LOOP: PRINT i"), " 4 \n");
  check(run("DO\ni = i + 1\nFOR j = 1 TO 9\nIF j = 2 THEN EXIT DO\nNEXT\nLOOP\nPRINT i; j"), " 1  2 \n");
}

// Jumps
unittest {
  check(run("10 PRINT \"a\"\n20 GOTO 40\n30 PRINT \"b\"\n40 PRINT \"c\""), "a\nc\n");
  check(run("10 I = I + 1\n20 IF I < 3 THEN 10\n30 PRINT I"), " 3 \n");
  check(run("GOSUB show: GOSUB show: END\nshow: PRINT \"x\";: RETURN"), "xx");
  check(run("FOR i = 0 TO 3\nON i GOSUB one, two\nNEXT\nEND\none: PRINT 1;: RETURN\ntwo: PRINT 2;: RETURN"),
    " 1  2 ");
  check(run("ON 2 GOTO 10, 20\n10 PRINT 1\n20 PRINT 2"), " 2 \n");
  // Leaving a loop with GOTO must not disturb later loops
  check(run("FOR k = 1 TO 2\nFOR i = 1 TO 5\nIF i = 2 THEN GOTO out\nNEXT\nout:\nPRINT i;\nNEXT"), " 2  2 ");
}

// Procedures
unittest {
  check(run("PRINT Fact(5)\nFUNCTION Fact(n)\nIF n <= 1 THEN\nFact = 1\nELSE\nFact = n * Fact(n - 1)\nEND IF\nEND FUNCTION"),
    " 120 \n");
  check(run("x = 1\nShow 5, \"a\"\nCALL Show(6, \"b\")\nPRINT x\nSUB Show(n, s$)\nx = n\nPRINT x; s$\nEND SUB"),
    " 5 a\n 6 b\n 1 \n");
  check(run("DIM SHARED total\nAdd 2: Add 3: PRINT total\nSUB Add(n)\ntotal = total + n\nEND SUB"), " 5 \n");
  check(run("total = 1\nAdd 2: PRINT total\nSUB Add(n)\nSHARED total\ntotal = total + n\nEND SUB"), " 3 \n");
  check(run("DIM a(3)\nFill a(), 7\nPRINT a(0); a(3)\nSUB Fill(v(), x)\nFOR i = 0 TO 3: v(i) = x: NEXT\nEND SUB"),
    " 7  7 \n");
  check(run("PRINT Name$(1); Name$(2)\nFUNCTION Name$(n)\nIF n = 2 THEN EXIT FUNCTION\nName$ = \"one\"\nEND FUNCTION"),
    "one\n");
  // Arguments are passed by value and locals start fresh in every call
  check(run("a = 1: Inc a: Inc a: PRINT a\nSUB Inc(n)\nn = n + 1: k = k + 1: PRINT n; k\nEND SUB"),
    " 2  1 \n 2  1 \n 1 \n");
  check(run("DIM a(1): DIM b(1): a(0) = 1: b(0) = 2\nPRINT First(a(), First(b(), 0))\n"
      ~ "FUNCTION First(v(), n)\nFirst = v(0) * 10 + n\nEND FUNCTION"), " 30 \n");
  check(run("PRINT Answer\nFUNCTION Answer\nAnswer = 42\nEND FUNCTION"), " 42 \n");
  check(run("PRINT F(3)\nFUNCTION F(n)\nDIM t(n)\nt(n) = n\nIF n > 0 THEN x = F(n - 1)\nF = t(n) + x\nEND FUNCTION"),
    " 6 \n");
}

// Data and input
unittest {
  check(run("READ a, b$, c$\nPRINT a; b$; c$\nDATA 1, two words , \"x, y\""), " 1 two wordsx, y\n");
  check(run("RESTORE second: READ a: PRINT a\nDATA 1\nsecond: DATA 2"), " 2 \n");
  check(run("READ a: RESTORE: READ b: PRINT a; b\nDATA -4, 5"), "-4 -4 \n");
  check(run("INPUT \"Name\"; n$\nINPUT \"Age: \", a%\nPRINT n$; a%", ["Ann", "42"]), "Name? Age: Ann 42 \n");
  check(run("INPUT a, b\nPRINT a + b", ["1", "x,2", "1,2"]), "? ?Redo from start\n? ?Redo from start\n?  3 \n");
  check(run("DIM a(3)\nINPUT i, a(i)\nPRINT a(2)", ["2, 9"]), "?  9 \n");
  check(run("LINE INPUT \"> \"; l$\nPRINT l$", ["a, \"b\""]), "> a, \"b\"\n");
}

// Built-in functions
unittest {
  check(run(`PRINT ABS(-2); SGN(-3); INT(-1.5); FIX(-1.5); CINT(1.5); SQR(9)`), " 2 -1 -2 -1  2  3 \n");
  check(run(`PRINT SIN(0); COS(0); TAN(0); ATN(0); EXP(0); LOG(1)`), " 0  1  0  0  1  0 \n");
  check(run(`PRINT LEFT$("hello", 2); RIGHT$("hello", 3); MID$("hello", 2, 3); MID$("hello", 4); LEFT$("a", 9)`),
    "helloellloa\n");
  check(run(`PRINT LEN("äöü"); MID$("äöü", 2, 1); RIGHT$("äöü", 1); ASC("ä"); CHR$(228)`), " 3 öü 228 ä\n");
  check(run(`PRINT UCASE$("abc"); LCASE$("ABC"); "["; TRIM$(" x "); LTRIM$(" x "); RTRIM$(" x "); "]"`),
    "ABCabc[xx  x]\n");
  check(run(`PRINT INSTR("hello", "l"); INSTR(4, "hello", "l"); INSTR("hello", "z"); INSTR("äbc", "c")`),
    " 3  4  0  3 \n");
  check(run(`PRINT STRING$(3, "*"); STRING$(2, 65); SPACE$(2); "|"; HEX$(255); OCT$(8); HEX$(-1)`),
    "***AA  |FF10FFFFFFFF\n");
  check(run(`PRINT STR$(5); STR$(-5); VAL("12abc"); VAL("x"); VAL(" -1.5e2")`), " 5-5 12  0 -150 \n");
  check(run("a = RND: b = RND(0): PRINT a = b; a >= 0 AND a < 1"), "-1 -1 \n");
  check(run("RANDOMIZE 7: a = RND: RANDOMIZE 7: PRINT a = RND"), "-1 \n");
  check(run("PRINT TIMER"), " 42 \n");
}

// Layout: comments, line endings, separators, missing final newline
unittest {
  check(run("REM comment: PRINT 1\r\nPRINT 2 ' trailing\r\n::PRINT 3"), " 2 \n 3 \n");
  check(run("IF 1 THEN ' comment\nPRINT 1\nENDIF"), " 1 \n");
  check(run(""), "");
}
