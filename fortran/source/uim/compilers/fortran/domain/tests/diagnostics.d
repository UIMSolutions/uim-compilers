module uim.compilers.fortran.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import uim.compilers.fortran.domain;
import uim.compilers.fortran.domain.tests.runner;

@safe:

private void rejects(string source, string message, size_t line = __LINE__) {
  import std.conv : to;

  source ~= "\nend";
  assert(!compileFortran(source).succeeded, "line " ~ line.to!string ~ ": " ~ source[0 .. $ > 200 ? 200 : $]);
  assert(errorsOf(source).canFind(message), "line " ~ line.to!string ~ ": " ~ errorsOf(source));
}

// Positions, and one message per mistake
unittest {
  check(errorsOf("print *, 1\nx = 'a' + 1\nend"), "2:1: warning: 'x' has no declaration and is implicitly REAL\n"
      ~ "2:9: error: '+' needs two numbers, not CHARACTER and INTEGER");
  check(errorsOf("integer :: x\nx = 1 +\nx = )\nend"),
    "2:8: error: Expected an expression but found the end of the line\n3:5: error: Expected an expression but found ')'");
  check(errorsOf("implicit none\ny = 1\ny = y + 1\nend"), "2:1: error: 'y' has no declaration");
  check(errorsOf("integer :: x\nprint *, x\nend"), "2:10: warning: Variable 'x' is used but never assigned");
  check(errorsOf("if (1 + ) then\nprint *, 1\nelse\nprint *, 2\nend if\nend"), "1:9: error: Expected an expression but found ')'");
  check(errorsOf("integer :: i\ndo i = 1\nprint *, i\nend do\nend"), "2:9: error: Expected ',' but found the end of the line");
  check(errorsOf("print *, sqrt(4)\nend"), "1:15: warning: SQRT needs a REAL argument, the INTEGER is converted");
}

