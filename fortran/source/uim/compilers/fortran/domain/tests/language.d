module uim.compilers.fortran.domain.tests.language;

version (unittest):

import uim.compilers.fortran.domain.tests.runner;

@safe:

/// Statements without PROGRAM and END
private string runMain(string source, string[] input = null) {
  return run(source ~ "\nend", input);
}

// Programs that the first version of this package documented in its demo
unittest {
  check(run("PROGRAM Test1\n INTEGER :: x, y, z\n x = 5\n y = 3\n z = x + y * 2\n PRINT *, z\nEND PROGRAM Test1"), " 11\n");
  check(run("PROGRAM Test2\n INTEGER :: age\n age = 25\n IF (age >= 18) THEN\n PRINT *, 1\n ELSE\n PRINT *, 0\n END IF\n"
      ~ "END PROGRAM Test2"), " 1\n");
  check(run("PROGRAM Test3\n INTEGER :: i, sum\n sum = 0\n DO i = 1, 5\n sum = sum + i\n END DO\n PRINT *, sum\nEND PROGRAM Test3"),
    " 15\n");
  check(run("PROGRAM Test4\n INTEGER :: result\n result = 2 ** 10\n PRINT *, result\nEND PROGRAM Test4"), " 1024\n");
  check(run("PROGRAM Test5\n INTEGER :: a, b\n a = 10\n b = 20\n IF (a .LT. 15 .AND. b .GT. 15) THEN\n PRINT *, 1\n ELSE\n"
      ~ " PRINT *, 0\n END IF\nEND PROGRAM Test5"), " 1\n");
}

// Expressions, first folded and then with variables
unittest {
  check(runMain("print *, 7 / 2, -7 / 2, 7.0 / 2, 2 ** 3 ** 2, -2 ** 2, 2 ** (-1), 1 + 2 * 3 - 4"), " 3 -3 3.5 512 -4 0 3\n");
  check(runMain("integer :: a, b\na = 7; b = 2\nprint *, a / b, -a / b, a / 2.0, b ** 3 ** b, -b ** 2, b ** (-1), a - b - 1"),
    " 3 -3 3.5 512 -4 0 4\n");
  check(runMain("real :: x\nx = 2\nprint *, x ** 0.5 > 1.41, x ** 3, (-x) ** 3, 1 / x, x * (-x)"), " T 8.0 -8.0 0.5 -4.0\n");
  check(runMain("logical :: t, f\nt = .true.\nf = .not. t\nprint *, t .and. f, t .or. f, t .eqv. f, t .neqv. f, .not. t .or. t"),
    " F T F T T\n");
  check(runMain("integer :: i\ni = 3.99\nprint *, i, 1.eq.1, 1 /= 2, 1.5e3, 1.0d-3, 1._8"), " 3 T T 1500.0 0.001 1.0\n");
  // .and. does not evaluate the right side if the left one decides
  check(runMain("integer :: a(3), i\na = 1\ni = 4\nif (i <= 3 .and. a(min(i, 9)) > 0) print *, 'bad'\nprint *, 'ok'"), " ok\n");
}

// Declarations
unittest {
  check(runMain("integer, parameter :: n = 2 * 3, m = n + 1\nreal, parameter :: pi = 3.5\nprint *, n, m, pi"), " 6 7 3.5\n");
  check(runMain("integer n, k\nreal x\nparameter (n = 4)\nk = n\nx = k\nprint *, k, x"), " 4 4.0\n");
  check(runMain("double precision d\nreal(kind=8) :: e\ninteger*4 i\nreal(real64) :: f\nd = 1; e = 2; i = 3; f = 4\nprint *, d + e + i + f"),
    " 10.0\n");
  check(run("use, intrinsic :: iso_fortran_env, only: real64\nimplicit none\ninteger, parameter :: dp = kind(1.0d0)\n"
      ~ "real(dp) :: x = 1.5_dp\nprint *, x, real(3, dp)\nend"), " 1.5 3.0\n");
  check(runMain("i = 2.9\nx = 2\nprint *, i, x"), " 2 2.0\n");
  // Keywords are ordinary names
  check(runMain("integer :: if, do, end, print\nif = 1; do = 2; end = 3\nprint = if + do + end\nprint *, print"), " 6\n");
}

