' Sieve of Eratosthenes
CONST Limit = 100
DIM composite(Limit)

FOR i = 2 TO Limit
  IF NOT composite(i) THEN
    PRINT i;
    count = count + 1
    FOR j = i * i TO Limit STEP i
      composite(j) = -1
    NEXT j
  END IF
NEXT i
PRINT
PRINT count; "primes up to"; Limit
