module uim.compilers.java.domain.tests.sandbox;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException;
import uim.compilers.java.domain;
import uim.compilers.java.domain.tests.runner;

@safe:

private void fails(string statements, string message, uint line = 1, string members = null) {
  auto error = collectException!JavaRuntimeException(run(program(statements, members)));
  assert(error !is null, statements);
  assert(error.msg == message, error.msg);
  assert(error.sourceLine == line, statements);
}

private void exceeds(string statements, string message, string members = null) {
  ExecutionLimits limits;
  limits.maxSteps = 5_000_000;
  limits.maxCells = 1_500_000;
  auto error = collectException!LimitExceededException(run(program(statements, members), null, limits));
  assert(error !is null, statements);
  assert(error.msg.canFind(message), statements ~ ": " ~ error.msg);
}

// Uncaught exceptions carry the source line
unittest {
  fails("int a = 0;\nSystem.out.println(1 / a);", "java.lang.ArithmeticException: / by zero", 2);
  fails("int[] a = {1};\na[1]++;", "java.lang.ArrayIndexOutOfBoundsException: Index 1 out of bounds for length 1", 2);
  fails("throw new IllegalStateException();", "java.lang.IllegalStateException");
  fails("try { throw new Exception(\"a\"); } finally {\nint x = 1; }", "java.lang.Exception: a");
  fails("f();", "java.lang.StackOverflowError", 2, "static void f() { f(); }");
}

// Limits
unittest {
  enum steps = "too many steps", memory = "too much memory", text = "string is too long";
  exceeds("while (true) ;", steps);
  exceeds("while (true) System.out.println(\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\");", "printed too much");
  exceeds("int[] a = new int[Integer.MAX_VALUE];", memory);
  exceeds("int[][][] a = new int[100000][100000][10];", memory);
  exceeds("Object o = null; while (true) o = new Object[]{o, new int[100]};", memory);
  exceeds("java.util.List<int[]> l = new java.util.ArrayList<>(); while (true) l.add(new int[10000]);", memory);
  exceeds("String s = \"a\"; while (true) s += s;", text);
  exceeds("StringBuilder s = new StringBuilder(\"a\"); while (true) s.append(s);", text);
  exceeds("System.out.println(\"a\".repeat(2000000000));", text);
  exceeds("System.out.println(String.format(\"%1999999999d\", 1));", text);
}

// Operations on large values count as many steps
unittest {
  enum large = "String s = \"a\".repeat(1000000), t = s + \"\"; ";
  foreach (statement; ["s.indexOf(\"b\");", "s.equals(t);", "s.compareTo(t);", "s.replace('a', 'b');", "s.toCharArray();",
      "s.toUpperCase();", "String.format(\"%.1000000f\", 1.0);"]) {
    exceeds(large ~ "while (true) " ~ statement, "too many steps");
  }
  exceeds("System.out.println(\"a\".repeat(100).matches(\"(a|a)*b\"));", "too many steps");
}

// The program cannot catch the limits
unittest {
  exceeds("while (true) { try { while (true) ; } catch (Throwable e) { } finally { } }", "too many steps");
}

// Memory that is not used anymore is available again
unittest {
  check(run(program("int n = 0; for (int i = 0; i < 3000; i++) n += new int[10000].length; System.out.println(n);")), "30000000\n");
}

// The host can abort a running program
unittest {
  MachineHost host;
  host.write = (const(char)[] text) {};
  host.checkpoint = () { throw new LimitExceededException("Timeout"); };
  auto machine = new VirtualMachine(compileJava(program("while (true) ;")).bytecode, ExecutionLimits.init, host);
  assert(collectException!LimitExceededException(machine.run()).msg == "Timeout");
}