// Strings
unittest {
  check(runMain("character(len=5) :: s\ns = 'ab'\nprint *, s, '|'\ns = 'abcdefg'\nprint *, s // '|', len(s)"), " ab   |\n abcde| 5\n");
  check(runMain("character(5) s\ncharacter*3 t\ncharacter u*2, c\ns = 'hello'\ns(2:3) = 'XYZ'\nt = s(4:)\nu = s(:2)\nc = s(5:5)\n"
      ~ "print *, s, ' ', t, u, c, s(3:2), '.'"), " hXYlo lo hXo.\n");
  check(runMain("character(len=:), allocatable :: s\ns = 'ab'\ns = s // 'cd'\nprint *, s, len(s)"), " abcd 4\n");
  check(runMain("print *, 'it''s', \"a\"\"b\", 'a' == 'a  ', 'a' < 'b', trim('x  ') // 'y'"), " it'sa\"b T T xy\n");
  check(runMain("print *, len('äöü'), index('hello', 'l'), index('hello', 'l', .true.), ichar('ä'), char(228), adjustl('  x') // '|',"
      ~ " adjustr('x  '), repeat('ab', 3), len_trim('a b  ')"), " 3 3 4 228 äx  |  xababab 3\n");
  check(runMain("character(3) :: names(2) = ['one', 'two']\nnames(2)(1:1) = 'T'\nprint *, names(1), names(2), names(1)(2:2)"),
    " oneTwon\n");
}

// Conditions
unittest {
  import std.array : replace;

  enum source = "integer :: x = %\nif (x == 1) then\nprint *, 'one'\nelse if (x == 2) then\nprint *, 'two'\nelseif (x == 3) then\n"
    ~ "print *, 'three'\nelse\nprint *, 'many'\nendif";
  check(runMain(source.replace("%", "1")), " one\n");
  check(runMain(source.replace("%", "2")), " two\n");
  check(runMain(source.replace("%", "3")), " three\n");
  check(runMain(source.replace("%", "4")), " many\n");

  check(runMain("integer :: i\ndo i = 1, 9\nselect case (i)\ncase (1, 3)\nwrite(*, '(A)', advance='no') 'a'\ncase (4:6)\n"
      ~ "write(*, '(A)', advance='no') 'b'\ncase default\nwrite(*, '(A)', advance='no') '-'\ncase (8:)\n"
      ~ "write(*, '(A)', advance='no') 'c'\nend select\nend do"), "a-abbb-cc");
  check(runMain("character(3) :: s = 'm'\nselect case (s)\ncase ('a':'k')\nprint *, 1\ncase ('m')\nprint *, 2\nend select"), " 2\n");
}

// Loops
unittest {
  check(runMain("integer :: i\ndo i = 1, 3\nprint *, i\nend do\nprint *, i"), " 1\n 2\n 3\n 4\n");
  check(runMain("integer :: i, s\ns = 0\ndo i = 10, 1, -3\ns = s * 100 + i\nenddo\nprint *, s, i"), " 10070401 -2\n");
  check(runMain("integer :: i\ndo i = 2, 1\nprint *, 'never'\nend do\nprint *, i"), " 2\n");
  check(runMain("integer :: i, n = 2\ndo i = 1, n\nn = 5\nend do\nprint *, i"), " 3\n");
  check(runMain("integer :: i = 0\ndo while (i < 3)\ni = i + 1\nend do\nprint *, i"), " 3\n");
  check(runMain("integer :: i = 0\ndo\ni = i + 1\nif (i == 2) cycle\nif (i > 4) exit\nprint *, i\nend do"), " 1\n 3\n 4\n");
  check(runMain("integer :: i, j\nouter: do i = 1, 3\ndo j = 1, 3\nif (j == 2) cycle outer\nif (i == 3) exit outer\nprint *, i, j\n"
      ~ "end do\nend do outer\nprint *, i, j"), " 1 1\n 2 1\n 3 1\n");
  check(runMain("integer i, s\ns = 0\ndo 10 i = 1, 4\nif (i == 2) goto 10\ns = s + i\n10 continue\nprint *, s"), " 8\n");
  check(runMain("integer :: i = 0\n10 i = i + 1\nif (i < 5) go to 10\nprint *, i"), " 5\n");
}