unittest {
  // Structure
  rejects("print *, 'abc", "Missing closing quote");
  rejects("print *, 1 # 2", "Unexpected character '#'");
  rejects("print *, 1 .foo. 2", "Unknown operator .foo.");
  rejects("print *, 9223372036854775808", "Number out of range");
  rejects("integer :: i\ndo i = 1, 2", "Expected END DO but found 'end' (block starts on line 2)");
  rejects("if (.true.) then\nend do\nend if", "Expected END IF but found 'end'");
  rejects("end if", "END IF without matching start");
  rejects("foo 1", "Unknown statement 'foo'");
  rejects("print *, 1\ninteger :: i", "Declarations have to precede");
  rejects("program p\nprint *, 1\nend program q", "Expected the name 'p'");
  rejects("do 10 i = 1, 2\nprint *, i", "The label 10 that ends the DO loop is missing");
  assert(!compileFortran("subroutine s\nend").succeeded);
  assert(!compileFortran("print *, 1").succeeded);

  // Names and types
  rejects("integer :: i\nreal :: i", "'i' is already declared");
  rejects("integer :: i\ni = 'a'", "The value has to be INTEGER but is CHARACTER");
  rejects("integer :: i\nif (i) i = 1", "The condition has to be LOGICAL but is INTEGER");
  rejects("integer, parameter :: n = 1\nn = 2", "'n' is a constant");
  rejects("integer :: i\ninteger :: n = i", "'i' is not constant");
  rejects("print *, .true. == .false.", ".EQV.");
  rejects("print *, foo(1)", "'foo' is neither an array nor a function");
  rejects("call foo", "There is no SUBROUTINE named 'foo'");
  rejects("print *, sqrt(1.0, 2.0)", "SQRT needs 1 argument(s)");
  rejects("print *, 1 / 0", "Division by zero");
  rejects("print *, sqrt(-1.0)", "SQRT needs a non-negative argument");
  rejects("complex :: c", "COMPLEX numbers are not supported");
  rejects("use foo", "The module 'foo' has to be defined before its use");
  rejects("open(1, file='x')", "files are not supported");
  rejects("write(7, *) 1", "Files are not supported");

  // Arrays
  rejects("integer :: a(3)\na(4) = 1", "The subscript 4 is outside of 1:3");
  rejects("integer :: a(3)\nprint *, a(1, 2)", "'a' has 1 dimension(s), not 2");
  rejects("integer :: a(3), i\ni = a", "An array cannot be assigned to a single value");
  rejects("integer :: a(3), b(2, 2)\na = b", "The value has 2 dimension(s), not 1");
  rejects("integer :: a(3)\nprint *, a(::0)", "The step cannot be 0");
  rejects("integer :: a(3), i\ni = a(1:2)", "An array cannot be assigned to a single value");
  rejects("integer :: a(3, 3), b(3)\nb = a(:, 1:2)", "The value has 2 dimension(s), not 1");
  rejects("integer :: a(3)\nprint *, a(1.5)", "The subscript has to be INTEGER but is REAL");
  rejects("character(3) :: s\nprint *, s(1:3:2)", "Substrings cannot have a step");
  rejects("integer :: i\nprint *, abs(1:2)", "A range is only allowed");
  rejects("integer :: n = 3\ninteger :: a(n)", "'n' is not constant");
  rejects("integer :: a(:)", "needs a size or ALLOCATABLE");
  rejects("integer :: a(3)\nallocate(a(3))", "is not an ALLOCATABLE array");

  // Control flow
  rejects("exit", "EXIT outside of a DO loop");
  rejects("do\ncycle foo\nend do", "no surrounding DO loop named 'foo'");
  rejects("goto 10", "The label 10 does not exist");
  rejects("goto 10\nif (.true.) then\n10 continue\nend if", "GOTO cannot jump into a block");
  rejects("integer :: i\ndo i = 1, 3\ni = 5\nend do", "cannot be changed inside of its DO loop");
  rejects("real :: x\ndo x = 1, 3\nend do", "The loop variable has to be a single INTEGER");
  rejects("integer :: i\ndo i = 1, 3, 0\nend do", "The step cannot be 0");
  rejects("return", "RETURN is only allowed in procedures");

  // Procedures
  enum procedures = "\ncontains\nsubroutine s(n, a)\ninteger, intent(inout) :: n\nreal, intent(in) :: a(:)\n%\nend subroutine\n";
  import std.array : replace;

  rejects("real :: a(2) = 0\ncall s(1, a)" ~ procedures.replace("%", ""), "Argument 1 of 's' has to be a variable");
  rejects("real :: a(2) = 0\ncall s(1.0, a)" ~ procedures.replace("%", ""), "has to be INTEGER but is REAL");
  rejects("integer :: i\ncall s(i, 1.0)" ~ procedures.replace("%", ""), "Argument 2 of 's' has to be an array");
  rejects("integer :: i\ncall s(i)" ~ procedures.replace("%", ""), "'s' needs 2 argument(s), not 1");
  rejects("print *, 1" ~ procedures.replace("%", "a(1) = 1"), "INTENT(IN)");
  rejects("print *, s(1)" ~ procedures.replace("%", ""), "is a SUBROUTINE and needs CALL");
  rejects("print *, f()\ncontains\ncharacter(*) function f()\nf = 'a'\nend function", "cannot be '*'");
  assert(errorsOf("print *, 1\nend\nfunction f(n)\nend").canFind("Variable 'f' is used but never assigned"));
}

