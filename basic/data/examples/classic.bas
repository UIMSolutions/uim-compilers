10 REM Line numbers, GOSUB, ON ... GOSUB and DATA
20 FOR I = 1 TO 6
30 READ K, N$
40 PRINT N$; TAB(10);
50 ON K GOSUB 100, 200
60 NEXT I
70 END
100 PRINT "is a fruit"
110 RETURN
200 PRINT "is a vegetable"
210 RETURN
300 DATA 1, Apple, 2, Carrot, 1, Pear
310 DATA 2, Leek, 1, "Plum", 2, Kale