// Arrays
unittest {
  check(runMain("integer :: a(3), i\na = [3, 1, 2]\na(2) = a(1) * 2\nprint *, a, sum(a), size(a), maxval(a), minval(a), product(a)"),
    " 3 6 2 11 3 6 2 36\n");
  check(runMain("integer :: m(2, 0:2), i, j\ndo i = 1, 2\ndo j = 0, 2\nm(i, j) = 10 * i + j\nend do\nend do\n"
      ~ "print *, m\nprint *, size(m), size(m, 2), lbound(m, 2), ubound(m, 2)"), " 10 20 11 21 12 22\n 6 3 0 2\n");
  check(runMain("real :: a(3) = (/ 1.0, 2.0, 4.0 /), b(3)\nb = a * 2 + 1\na = a / a(3)\nprint *, a\nprint *, b, sqrt(b(2) + 4)\n"
      ~ "print *, dot_product(a, b), sum(a * b), abs(-a)"), " 0.25 0.5 1.0\n 3.0 5.0 9.0 3.0\n 12.25 12.25 0.25 0.5 1.0\n");
  check(runMain("integer, allocatable :: a(:)\nprint *, allocated(a)\nallocate(a(0:2))\na = 5\nprint *, a, lbound(a, 1), allocated(a)\n"
      ~ "deallocate(a)\na = [1, 2, 3, 4]\nprint *, size(a), a(4)\na = a + a\nprint *, a"), " F\n 5 5 5 0 T\n 4 4\n 2 4 6 8\n");
  check(runMain("integer :: i\ninteger :: a(4)\na = [(i * i, i = 1, 4)]\nprint *, a, any(a > 15), all(a > 1), count(a > 3)\n"
      ~ "print *, (i, a(i), i = 2, 4, 2)"), " 1 4 9 16 T F 3\n 2 4 4 16\n");
  check(runMain("integer, parameter :: p(*) = [1, 2, 3]\ninteger :: a(3)\na = p + [10, 20, 30]\nprint *, a, p(2), maxval(-p)"),
    " 11 22 33 2 -1\n");
  check(runMain("integer :: a(3)\na = [1, 2, 3]\na = a * a(1) + a(3)\nprint *, a, merge(1, 0, a > 4)"), " 4 5 6 0 1 1\n");
}

// Array sections
unittest {
  check(runMain("integer :: a(6) = [1, 2, 3, 4, 5, 6]\nprint *, a(2:4), a(:2), a(5:), a(::2), a(6:1:-2), size(a(2:4))\n"
      ~ "a(1:3) = a(4:6) * 10\nprint *, a\na(2:6) = a(1:5)\nprint *, a\na(::3) = 0\nprint *, a\nprint *, sum(a(2:3)), size(a(4:3))"),
    " 2 3 4 1 2 5 6 1 3 5 6 4 2 3\n 40 50 60 4 5 6\n 40 40 50 60 4 5\n 0 40 50 0 4 5\n 90 0\n");
  check(runMain("integer :: m(3, 0:2), i, j, v(3)\ndo j = 0, 2\nm(:, j) = [(10 * i + j, i = 1, 3)]\nend do\nprint *, m(2, :)\n"
      ~ "print *, m(1:2, 1:2)\nv = m(3, :) - m(1, :)\nprint *, v, maxval(m(:, 2))\nm(1, :) = m(1, [2, 1, 0])\n"
      ~ "print '(3I3)', (m(i, :), i = 1, 2)"), " 20 21 22\n 11 21 12 22\n 20 20 20 32\n 12 11 10\n 20 21 22\n");
  check(runMain("character(3) :: c(3) = ['abc', 'def', 'ghi']\nc(1:2) = 'x'\nprint *, c // '|'\nc(2:3) = c(1:2) // 'yz'\nprint *, c(3:3)"),
    " x  |x  |ghi|\n x  \n");
  // Procedures change sections of the original array, the subscripts are fixed before the call
  check(run("program p\ninteger :: a(6) = 0, m(2, 2) = 0, i = 1\ncall fill(a(2::2), i)\nprint *, a, i\ncall fill(m(2, :), i)\nprint *, m\n"
      ~ "call fill(a(i:i+1), i)\nprint *, a, i\ncontains\nsubroutine fill(v, n)\ninteger, intent(inout) :: v(:), n\ninteger :: i\n"
      ~ "do i = 1, size(v)\nv(i) = n + i\nend do\nn = n + 1\nend subroutine\nend"),
    " 0 2 0 3 0 4 2\n 0 3 0 4\n 0 2 4 5 0 4 4\n");
  check(runMain("integer :: a(5) = 0\nreal :: x(4) = 2\nread *, a(2:4)\nprint *, a\ncall random_number(x(1:2))\nprint *, x < 1", ["7 8 9"]),
    " 0 7 8 9 0\n T T F F\n");
  check(runMain("integer, allocatable :: a(:)\na = [1, 2, 3, 4]\na = a(2:3)\nprint *, a, lbound(a, 1)"), " 2 3 1\n");
}