// Modules
unittest {
  enum m = "module m\nprivate\ninteger, public :: x = 1\ninteger :: y = 2\npublic :: f\ncontains\ninteger function f()\nf = y\n"
    ~ "end function\nend module m\n";
  rejects(m ~ "program p\nuse m\nimplicit none\nprint *, y", "'y' has no declaration");
  rejects(m ~ "program p\nuse m, only: y\nprint *, 1", "The module 'm' has no public name 'y'");
  rejects(m ~ "program p\nuse m, only: x\nprint *, f()", "'f' is neither an array nor a function");
  rejects(m ~ "program p\nprint *, f()", "'f' is neither an array nor a function");
  rejects(m ~ "program p\nuse m\ninteger :: x", "'x' already comes from a module");
  rejects(m ~ "module n\ninteger :: x\nend module\nprogram p\nuse m\nuse n\nprint *, x", "'x' comes from several modules");
  rejects("module a\nuse b\nend module\nmodule b\nend module\nprint *, 1", "The module 'b' has to be defined before its use");
  rejects("module a\nprint *, 1\nend module\nprint *, 1", "Modules can only contain");
  rejects("module a\nend module\nmodule a\nend module\nprint *, 1", "several modules named 'a'");
  rejects("integer :: n\nprivate :: n", "PRIVATE is only allowed in modules");
  assert(!compileFortran(m).succeeded);

  // Using modules repeatedly must not take exponential time
  import std.conv : to;

  string chain = "module m0\ninteger :: x = 5\nend module\n";
  foreach (i; 1 .. 60) {
    chain ~= "module m" ~ i.to!string ~ "\n" ~ ("use m" ~ (i - 1).to!string ~ "\n").replicate(2) ~ "end module\n";
  }
  check(run(chain ~ "program p\nuse m59\nprint *, x\nend"), " 5\n");
}

// Hostile nesting must be rejected instead of overflowing the stack
unittest {
  enum count = 50_000;
  rejects("x = " ~ "(".replicate(count), "too complex");
  rejects("x = " ~ "1**".replicate(count) ~ "1", "too complex");
  rejects("x = 1" ~ "+a".replicate(count), "too complex");
  rejects("x = " ~ "a(".replicate(count), "too complex");
  rejects("x = " ~ "a(:".replicate(count), "too complex");
  rejects("x = " ~ "[".replicate(count), "too complex");
  rejects("print *, " ~ "(".replicate(count) ~ "1, i = 1, 2)", "too complex");
  rejects("l = " ~ ".not.".replicate(count) ~ ".true.", "too complex");
  rejects("do\n".replicate(count), "nested too deeply");
  rejects("if (.true.) then\n".replicate(count), "nested too deeply");
  compileFortran("x = " ~ "-".replicate(count) ~ "1\nend");
}

// Every prefix and suffix of a program is handled without crashing
unittest {
  enum source = "module m\nprivate :: q\nreal, public :: q(4)\nend module\nprogram p\nuse m, only: r => q\nuse iso_fortran_env\nimplicit none\ninteger, parameter :: n = 3\nreal, allocatable :: a(:, :)\n"
    ~ "character(len=5) :: s = 'ä''b'\ninteger :: i, b(n) = [(1, i = 1, 3)]\nouter: do i = 1, n, 2\nif (i > 1 .and. b(i) /= 2) then\n"
    ~ "exit outer\nelse if (i == 1) then\nwrite(*, '(I5, F8.2)', advance='no') i, 1.5e0_8\nelse\nread(*, *, iostat=i) b, (b(i), i = 1, 2)\n"
    ~ "end if\nend do outer\nselect case (i)\ncase (1:2, 5)\ncall t(b(1), s(2:3))\ncase default\n10 allocate(a(2, 0:3))\na(:, 0:3:2) = 1\nr(b) = r(::2)\nend select\n"
    ~ "contains\nrecursive subroutine t(x, y)\ninteger, intent(inout) :: x\ncharacter(*) :: y\nx = x ** 2 & \n  + 1\nend subroutine t\nend program p";
  foreach (i; 0 .. source.length) {
    if ((source[i] & 0xC0) != 0x80) {
      compileFortran(source[0 .. i]);
      compileFortran(source[i .. $]);
      compileFortran(source[0 .. i] ~ source[(i + 7 < $ && (source[i + 7] & 0xC0) != 0x80 ? i + 7 : i) .. $]);
    }
  }
}
