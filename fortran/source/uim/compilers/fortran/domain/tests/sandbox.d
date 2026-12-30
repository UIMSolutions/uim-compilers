module uim.compilers.fortran.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.fortran.domain;
import uim.compilers.fortran.domain.tests.runner;

@safe:

private void fails(string source, string message, uint line, string[] input = null) {
  auto error = collectException!FortranRuntimeException(run(source ~ "\nend", input));
  assert(error !is null, source);
  assert(error.msg.canFind(message), source ~ "\n" ~ error.msg);
  assert(error.sourceLine == line, source);
}

private void exceeds(string source, string message) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  auto error = collectException!LimitExceededException(run(source ~ "\nend", null, limits));
  assert(error !is null, source);
  assert(error.msg.canFind(message), source ~ "\n" ~ error.msg);
}

// Runtime errors carry the source line
unittest {
  fails("integer :: a = 0\nprint *, 1 / a", "Division by zero", 2);
  fails("real :: a = 0\nprint *, 1 / a", "Division by zero", 2);
  fails("real :: a = 1e300\na = a * a", "Floating-point overflow", 2);
  fails("integer :: a = huge(1)\na = a + 1", "Integer overflow", 2);
  fails("real :: a = 1e30\ninteger :: i\ni = a", "Integer overflow", 3);
  fails("real :: a = -1\nprint *, sqrt(a)", "SQRT needs", 2);
  fails("integer :: a(3) = 0, i = 4\nprint *, a(i)", "The subscript 4 is outside of 1:3", 2);
  fails("integer :: a(2, 2) = 0, i = 0\na(1, i) = 1", "The subscript 0 is outside of 1:2", 2);
  fails("integer, allocatable :: a(:)\na(1) = 1", "The array is not allocated", 2);
  fails("integer, allocatable :: a(:)\na = 1", "The array is not allocated", 2);
  fails("integer, allocatable :: a(:)\nallocate(a(1))\nallocate(a(1))", "already allocated", 3);
  fails("integer :: a(3), b(2) = 1\na = b", "different shapes", 2);
  fails("integer :: a(3) = 1, b(2) = 1\nprint *, a + b", "different shapes", 2);
  fails("integer :: a(3) = 0, i = 4\nprint *, a(2:i)", "The subscript 4 is outside of 1:3", 2);
  fails("integer :: a(3) = 0, i = 0\nprint *, a(1:2:i)", "The step of an array section cannot be 0", 2);
  fails("integer :: a(3) = 0\na(1:2) = [1, 2, 3]", "different shapes", 2);
  fails("integer :: a(3) = 0\na([1, 5]) = 1", "The subscript 5 is outside of 1:3", 2);
  fails("character(3) :: s = 'abc'\ninteger :: i = 4\nprint *, s(2:i)", "The substring 2:4 is outside of 1:3", 3);
  fails("integer :: i, s = 0\ndo i = 1, 2, s\nend do", "The step of a DO loop cannot be 0", 2);
  fails("integer :: i\nread *, i", "Reading past the end of the input", 2);
  fails("integer :: i\nread *, i", "The input 'x' is not a value of type INTEGER", 2, ["x"]);
  fails("print '(I5)', 1.5", "does not fit", 1);
  fails("print *, 1\nerror stop 'bad'", "ERROR STOP bad", 2);
  fails("integer :: a(2) = 0\ncall s(a)\ncontains\nsubroutine s(v)\ninteger :: v(3)\nv = 1\nend subroutine",
    "smaller than its declaration", 5);
}

// Limits
unittest {
  exceeds("10 goto 10", "too many steps");
  exceeds("do\nend do", "too many steps");
  exceeds("integer :: i\ndo i = 1, huge(1)\nend do", "too many steps");
  exceeds("do\nprint *, 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx'\nend do", "printed too much");
  exceeds("integer :: i\nprint *, (i, i = 1, 100000000)", "too");
  exceeds("print '(9999(9999X), A)', 'a'", "too");
  exceeds("real :: a(3000000)", "too much memory");
  exceeds("real, allocatable :: a(:, :, :)\nallocate(a(4000000000, 4000000000, 4000000000))", "too much memory");
  exceeds("integer :: i\ninteger, allocatable :: a(:)\na = [(i, i = 1, 100000000)]", "too");
  exceeds("integer :: m(1, 1) = 1, i(3000) = 1\nprint *, sum(m(i, i))", "too much memory");
  exceeds("call s\ncontains\nsubroutine s\nreal :: a(10000)\ncall s\nend subroutine", "too much memory");
  exceeds("call s\ncontains\nsubroutine s\ncall s\nend subroutine", "nested calls");
  exceeds("character(len=:), allocatable :: s\ns = 'x'\ndo\ns = s // s\nend do", "string is too long");
  exceeds("integer :: n = 2000000000\nprint *, repeat('ab', n)", "string is too long");
  exceeds("character(60000) :: a, b\ndo\na = 'x'\nb = 'y'\nend do", "too many");
}

// Memory of finished calls is available again
unittest {
  check(run("integer :: i\ndo i = 1, 500\ncall s\nend do\nprint *, 'ok'\ncontains\nsubroutine s\nreal :: a(10000)\n"
      ~ "real, allocatable :: b(:)\nallocate(b(1000))\na(1) = 1\nend subroutine\nend"), " ok\n");
}

// The host can abort a running program
unittest {
  MachineHost host;
  host.write = (const(char)[] text) {};
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto machine = VirtualMachine(compileFortran("10 goto 10\nend").bytecode, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(machine.run()).msg == "Timeout");
}
