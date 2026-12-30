      * Calls functions of Phobos, the standard library of D
       IDENTIFICATION DIVISION.
       PROGRAM-ID. DLANG.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 MESSAGE-TEXT PIC X(20) VALUE "Hello, D!".
       01 ENCODED      PIC X(40).
       01 DECODED      PIC X(20).
       01 CHECKSUM     PIC X(8).
       01 DISTANCE     PIC ZZ9.99.

       PROCEDURE DIVISION.
           CALL "BASE64-ENCODE" USING MESSAGE-TEXT RETURNING ENCODED
           DISPLAY "Encoded:  " ENCODED
           CALL "BASE64-DECODE" USING ENCODED RETURNING DECODED
           DISPLAY "Decoded:  " DECODED
           CALL "CRC32" USING MESSAGE-TEXT RETURNING CHECKSUM
           DISPLAY "Checksum: " CHECKSUM
           COMPUTE DISTANCE = FUNCTION HYPOT(3 4)
           DISPLAY "Distance: " DISTANCE
           DISPLAY "GCD:      " FUNCTION GCD(48 18)
           CALL "BASE64-DECODE" USING "???" RETURNING DECODED
              ON EXCEPTION
                 DISPLAY "This is not Base64"
           END-CALL
           STOP RUN.