// Modules
unittest {
  enum source = "module constants\nimplicit none\nreal, parameter :: pi = 3.0\ninteger, parameter :: n = 2\nend module constants\n"
    ~ "module stack\nuse constants, only: n\nimplicit none\nprivate\npublic :: push, pop, depth\ninteger :: items(n), depth = 0\n"
    ~ "contains\nsubroutine push(x)\ninteger, intent(in) :: x\nif (is_full()) error stop 'full'\ndepth = depth + 1\nitems(depth) = x\n"
    ~ "end subroutine push\ninteger function pop()\npop = items(depth)\ndepth = depth - 1\nend function pop\n"
    ~ "logical function is_full()\nis_full = depth == n\nend function is_full\nend module stack\n";
  check(run(source ~ "program p\nuse constants\nuse stack, only: push, top => pop, depth\nimplicit none\nreal :: r(n) = pi\n"
      ~ "call push(5)\ncall push(6)\nprint *, top(), depth, r\ncall show\ncontains\nsubroutine show\nprint *, top(), depth\n"
      ~ "end subroutine\nend program p"), " 6 1 3.0 3.0\n 5 0\n");
  // New names, names passed on by other modules, and the same procedure name in two modules
  check(run("module a\ninteger :: x = 1\ncontains\nsubroutine s\nprint *, 'a', x\nend subroutine\nend module\n"
      ~ "module b\nuse a, t => s\ncontains\nsubroutine s\nx = x + 1\ncall t\nend subroutine\nend module\n"
      ~ "program p\nuse b\ncall s\ncall t\nprint *, x\nend program"), " a 2\n a 2\n 2\n");
}

// Procedures
unittest {
  check(run("program p\nprint *, fact(5)\ncontains\nrecursive integer function fact(n) result(r)\ninteger, intent(in) :: n\n"
      ~ "if (n <= 1) then\nr = 1\nelse\nr = n * fact(n - 1)\nend if\nend function fact\nend program p"), " 120\n");
  // Arguments are passed by reference
  check(run("program p\ninteger :: a = 1, b = 2, v(3) = 0\ncall swap(a, b)\nprint *, a, b\nv(2) = 7\ncall swap(a, v(a))\nprint *, a, v\n"
      ~ "contains\nsubroutine swap(x, y)\ninteger, intent(inout) :: x, y\ninteger :: t\nt = x; x = y; y = t\nend subroutine\nend"),
    " 2 1\n 7 0 2 0\n");
  check(run("program p\ncharacter(4) :: s = 'abcd'\ncall mark(s(2:3))\nprint *, s\ncontains\nsubroutine mark(t)\ncharacter(*) :: t\n"
      ~ "t = '*'\nprint *, len(t)\nend subroutine\nend"), " 2\n a* d\n");
  check(run("program p\ninteger :: a(2, 3), n = 6\na = 1\ncall fill(a, n)\nprint *, a\ncall twice(a)\nprint *, a\ncontains\n"
      ~ "subroutine fill(v, n)\ninteger :: n, v(n), i\ndo i = 1, n\nv(i) = i\nend do\nend subroutine\n"
      ~ "subroutine twice(m)\ninteger, intent(inout) :: m(:, :)\nm = m * 2\nm(1, size(m, 2)) = 0\nend subroutine\nend"),
    " 1 2 3 4 5 6\n 2 4 6 8 0 12\n");
  // External procedures, declared in the old style
  check(run("program p\ninteger twice\nexternal twice\nx = half(5.0)\nprint *, twice(4), x\nend\n"
      ~ "integer function twice(n)\ntwice = 2 * n\nend\nfunction half(x)\nhalf = x / 2\nend function half"), " 8 2.5\n");
  // Internal procedures see the variables of the program, but have their own locals
  check(run("program p\ninteger :: total = 0, i = 5\ncall add(2)\ncall add(3)\nprint *, total, i\ncontains\nsubroutine add(n)\n"
      ~ "integer :: n, i\ninteger :: calls = 0\ncalls = calls + 1\ni = i + 1\ntotal = total + n * calls\nend subroutine\nend"), " 8 5\n");
  check(run("program p\ninteger, allocatable :: a(:)\ncall make(a, 3)\nprint *, a, total(a), total([1, 2])\ncontains\n"
      ~ "subroutine make(v, n)\ninteger, allocatable, intent(out) :: v(:)\ninteger, intent(in) :: n\ninteger :: i\nallocate(v(n))\n"
      ~ "do i = 1, n\nv(i) = i\nend do\nend subroutine\ninteger function total(v)\ninteger, intent(in) :: v(:)\ninteger :: t(size(v))\n"
      ~ "t = v\ntotal = sum(t)\nend function\nend"), " 1 2 3 6 3\n");
  // INTENT(OUT) frees an allocatable array
  check(run("integer, allocatable :: a(:)\ncall make(a)\ncall make(a)\nprint *, a\ncontains\nsubroutine make(v)\n"
      ~ "integer, allocatable, intent(out) :: v(:)\nallocate(v(2))\nv = 1\nend subroutine\nend"), " 1 1\n");
  check(run("print *, f('ab') // '|'\ncontains\ncharacter(5) function f(s)\ncharacter(*), intent(in) :: s\nf = s\nend function\nend"),
    " ab   |\n");
  // The subscript of an argument is evaluated once, before the call
  check(run("program p\ninteger :: i = 1, a(2) = 0\ncall s(a(i), i)\nprint *, a, i\ncontains\nsubroutine s(x, k)\ninteger :: x, k\n"
      ~ "k = 2\nx = 9\nreturn\nx = 0\nend subroutine\nend"), " 9 0 2\n");
}

