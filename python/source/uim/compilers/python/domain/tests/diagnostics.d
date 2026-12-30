module uim.compilers.python.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind;
import std.array : replicate;
import uim.compilers.python.domain;
import uim.compilers.python.domain.tests.runner;

@safe:

private void rejects(string source, string message) {
  assert(!compilePython(source).succeeded, source);
  assert(errorsOf(source).canFind(message), errorsOf(source));
}

unittest {
  // Every broken statement is reported, but only once
  check(errorsOf("x = 1 +\ny = )\nprint(1)"),
    "1:8: error: Expected an expression but found the end of the line\n"
      ~ "2:5: error: Expected an expression but found ')'");
  check(errorsOf("print(x)"), "1:7: warning: Name 'x' is not defined");
  check(errorsOf("def f(\n  a):\n  return ä\nf(1)"), "3:10: warning: Name 'ä' is not defined");
  check(errorsOf("print(f'{1}é{y}')"), "1:14: warning: Name 'y' is not defined");
  check(errorsOf("def f():\n  global g\n  g = 1\nf()\nprint(g)"), "");

  rejects("print('abc", "Missing closing quote");
  rejects("print(1 $ 2)", "Unexpected character '$'");
  rejects("x = 012", "Invalid number '012'");
  rejects("x = 1__0", "Invalid number");
  rejects("x = '\\x1'", "Invalid escape sequence '\\x'");
  rejects("if 1:\nprint(1)", "Expected an indented block but found 'print'");
  rejects("  x = 1", "Unexpected indentation");
  rejects("if 1:\n    x = 1\n  y = 2", "does not match any outer block");
  rejects("return 1", "'return' outside of a function");
  rejects("yield 1", "'yield' outside of a function");
  rejects("break", "'break' outside of a loop");
  rejects("while 1:\n  def f():\n    continue", "'continue' outside of a loop");
  rejects("f() = 1", "Cannot assign to this expression");
  rejects("*a, *b = x", "Only one '*'");
  rejects("del f()", "cannot be deleted");
  rejects("def f(a, a): pass", "Duplicate parameter 'a'");
  rejects("def f(a=1, b): pass", "needs a default value");
  rejects("f(a=1, a=2)", "is given twice");
  rejects("f(a=1, 2)", "Positional arguments have to come first");
  rejects("def f():\n  nonlocal x", "No surrounding function has a variable 'x'");
  rejects("def f():\n  x = 1\n  global x", "used before its declaration");
  rejects("try:\n  pass", "Expected 'except' or 'finally'");
  rejects("import os", "Module 'os' is not available");
  rejects("async def f(): pass", "Asynchronous code is not supported");
  rejects("x = b'a'", "Bytes literals are not supported");
  rejects("print(f'{')", "Missing '}'");
  rejects("print(f'}')", "Unexpected '}'");
  rejects("match x:\n  case 1: pass", "Expected the end of the line but found 'x'");
}

// Deeply nested programs must not exhaust the stack of the host
unittest {
  foreach (source; ["(".replicate(5000), "x = " ~ "-".replicate(5000) ~ "1", "x = " ~ "not ".replicate(5000) ~ "1",
      "x = " ~ "2 ** ".replicate(5000) ~ "1", "x = " ~ "1 if 1 else ".replicate(5000) ~ "1",
      "x = " ~ "lambda: ".replicate(5000) ~ "1", "with " ~ "a, ".replicate(5000) ~ "a: pass",
      "x = [0 " ~ "for a in b ".replicate(5000) ~ "]"]) {
    rejects(source, "nested too deeply");
  }
  rejects("x = " ~ "1 + ".replicate(5000) ~ "1", "too complex");
  rejects("x = a" ~ ".b".replicate(5000), "too complex");
  rejects("x = " ~ "f\"{".replicate(2000), "nested too deeply");
}
