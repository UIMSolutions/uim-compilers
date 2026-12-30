      * Sieve of Eratosthenes
       IDENTIFICATION DIVISION.
       PROGRAM-ID. PRIMES.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 SIEVE.
          05 MARK     PIC 9 OCCURS 100 TIMES VALUE 0.
             88 IS-PRIME VALUE 0.
       01 I           PIC 9(3) COMP.
       01 J           PIC 9(5) COMP.
       01 PRIME-COUNT PIC 9(3) VALUE 0.
       01 SHOWN       PIC ZZ9.

       PROCEDURE DIVISION.
       MAIN-PARAGRAPH.
           PERFORM MARK-MULTIPLES VARYING I FROM 2 BY 1
              UNTIL I * I > 100
           PERFORM VARYING I FROM 2 BY 1 UNTIL I > 100
              IF IS-PRIME(I)
                 ADD 1 TO PRIME-COUNT
                 MOVE I TO SHOWN
                 DISPLAY SHOWN WITH NO ADVANCING
              END-IF
           END-PERFORM
           DISPLAY " "
           DISPLAY "Primes: " PRIME-COUNT
           STOP RUN.

       MARK-MULTIPLES.
           IF IS-PRIME(I)
              COMPUTE J = I * I
              PERFORM UNTIL J > 100
                 MOVE 1 TO MARK(J)
                 ADD I TO J
              END-PERFORM
           END-IF.