// Input and output
unittest {
  check(runMain("integer :: n\ncharacter(10) :: s\nreal :: x\nread *, n, s\nread(*, *) x\nprint *, n, trim(s), x", ["42 'a b' ignored", "", "1.5"]),
    " 42 a b 1.5\n");
  check(runMain("integer :: n, status, total\ntotal = 0\ndo\nread(*, *, iostat=status) n\nif (status /= 0) exit\ntotal = total + n\nend do\n"
      ~ "print *, total, status < 0", ["1", "2", "3"]), " 6 T\n");
  check(runMain("integer :: status, n = 7\nread(*, *, iostat=status) n\nprint *, n, status > 0", ["abc"]), " 7 T\n");
  check(runMain("character(20) :: line\nread(*, '(A)') line\nprint *, trim(line)", ["a, 'b'"]), " a, 'b'\n");
  check(runMain("integer :: a(3), i\nread *, a\nread *, (a(i), i = 3, 1, -1)\nprint *, a", ["1 2", "3", "4,5,6"]), " 6 5 4\n");
  check(runMain("character(8) :: s\ninteger :: n\nwrite(s, '(I0)') 42\nread(s, *) n\nprint *, s, n + 1"), " 42       43\n");
  check(runMain("write(*, '(I3, 2F6.2, 1X, A)') 5, 1.0, 2.5, 'x'\nwrite(6, *) 'a', 'b', 1, 2\nprint '(3I2)', [1, 2, 3, 4]\nprint *"),
    "  5  1.00  2.50 x\n ab 1 2\n 1 2 3\n 4\n\n");
  // Functions may print while an output statement is running
  check(run("program p\nprint *, f(1), f(2)\ncontains\ninteger function f(n)\ninteger :: n\nprint *, 'f'\nf = n\nend function\nend"),
    " f\n f\n 1 2\n");
}

// Intrinsic functions
unittest {
  check(runMain("print *, abs(-2), mod(-7, 3), modulo(-7, 3), max(1, 5, 3), min(2.5, 1.5), sign(3, -1), int(-2.7), nint(2.5), floor(-1.5),"
      ~ " ceiling(1.2)"), " 2 -1 2 5 1.5 -3 -2 3 -2 2\n");
  check(runMain("print *, sqrt(16.0), exp(0.0), log(1.0), sin(0.0), cos(0.0), atan2(0.0, 1.0), real(3), anint(2.5)"),
    " 4.0 1.0 0.0 0.0 1.0 0.0 3.0 3.0\n");
  check(runMain("print *, iand(6, 3), ior(6, 3), ieor(6, 3), not(0), ishft(1, 4), ishft(16, -4), btest(5, 2), huge(1)"),
    " 2 7 5 -1 16 1 T 9223372036854775807\n");
  check(runMain("real :: x, y(100)\ncall random_seed()\ncall random_number(x)\ncall random_number(y)\n"
      ~ "print *, x >= 0 .and. x < 1, all(y >= 0 .and. y < 1), maxval(y) > minval(y)"), " T T T\n");
  check(runMain("real :: t\ninteger :: c, r\ncall cpu_time(t)\ncall system_clock(c, r)\nprint *, t, c, r"), " 42.0 42000 1000\n");
}

// Layout and STOP
unittest {
  check(runMain("print *, 1 + & ! comment\n\n  ! more\n  & 2; print *, 3\r\n"), " 3\n 3\n");
  check(runMain("print *, 1\nstop\nprint *, 2"), " 1\n");
  check(runMain("stop 3"), "STOP 3\n");
  check(runMain("integer :: i\ndo i = 1, 9\nif (i == 2) stop 'done'\nend do"), "STOP done\n");
  check(run(""), "");
}
