' Input, string functions and SELECT CASE
INPUT "What is your name"; name$
PRINT "Hello, "; UCASE$(LEFT$(name$, 1)); MID$(name$, 2); "!"
SELECT CASE LEN(name$)
CASE 0
  PRINT "You did not tell me your name."
CASE 1 TO 5
  PRINT "That is a short name."
CASE ELSE
  PRINT "That is a long name."
END SELECT
