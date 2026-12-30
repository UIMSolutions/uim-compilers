module uim.compilers.cobol.domain.tests.language;

version (unittest):

import uim.compilers.cobol.domain.tests.runner;

@safe:

// Program structure and formats
unittest {
  check(run("IDENTIFICATION DIVISION.\nPROGRAM-ID. HELLO.\nPROCEDURE DIVISION.\n  DISPLAY \"Hello, COBOL!\".\n  STOP RUN."),
    "Hello, COBOL!\n");
  check(run("000100 IDENTIFICATION DIVISION.\n000200 PROGRAM-ID. HELLO.\n000300* comment\n000400 PROCEDURE DIVISION.\n"
      ~ "000500     DISPLAY 'fixed'."), "fixed\n");
  check(run("id division. program-id. t. author. Ann's team.\nenvironment division. configuration section.\n"
      ~ "source-computer. x86.\ndata division. working-storage section.\n01 x pic 9.\nprocedure division.\ndisplay x."),
    "0\n");
  check(run("", "DISPLAY \"a\" 1 -2.50 \"b\" WITH NO ADVANCING DISPLAY \"c\"."), "a1-2.50bc\n");
}

// MOVE and pictures
unittest {
  check(run("01 A PIC X(5). 01 N PIC 9(3)V99. 01 S PIC S9(3).",
    "MOVE \"abcdefg\" TO A DISPLAY A MOVE \"ab\" TO A DISPLAY A \"|\"
     MOVE 1234.567 TO N DISPLAY N MOVE -5 TO S DISPLAY S MOVE S TO A DISPLAY A \"|\" MOVE -7 TO N DISPLAY N
     MOVE ZERO TO N DISPLAY N MOVE ALL \"xy\" TO A DISPLAY A MOVE \" 42 \" TO S DISPLAY S."),
    "abcde\nab   |\n234.56\n-005\n005  |\n007.00\n000.00\nxyxyx\n+042\n");
  check(run("01 E PIC $$,$$9.99-. 01 D PIC 99/99/9999. 01 Z PIC ZZ9. 01 T PIC XXBXX. 01 B PIC 9(3) BLANK WHEN ZERO.
      01 N PIC S9(5)V99. 01 J PIC X(5) JUSTIFIED RIGHT.",
    "MOVE -1234.5 TO E DISPLAY E MOVE E TO N DISPLAY N MOVE 12312026 TO D DISPLAY D MOVE 7 TO Z DISPLAY \"[\" Z \"]\"
     MOVE \"abcd\" TO T DISPLAY T MOVE 0 TO B DISPLAY \"[\" B \"]\" MOVE \"ab\" TO J DISPLAY J."),
    "$1,234.50-\n-01234.50\n12/31/2026\n[  7]\nab cd\n[   ]\n   ab\n");
  // The source is evaluated once
  check(run("01 I PIC 9 VALUE 2. 01 T. 05 E PIC 9 OCCURS 3 VALUE 0.", "MOVE I TO I E(I) MOVE 3 TO I MOVE E(2) TO E(2) E(I)
     DISPLAY T."), "022\n");
}

// Groups, REDEFINES and usages
unittest {
  check(run("01 G. 05 A PIC X(2) VALUE \"ab\". 05 FILLER PIC X VALUE \"-\". 05 N PIC 9(2) VALUE 7.\n01 H PIC X(3).",
    "DISPLAY G MOVE G TO H DISPLAY H MOVE \"xy+42\" TO G ADD 1 TO N DISPLAY N."), "ab-07\nab-\n43\n");
  check(run("01 D PIC 9(8) VALUE 20261231. 01 P REDEFINES D. 05 Y PIC 9(4). 05 M PIC 99. 05 X PIC 99.",
    "DISPLAY X \".\" M \".\" Y MOVE 1 TO M DISPLAY D."), "31.12.2026\n20260131\n");
  check(run("01 G. 05 B PIC S9(4) COMP VALUE -2. 05 P PIC S9(5)V99 COMP-3 VALUE -12.34. 05 C COMP. 10 K PIC 9(9).
     01 S PIC S9(3) SIGN LEADING SEPARATE VALUE -4. 01 R PIC X(4). 01 I USAGE INDEX.",
    "DISPLAY B P DISPLAY FUNCTION LENGTH(G) DISPLAY LENGTH OF S MOVE S TO R DISPLAY R \"|\" ADD 1 TO B DISPLAY B
     SET I TO 5 DISPLAY I."), "-0002-00012.34\n10\n4\n004 |\n-0001\n+000000005\n");
  check(run("01 A. 05 N PIC 9 VALUE 1. 05 X. 10 K PIC X VALUE \"k\". 01 B. 05 X. 10 K PIC X. 05 N PIC ZZ9.",
    "MOVE CORRESPONDING A TO B DISPLAY B DISPLAY K OF X OF A."), "k  1\nk\n");
  check(run("01 G. 05 A PIC X(2) VALUE \"ab\". 05 FILLER PIC X VALUE \"-\". 05 N PIC 9(2) OCCURS 2 VALUE 7.",
    "INITIALIZE G DISPLAY G \"|\"."), "  -0000|\n");
}

// Arithmetic
unittest {
  enum data = "01 A PIC S9(5)V99 VALUE 10. 01 B PIC S9(5)V99 VALUE 4. 01 C PIC S9(5)V99. 01 D PIC 9(3). 01 R PIC 9(3)V99.";
  check(run(data, "ADD A B 1 GIVING C DISPLAY C ADD 1 TO A B DISPLAY A B SUBTRACT 1 2 FROM A DISPLAY A
     SUBTRACT A FROM B GIVING C DISPLAY C MULTIPLY 3 BY B DISPLAY B MULTIPLY A BY 2 GIVING C DISPLAY C."),
    "+00015.00\n+00011.00+00005.00\n+00008.00\n-00003.00\n+00015.00\n+00016.00\n");
  check(run(data, "DIVIDE 4 INTO A DISPLAY A DIVIDE 7 BY 2 GIVING D REMAINDER R DISPLAY D R
     DIVIDE 2 INTO 7 GIVING D ROUNDED DISPLAY D DIVIDE A BY 3 GIVING R ROUNDED DISPLAY R."),
    "+00002.50\n003001.00\n004\n000.83\n");
  check(run(data, "COMPUTE C = (A + B) * 2 - A / B DISPLAY C COMPUTE C = -2 ** 2 + 2 ** 3 ** 1 DISPLAY C
     COMPUTE C ROUNDED = 2 / 3 DISPLAY C COMPUTE C = 0.1 + 0.2 DISPLAY C COMPUTE D = 1 / 3 * 3 DISPLAY D."),
    "+00025.50\n+00012.00\n+00000.67\n+00000.30\n000\n");
  check(run("01 X PIC 9(18) VALUE 999999999999999999. 01 Y PIC 9(31).", "COMPUTE Y = X * 1000000000001 DISPLAY Y."),
    "1000000000000999998999999999999\n");
  // SIZE ERROR keeps the receiver, without it the number is cut
  check(run("01 N PIC 99 VALUE 98.", "ADD 1 TO N ON SIZE ERROR DISPLAY \"error\" NOT ON SIZE ERROR DISPLAY \"fine\" END-ADD
     ADD 1 TO N ON SIZE ERROR DISPLAY \"error\" END-ADD DISPLAY N ADD 1 TO N DISPLAY N
     DIVIDE N BY 0 GIVING N ON SIZE ERROR DISPLAY \"zero\" END-DIVIDE."), "fine\nerror\n99\n00\nzero\n");
}

// Conditions
unittest {
  enum data = "01 A PIC 9 VALUE 5. 88 SMALL VALUE 1 THRU 4. 88 ODD VALUES 1 3 5 7 9. 01 T PIC X(3) VALUE \"ab\".
    01 S PIC S9 VALUE -1. 88 MINUS VALUE -1 WHEN SET TO FALSE 1.\n";
  static string yes(string condition) {
    return run(data, "IF " ~ condition ~ " DISPLAY 'y' ELSE DISPLAY 'n' END-IF.");
  }

  foreach (condition; ["A = 5", "A IS EQUAL TO 5", "A > 4 AND < 6", "A = 1 OR 5", "A NOT = 1 AND 2", "NOT SMALL", "ODD",
      "NOT (A = 1 OR SMALL)", "(A + 1) * 2 = 12", "(A) = 5", "((A = 5) AND (T = 'ab'))", "T = 'ab ' AND ODD",
      "S IS NEGATIVE", "S NOT POSITIVE", "A IS NOT ZERO", "T IS ALPHABETIC", "T NOT NUMERIC", "T(1:1) = 'a'",
      "A GREATER THAN OR EQUAL TO 5", "A IS NOT LESS THAN 5", "T > SPACES", "T NOT = SPACES", "HIGH-VALUES > T",
      "A = 1 OR A = 5 AND S = -1", "(ODD) AND MINUS", "A NOT < 5 AND NOT > 5", "T < 'b'", "A = '5'"]) {
    assert(yes(condition) == "y\n", condition);
  }
  foreach (condition; ["A = 1", "SMALL", "NOT ODD", "A = 1 OR 2 OR 3", "S > 0", "T = 'abc'", "T IS NUMERIC", "A <> 5"]) {
    assert(yes(condition) == "n\n", condition);
  }
  check(run(data, "SET SMALL TO TRUE DISPLAY A SET MINUS TO FALSE DISPLAY S."), "1\n+1\n");
  check(run(data, "IF A = 5 IF A = 6 DISPLAY 1 ELSE DISPLAY 2. DISPLAY 3. IF A = 5 NEXT SENTENCE ELSE DISPLAY 4.
     DISPLAY 5."), "2\n3\n5\n");
}

// EVALUATE
unittest {
  enum data = "01 A PIC 99. 01 B PIC X VALUE \"x\". 01 I PIC 9.";
  check(run(data, "PERFORM VARYING A FROM 1 BY 3 UNTIL A > 13 EVALUATE A WHEN 1 WHEN 2 DISPLAY 'low' WHEN 4 THRU 9
       DISPLAY 'middle' WHEN OTHER DISPLAY 'high' END-EVALUATE END-PERFORM."), "low\nmiddle\nmiddle\nhigh\nhigh\n");
  check(run(data, "MOVE 7 TO A EVALUATE TRUE WHEN A < 5 DISPLAY 1 WHEN A < 10 AND B = 'x' DISPLAY 2 END-EVALUATE
     EVALUATE A ALSO B WHEN 7 ALSO 'y' DISPLAY 3 WHEN ANY ALSO 'x' DISPLAY 4 END-EVALUATE
     EVALUATE A > 5 WHEN TRUE DISPLAY 5 WHEN FALSE DISPLAY 6 END-EVALUATE
     EVALUATE A WHEN NOT 1 THRU 5 DISPLAY 7 END-EVALUATE."), "2\n4\n5\n7\n");
}

// PERFORM, GO TO and EXIT
unittest {
  enum data = "01 I PIC 99 VALUE 0. 01 J PIC 99. 01 N PIC 9 VALUE 2.";
  check(run(data, "MAIN. PERFORM A THRU B PERFORM S PERFORM A 2 TIMES PERFORM A N TIMES STOP RUN.
     A. DISPLAY 'a'. B. DISPLAY 'b'. S SECTION. DISPLAY 's'. C. DISPLAY 'c'. GO TO D. DISPLAY 'never'. D. EXIT."),
    "a\nb\ns\nc\na\na\na\na\n");
  check(run(data, "PERFORM UNTIL I = 3 ADD 1 TO I DISPLAY I END-PERFORM
     PERFORM WITH TEST AFTER UNTIL I > 0 DISPLAY 'once' END-PERFORM PERFORM 2 TIMES DISPLAY 't' END-PERFORM
     PERFORM 0 TIMES DISPLAY 'no' END-PERFORM."), "01\n02\n03\nonce\nt\nt\n");
  check(run(data, "PERFORM VARYING I FROM 1 BY 1 UNTIL I > 2 AFTER J FROM 5 BY -1 UNTIL J < 4 DISPLAY I J END-PERFORM
     DISPLAY I J."), "0105\n0104\n0205\n0204\n0305\n");
  check(run(data, "PERFORM TEST AFTER VARYING I FROM 1 BY 1 UNTIL I = 3 DISPLAY I END-PERFORM DISPLAY I."),
    "01\n02\n03\n03\n");
  check(run(data, "PERFORM VARYING I FROM 1 BY 1 UNTIL I > 9 IF I = 2 EXIT PERFORM CYCLE END-IF IF I = 4 EXIT PERFORM
     END-IF DISPLAY I END-PERFORM DISPLAY I."), "01\n03\n04\n");
  check(run(data, "PERFORM P PERFORM S GO TO X Y DEPENDING ON N. X. DISPLAY 'x'. Y. DISPLAY 'y' STOP RUN.
     P. DISPLAY 1 EXIT PARAGRAPH DISPLAY 2. S SECTION. Q. DISPLAY 3 EXIT SECTION. R. DISPLAY 4."), "1\n3\ny\n");
  // Names can exist in several sections
  check(run("", "M SECTION. PERFORM A OF T PERFORM A STOP RUN. A. DISPLAY 'm'. T SECTION. A. DISPLAY 't'."), "t\nm\n");
}

// Tables
unittest {
  enum data = "01 I PIC 9. 01 N PIC 9 VALUE 3.
    01 T. 05 E OCCURS 3 INDEXED BY X ASCENDING KEY K. 10 K PIC 9. 10 V PIC X(2) OCCURS 2.
    01 D. 05 F PIC 9 OCCURS 1 TO 5 DEPENDING ON N INDEXED BY Y.\n";
  enum values = "MOVE \"1aabb2ccdd3eeff\" TO T MOVE \"54321\" TO D ";
  check(run(data, values ~ "MOVE 2 TO I DISPLAY V(I, 2) V(I + 1 1) V(3, 1)(2:1) E(1) DISPLAY K OF E(I)."), "ddeee1aabb\n2\n");
  check(run(data, values ~ "SET X TO 1 SEARCH E AT END DISPLAY 'none' WHEN V(X, 1) = 'cc' DISPLAY K(X) END-SEARCH
     SEARCH E AT END DISPLAY 'none' WHEN V(X, 1) = 'aa' DISPLAY K(X) END-SEARCH."), "2\nnone\n");
  check(run(data, values ~ "PERFORM VARYING I FROM 0 BY 1 UNTIL I > 4 SEARCH ALL E AT END DISPLAY '-' WHEN K(X) = I
     DISPLAY V(X, 1) END-SEARCH END-PERFORM."), "-\naa\ncc\nee\n-\n");
  check(run(data, values ~ "SORT E DESCENDING KEY K DISPLAY T SORT F ASCENDING KEY F DISPLAY D."),
    "3eeff2ccdd1aabb\n34521\n");
  check(run(data, values ~ "SET Y TO 1 SEARCH F AT END DISPLAY 'none' WHEN F(Y) = 2 DISPLAY 'found' END-SEARCH
     SET Y UP BY 2 SET Y DOWN BY 1 DISPLAY Y."), "none\n+000000005\n");
  check(run("01 T. 05 K PIC 99 OCCURS 50 DESCENDING KEY K INDEXED BY X. 01 I PIC 99. 01 S PIC 99 VALUE 0.",
    "PERFORM VARYING I FROM 1 BY 1 UNTIL I > 50 COMPUTE K(I) = 100 - 2 * I + 1 - 1 END-PERFORM
     PERFORM VARYING I FROM 0 BY 1 UNTIL I > 98 SEARCH ALL K WHEN I = K(X) ADD 1 TO S END-SEARCH END-PERFORM
     DISPLAY S."), "50\n");
}

// Texts
unittest {
  enum data = "01 A PIC X(12) VALUE \"ab,cd,,ef\". 01 B PIC X(4). 01 C PIC X(4). 01 D PIC X(4). 01 E PIC X(4).
    01 P PIC 99 VALUE 1. 01 N PIC 99 VALUE 0. 01 M PIC 99 VALUE 0. 01 L PIC X.\n";
  check(run(data, "STRING 'x' DELIMITED BY SIZE A DELIMITED BY ',' '!' 5 DELIMITED BY SIZE INTO B WITH POINTER P
     ON OVERFLOW DISPLAY 'over' NOT ON OVERFLOW DISPLAY 'fits' END-STRING DISPLAY B P."), "over\nxab!05\n");
  check(run(data, "UNSTRING A DELIMITED BY ',' OR SPACE INTO B DELIMITER IN L COUNT IN N C D E TALLYING IN M
     DISPLAY B '|' L N '|' C '|' D '|' E '|' M."), "ab  |,02|cd  |    |ef  |04\n");
  check(run(data, "UNSTRING A DELIMITED BY ALL ',' INTO B C D WITH POINTER P TALLYING IN M ON OVERFLOW DISPLAY 'more'
     NOT ON OVERFLOW DISPLAY 'done' END-UNSTRING DISPLAY B C D P M."), "done\nab  cd  ef  1303\n");
  check(run(data, "UNSTRING A INTO B C ON OVERFLOW DISPLAY 'more' END-UNSTRING DISPLAY B C."), "more\nab,cd,,e\n");
  check(run(data, "INSPECT A TALLYING N FOR ALL ',' M FOR CHARACTERS BEFORE INITIAL ',' DISPLAY N M
     INSPECT A REPLACING ALL ',' BY ';' FIRST 'c' BY 'X' DISPLAY A INSPECT A CONVERTING 'abef' TO 'ABEF' AFTER ';'
     DISPLAY A."), "0302\nab;Xd;;ef   \nab;Xd;;EF   \n");
  check(run("01 U PIC X(4) VALUE \"äöü€\".", "DISPLAY U(2:2) FUNCTION LENGTH(U) FUNCTION UPPER-CASE(U)."), "öü4ÄÖÜ€\n");
}

// Functions
unittest {
  enum data = "01 A PIC X(6) VALUE \" ab \". 01 N PIC S9(4)V99 VALUE -7.5. 01 T. 05 E PIC 9 OCCURS 3 VALUE 4.";
  check(run(data, "DISPLAY '[' FUNCTION TRIM(A) ']' '[' FUNCTION TRIM(A LEADING) ']' '[' FUNCTION TRIM(A TRAILING) ']'."),
    "[ab][ab   ][ ab]\n");
  check(run(data, "DISPLAY FUNCTION MAX(1, -2, 3) ' ' FUNCTION ABS(N) ' ' FUNCTION MOD(-7 3) ' ' FUNCTION SQRT(2) ' '
     FUNCTION SUM(E(1) E(2) 1.5) ' ' FUNCTION INTEGER(N) ' ' FUNCTION LENGTH(FUNCTION TRIM(A))."),
    "3 7.5 2 1.4142135623731 9.5 -8 2\n");
  check(run(data, "DISPLAY FUNCTION REVERSE('abc') FUNCTION CURRENT-DATE(1:8) ' ' FUNCTION CURRENT-DATE
     DISPLAY FUNCTION NUMVAL(' -1.5 ') ' ' FUNCTION NUMVAL-C('$1,234.50') ' ' FUNCTION LENGTH(E) ' '
     FUNCTION CONCATENATE('a' FUNCTION TRIM(A) 'c')."), "cba20260301 2026030109050700+0000\n-1.5 1234.5 3 aabc\n");
  check(run("ID DIVISION. PROGRAM-ID. T. ENVIRONMENT DIVISION. CONFIGURATION SECTION. REPOSITORY. FUNCTION ALL INTRINSIC.
     PROCEDURE DIVISION. DISPLAY LOWER-CASE('AB') MIN(2, 1)."), "ab1\n");
}

// Input
unittest {
  check(run("01 N PIC 9(3). 01 A PIC X(3). 01 D PIC 9(8). 01 T PIC 9(8). 01 W PIC 9.",
    "ACCEPT N ACCEPT A DISPLAY N A ACCEPT D FROM DATE YYYYMMDD ACCEPT T FROM TIME ACCEPT W FROM DAY-OF-WEEK
     DISPLAY D ' ' T ' ' W ACCEPT A ON EXCEPTION DISPLAY 'end' END-ACCEPT DISPLAY A.", [" 42", "abcdef"]),
    "042abc\n20260301 09050700 7\nend\nabc\n");
}

// Subprograms
unittest {
  check(run("ID DIVISION. PROGRAM-ID. MAIN. DATA DIVISION. WORKING-STORAGE SECTION. 01 A PIC 9(3) VALUE 5. 01 B PIC X(3).
     PROCEDURE DIVISION. CALL 'SUB' USING A B CALL 'SUB' USING BY CONTENT A BY REFERENCE B DISPLAY A B
     CALL 'SUB' USING 7 B DISPLAY B STOP RUN. END PROGRAM MAIN.
     ID DIVISION. PROGRAM-ID. SUB. DATA DIVISION. WORKING-STORAGE SECTION. 01 C PIC 9 VALUE 0.
     LOCAL-STORAGE SECTION. 01 L PIC 9 VALUE 0. LINKAGE SECTION. 01 X PIC 9. 01 Y PIC X(3).
     PROCEDURE DIVISION USING X Y. ADD 1 TO C L MOVE 9 TO X STRING C L 'z' DELIMITED BY SIZE INTO Y GOBACK.
     END PROGRAM SUB."), "90521z\n31z\n");
}
