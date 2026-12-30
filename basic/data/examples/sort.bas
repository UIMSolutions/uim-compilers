' Quicksort: recursion with an array passed by reference
READ n
DIM values(1 TO n)
FOR i = 1 TO n: READ values(i): NEXT

QuickSort values(), 1, n

FOR i = 1 TO n: PRINT values(i);: NEXT
PRINT
DATA 9, 42, 7, -3, 19, 7, 88, 0, 1.5, 23

SUB QuickSort (v(), low, high)
  IF low >= high THEN EXIT SUB
  pivot = v((low + high) \ 2)
  i = low: j = high
  DO
    WHILE v(i) < pivot: i = i + 1: WEND
    WHILE v(j) > pivot: j = j - 1: WEND
    IF i <= j THEN
      SWAP v(i), v(j)
      i = i + 1: j = j - 1
    END IF
  LOOP WHILE i <= j
  QuickSort v(), low, j
  QuickSort v(), i, high
END SUB
