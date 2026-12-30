/// Details of the language that are easy to get wrong.
module uim.compilers.cobol.domain.tests.details;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import uim.compilers.cobol.domain;
import uim.compilers.cobol.domain.tests.runner;

@safe:

// Source format
unittest {
  enum head = "       ID DIVISION.\n       PROGRAM-ID. T.\n       PROCEDURE DIVISION.\n";
  check(run(head ~ "           DISPLAY \"" ~ "a".replicate(52) ~ "\n      -    \"bc\"."), "a".replicate(52) ~ "bc\n");
  check(run(head ~ "           DISPLAY 1\n      D    DISPLAY 2\n      /    DISPLAY 3\n           DISPLAY 4."), "1\n4\n");
  check(run(">>SOURCE FORMAT FREE\nid division.\nprogram-id. t.\nprocedure division. *> note\ndisplay 'a *> b'."), "a *> b\n");
  check(run("ID DIVISION.\r\nPROGRAM-ID. T.\r\nPROCEDURE DIVISION.\r\nDISPLAY 1.\r\n"), "1\n");
  check(run("", "DISPLAY X'41' 'it''s' \"say \"\"hi\"\"\"."), "Ait'ssay \"hi\"\n");
}

// Moves between categories
unittest {
  enum data = "01 A PIC X(4). 01 N PIC 9(2)V9. 01 S PIC S9(2)V9. 01 P PIC S9(3) COMP-3. 01 B PIC S9(3) COMP. 01 E PIC -ZZ9.9.
    01 L PIC S9(2) SIGN TRAILING SEPARATE. 01 F PIC S9(2) SIGN LEADING. 01 G. 05 G1 PIC 9(2). 05 G2 PIC X(2).\n";
  check(run(data, "MOVE -12.3 TO S MOVE S TO N P B E L F A DISPLAY N ' ' P ' ' B ' ' E ' ' L ' ' F ' ' A '|'."),
    "12.3 -012 -012 - 12.3 -12 -12 123 |\n");
  check(run(data, "MOVE -1234 TO P MOVE 1234 TO B DISPLAY P B."), "-234+234\n");
  check(run(data, "MOVE LOW-VALUES TO A IF A = LOW-VALUES AND A < SPACES DISPLAY 'low'. MOVE HIGH-VALUES TO A
     IF A > 'zzzz' DISPLAY 'high'."), "low\nhigh\n");
  check(run(data, "MOVE '7' TO G DISPLAY G '|' IF G1 IS NOT NUMERIC DISPLAY 'text'."), "7   |\ntext\n");
  check(run(data, "MOVE -0.04 TO E DISPLAY E MOVE 999.99 TO E DISPLAY E."), "   0.0\n 999.9\n");
  check(run(data, "MOVE ZEROS TO A N DISPLAY A N MOVE ALL '12' TO A DISPLAY A MOVE QUOTE TO A DISPLAY A."),
    "000000.0\n1212\n\"\"\"\"\n");
}

// Parts of items
unittest {
  enum data = "01 A PIC X(6) VALUE 'abcdef'. 01 I PIC 9 VALUE 2. 01 D PIC 9(8) VALUE 20261231.";
  check(run(data, "MOVE 'XY' TO A(I + 1:2) DISPLAY A MOVE A(1:3) TO A(2:3) DISPLAY A DISPLAY D(5:2) '/' D(7:)."),
    "abXYef\naabXef\n12/31\n");
  check(run(data, "MOVE A(1:2) TO A(3:2) A(5:2) DISPLAY A MOVE SPACES TO A(I:) DISPLAY A '|'."), "ababab\na     |\n");
}

// Rounding, precision and several receivers
unittest {
  enum data = "01 A PIC S9(3)V9 VALUE 1. 01 B PIC S9(3) VALUE 2. 01 C PIC S9(3)V99 VALUE 3. 01 Q PIC 99. 01 R PIC S99.";
  check(run(data, "COMPUTE A ROUNDED B C ROUNDED = 7.456 DISPLAY A B C COMPUTE B ROUNDED = -2.5 DISPLAY B."),
    "+007.5+007+007.46\n-003\n");
  check(run(data, "SUBTRACT 1 FROM A B ROUNDED C DISPLAY A B C MULTIPLY 2 BY B C DISPLAY B C DIVIDE 4 INTO B C DISPLAY B C."),
    "+000.0+001+002.00\n+002+004.00\n+000+001.00\n");
  check(run(data, "DIVIDE -17 BY 5 GIVING Q REMAINDER R DISPLAY Q R DIVIDE 5 INTO 17 GIVING Q REMAINDER R DISPLAY Q R."),
    "03-02\n03+02\n");
  check(run(data, "COMPUTE A = 2 ** 0.5 COMPUTE C = 2 ** -1 COMPUTE B = 0 ** 0 DISPLAY A C B."), "+001.4+000.50+001\n");
  // One receiver fails, the other one is changed
  check(run(data, "COMPUTE Q A = 100 ON SIZE ERROR DISPLAY 'error' END-COMPUTE DISPLAY Q A."), "error\n00+100.0\n");
  // An operand that is also the result
  check(run(data, "MOVE 17 TO Q DIVIDE Q BY 5 GIVING Q REMAINDER R DISPLAY Q R."), "03+02\n");
}

// Control flow
unittest {
  enum data = "01 I PIC 9 VALUE 0. 01 J PIC 9. 01 K PIC 9.";
  check(run(data, "PERFORM VARYING I FROM 1 BY 1 UNTIL I > 2 AFTER J FROM I BY 1 UNTIL J > 2 AFTER K FROM 1 BY 1 UNTIL K > 1
     DISPLAY I J K ' ' NO ADVANCING END-PERFORM."), "111 121 221 ");
  check(run(data, "A. ADD 1 TO I IF I < 3 GO TO A END-IF DISPLAY I. B. GO TO C D DEPENDING ON J. DISPLAY 'none'.
     C. DISPLAY 'c'. D. DISPLAY 'd'."), "3\nnone\nc\nd\n");
  check(run(data, "PERFORM A THRU A-EXIT DISPLAY 'end' STOP RUN. A. IF I = 0 GO TO A-EXIT. DISPLAY 'skipped'. A-EXIT. EXIT."),
    "end\n");
  // A performed section includes its paragraphs, falling through does not return
  check(run(data, "M SECTION. PERFORM S. DISPLAY 'back'. S SECTION. DISPLAY 's'. P. DISPLAY 'p'."), "s\np\nback\ns\np\n");
  check(run(data, "PERFORM 2 TIMES PERFORM 2 TIMES ADD 1 TO I IF I = 1 EXIT PERFORM END-IF END-PERFORM DISPLAY I END-PERFORM."),
    "1\n3\n");
}

// Conditions
unittest {
  enum data = "01 A PIC 9 VALUE 3. 01 X PIC X VALUE 'm'. 88 VOWEL VALUES 'a' 'e' 'i'. 88 MIDDLE VALUE 'k' THRU 'p'.
    01 T. 05 E PIC 9 OCCURS 2 VALUE 1. 88 ONE VALUE 1.\n";
  static string yes(string condition) {
    return run(data, "IF " ~ condition ~ " DISPLAY 'y' ELSE DISPLAY 'n'.");
  }

  foreach (condition; ["MIDDLE", "NOT VOWEL", "ONE(2)", "NOT VOWEL AND MIDDLE OR A = 9", "A = 1 OR 2 OR 3",
      "A NOT = 1 AND NOT = 2", "A > 1 AND A < 5 AND ONE(1)", "(A > 5 OR MIDDLE) AND NOT (A = 5)", "A IS >= 3", "3 = A",
      "FUNCTION MOD(A 2) = 1", "X IS ALPHABETIC-LOWER", "X IS NOT ALPHABETIC-UPPER", "A - 3 IS ZERO", "- A < 0"]) {
    assert(yes(condition) == "y\n", condition);
  }
  foreach (condition; ["VOWEL", "ONE(1) AND A = 4", "A = 1 OR 2", "A > 1 AND < 3", "NOT (MIDDLE OR VOWEL)", "X = 'M'"]) {
    assert(yes(condition) == "n\n", condition);
  }
}

// Tables with several dimensions and keys
unittest {
  check(run("01 G. 05 R OCCURS 2. 10 C OCCURS 3. 15 V PIC 9. 01 I PIC 9. 01 J PIC 9.",
    "PERFORM VARYING I FROM 1 BY 1 UNTIL I > 2 AFTER J FROM 1 BY 1 UNTIL J > 3 COMPUTE V(I J) = I * J END-PERFORM
     DISPLAY G DISPLAY R(2) DISPLAY LENGTH OF G."), "123246\n246\n6\n");
  enum data = "01 T. 05 E OCCURS 4 INDEXED BY X ASCENDING KEY A DESCENDING KEY B. 10 A PIC S9. 10 B PIC X. 10 C PIC 9.";
  enum fill = "MOVE '1b2' TO E(1) MOVE '0a1' TO E(2) MOVE '1c3' TO E(3) MOVE '1b4' TO E(4) SUBTRACT 1 FROM A(2) ";
  // Equal keys keep their order, negative numbers come first
  check(run(data, fill ~ "SORT E ASCENDING KEY A DESCENDING KEY B DISPLAY C(1) C(2) C(3) C(4)."), "1324\n");
  check(run(data, fill ~ "SORT E ASCENDING KEY A DESCENDING KEY B SEARCH ALL E AT END DISPLAY 'none'
     WHEN B(X) = 'c' AND A(X) = 1 DISPLAY C(X) END-SEARCH."), "3\n");
}

// STRING, UNSTRING and INSPECT
unittest {
  enum data = "01 A PIC X(8) VALUE 'aXbXXc'. 01 B PIC X(2). 01 C PIC X(2). 01 D PIC X(2) VALUE '--'. 01 N PIC 9 VALUE 0.
    01 M PIC 9 VALUE 0. 01 V PIC S9(3).\n";
  check(run(data, "UNSTRING A DELIMITED BY 'XX' OR 'X' INTO B C D DISPLAY B C D '|'."), "a b c |\n");
  check(run(data, "UNSTRING '12;-5' DELIMITED BY ';' INTO N V D DISPLAY N V D."), "2-005--\n");
  check(run(data, "MOVE 9 TO N UNSTRING A INTO B WITH POINTER N ON OVERFLOW DISPLAY 'over' END-UNSTRING DISPLAY B '|'."),
    "over\n  |\n");
  check(run(data, "INSPECT A TALLYING N FOR LEADING 'a' M FOR ALL 'X' AFTER INITIAL 'b' DISPLAY N M."), "12\n");
  check(run(data, "INSPECT A REPLACING CHARACTERS BY '.' BEFORE INITIAL 'b' DISPLAY A INSPECT A REPLACING LEADING '.' BY '#'
     DISPLAY A."), "..bXXc  \n##bXXc  \n");
  check(run(data, "STRING 'ab' DELIMITED BY SIZE 'cd ef' DELIMITED BY SPACE INTO A DISPLAY A."), "abcdXc  \n");
}

// Programs keep their data between calls, and can pass on their arguments
unittest {
  check(run("PROGRAM-ID. M. DATA DIVISION. WORKING-STORAGE SECTION. 01 G. 05 A PIC 9 VALUE 1. 05 B PIC 9 VALUE 2.
     PROCEDURE DIVISION. CALL 'S' USING G CALL 'S' USING G DISPLAY G GOBACK. END PROGRAM M.
     PROGRAM-ID. S. DATA DIVISION. WORKING-STORAGE SECTION. 01 N PIC 9 VALUE 0. LINKAGE SECTION. 01 P. 05 X PIC 9. 05 Y PIC 9.
     PROCEDURE DIVISION USING P. ADD 1 TO N DISPLAY N CALL 'U' USING Y EXIT PROGRAM. END PROGRAM S.
     PROGRAM-ID. U. DATA DIVISION. LINKAGE SECTION. 01 Z PIC 9. PROCEDURE DIVISION USING Z. PERFORM Q. Q. ADD 1 TO Z."),
    "1\n2\n16\n");
}

// The listing names items, paragraphs and lines
unittest {
  const listing = disassemble(compileCobol(program("01 N PIC 9.", "MAIN.\nADD 1 TO N.\nPERFORM MAIN.")).bytecode);
  foreach (part; ["MAIN:", "loadItem          N", "pushNumber        1", "storeItem         N", "perform", "    5  "]) {
    assert(listing.canFind(part), listing);
  }
}
