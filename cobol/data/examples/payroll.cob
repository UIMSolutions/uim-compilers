      * Exact decimal arithmetic, a sorted table and edited output
       IDENTIFICATION DIVISION.
       PROGRAM-ID. PAYROLL.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 RAW-DATA.
          05 FILLER   PIC X(20) VALUE "Turing    1600312500".
          05 FILLER   PIC X(20) VALUE "Hopper    1750450000".
          05 FILLER   PIC X(20) VALUE "Lovelace  0425298033".
       01 STAFF REDEFINES RAW-DATA.
          05 EMPLOYEE OCCURS 3 TIMES INDEXED BY E.
             10 LAST-NAME  PIC X(10).
             10 HOURS      PIC 9(3)V9.
             10 RATE       PIC 9(3)V9(3).
       01 GROSS       PIC 9(6)V99.
       01 OVERTIME    PIC 9(3)V9.
       01 TOTAL       PIC 9(7)V99 VALUE 0.
       01 TOTAL-HOURS PIC 9(3)V9 VALUE 0.
       01 REPORT-LINE.
          05 R-NAME   PIC X(12).
          05 R-HOURS  PIC ZZ9.9.
          05 FILLER   PIC X(2) VALUE SPACES.
          05 R-GROSS  PIC $$$$,$$9.99.

       PROCEDURE DIVISION.
       MAIN-SECTION SECTION.
           SORT EMPLOYEE ASCENDING KEY LAST-NAME
           PERFORM PAY-ONE VARYING E FROM 1 BY 1 UNTIL E > 3
           MOVE "Total" TO R-NAME
           MOVE TOTAL-HOURS TO R-HOURS
           MOVE TOTAL TO R-GROSS
           DISPLAY REPORT-LINE
           STOP RUN.

       PAY-ONE SECTION.
      * Hours above 160 are paid with a factor of 1.5
           IF HOURS(E) > 160
              SUBTRACT 160 FROM HOURS(E) GIVING OVERTIME
           ELSE
              MOVE 0 TO OVERTIME
           END-IF
           COMPUTE GROSS ROUNDED =
              (HOURS(E) + OVERTIME * 0.5) * RATE(E)
              ON SIZE ERROR
                 DISPLAY "Too much money for " LAST-NAME(E)
           END-COMPUTE
           ADD GROSS TO TOTAL
           ADD HOURS(E) TO TOTAL-HOURS
           MOVE LAST-NAME(E) TO R-NAME
           MOVE HOURS(E) TO R-HOURS
           MOVE GROSS TO R-GROSS
           DISPLAY REPORT-LINE.
