module uim.compilers.python.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.python.domain;
import uim.compilers.python.domain.tests.runner;

@safe:

private void fails(string source, string message, uint line, string[] input = null) {
  auto error = collectException!PythonRuntimeException(run(source, input));
  assert(error !is null, source);
  assert(error.msg == message, error.msg);
  assert(error.sourceLine == line, source);
}

private void exceeds(string source, string message) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  auto error = collectException!LimitExceededException(run(source, null, limits));
  assert(error !is null, source);
  assert(error.msg.canFind(message), source ~ ": " ~ error.msg);
}

// Uncaught exceptions carry the source line
unittest {
  fails("a = 1\nprint(a / 0)", "ZeroDivisionError: division by zero", 2);
  fails("def f():\n  return {}['k']\nf()", "KeyError: 'k'", 2);
  fails("x = [1]\nx[1]", "IndexError: list index out of range", 2);
  fails("print(undefined)", "NameError: name 'undefined' is not defined", 1);
  fails("class E(Exception): pass\n\nraise E", "E", 3);
  fails("input()", "EOFError: EOF when reading a line", 1);
  fails("try:\n  1 / 0\nfinally:\n  x = 1", "ZeroDivisionError: division by zero", 2);
  fails("def f(): return f()\nf()", "RecursionError: maximum recursion depth exceeded", 1);
}

// Limits
unittest {
  exceeds("while True: pass", "too many steps");
  exceeds("sum(range(10 ** 18))", "too many steps");
  exceeds("while True: print('x' * 100)", "printed too much");
  exceeds("a = [0] * 10 ** 12", "too much memory");
  exceeds("a = []\nwhile True: a.append([0] * 100)", "too much memory");
  exceeds("a = {}\nfor i in range(10 ** 5): a[i] = 'x' * i", "too much memory");
  exceeds("def f(n):\n  x = [0] * 100000\n  return f(n)\nf(0)", "too much memory");
  exceeds("a = 'x'\nwhile True: a += a", "string is too long");
  exceeds("print(f'{1:>9999999999}')", "string is too long");
  exceeds("a = 3\nwhile True: a *= a", "integer that is too large");
  exceeds("10 ** 10 ** 10", "integer that is too large");
  exceeds("1 << 10 ** 9", "integer that is too large");
  // Equal hashes make every access slow
  exceeds("class K:\n  def __hash__(self): return 1\nd = {}\nwhile True: d[K()] = 1", "too many steps");
}

// The program cannot catch the limits
unittest {
  exceeds("while True:\n  try:\n    while True: pass\n  except BaseException: pass\n  finally: pass", "too many steps");
}

// Recursion inside of the host ends with an exception of the program
unittest {
  enum caught = "\nexcept RecursionError: print('caught')";
  check(run("a = []\nfor i in range(100000): a = [a]\ntry: print(a)" ~ caught), "caught\n");
  check(run("a = []\nfor i in range(100000): a = (a,)\ntry: hash(a)" ~ caught), "caught\n");
  check(run("class A:\n  def __str__(self): return str(self)\ntry: print(A())" ~ caught), "caught\n");
  check(run("def g():\n  yield from g()\ntry: list(g())" ~ caught), "caught\n");
}

// Memory that is not used anymore is available again
unittest {
  check(run("for i in range(3000): x = [0] * 10000\nprint('ok')"), "ok\n");
}

// Containers can be changed at any time
unittest {
  check(run("a = [3, 2, 1]\na.sort(key=lambda x: a.append(1) or x)\nprint(a)"), "[1, 2, 3]\n");
  check(run("a = [1, 2]\nfor x in a:\n  if len(a) < 5: a.append(x)\nprint(a)"), "[1, 2, 1, 2, 1]\n");
  fails("a = {1: 1}\nfor x in a: a[x + 1] = 1", "RuntimeError: dictionary changed size during iteration", 2);
}

// The host can abort a running program
unittest {
  MachineHost host;
  host.write = (const(char)[] text) {};
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto machine = new VirtualMachine(compilePython("while True: pass").bytecode, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(machine.run()).msg == "Timeout");
}
