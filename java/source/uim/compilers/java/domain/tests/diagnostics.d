module uim.compilers.java.domain.tests.diagnostics;

version (unittest):

import std.algorithm : canFind, count, endsWith;
import std.array : replicate;
import uim.compilers.java.domain;
import uim.compilers.java.domain.tests.runner;

@safe:

/// The statements have exactly one error with this message.
private void rejects(string statements, string message, string members = null, size_t line = __LINE__) {
  const errors = errorsOf(program(statements, members));
  check(errors[errors.canFind("error: ") ? errors.length - tail(errors) : 0 .. $], message, statements, line);
}

private size_t tail(string errors) {
  import std.string : indexOf;

  return errors.length - errors.indexOf("error: ") - "error: ".length;
}

private void accepts(string statements, string members = null, size_t line = __LINE__) {
  check(errorsOf(program(statements, members)), "", statements, line);
}

private enum entry = " class Start { public static void main(String[] args) { } }";

// Position
unittest {
  check(errorsOf("class A {\n  int x = \"s\";\n}" ~ entry), "2:11: error: 'String' cannot be converted to 'int'");
}

// Syntax
unittest {
  rejects(`int x = ;`, "Expected an expression instead of ';'");
  rejects(`1 + 2;`, "This expression is not a statement");
  rejects(`int x = 2147483648;`, "The integer number is too large");
  rejects(`String s = "\q";`, "Invalid escape sequence");
  rejects(`continue;`, "'continue' outside of a loop");
}

// Types
unittest {
  rejects(`byte b = 200;`, "The conversion from 'int' to 'byte' may lose information, use a cast");
  rejects(`if (1) { }`, "A condition has to be 'boolean', not 'int'");
  rejects(`Integer i = (Integer) "a";`, "'String' cannot be cast to 'Integer'");
  rejects(`java.util.List<int> l;`, "Type arguments cannot be primitive, use 'Integer' instead of 'int'");
  rejects(`java.util.List<Object> l = new java.util.ArrayList<String>();`,
    "'ArrayList<String>' cannot be converted to 'List<Object>'");
  rejects(`java.util.function.Supplier<Integer> r = () -> "s";`, "'String' cannot be converted to 'Integer'");
  rejects(`var x = null;`, "'var' needs an initial value with a type of its own");
  accepts(`byte b = 100; b += 100; long l = 'a'; double d = 1L; Object o = 1; final int c = 5; byte e = c;`);
}

// Names
unittest {
  rejects(`undefined = 3;`, "Unknown variable 'undefined'");
  rejects(`Foo f = null;`, "Unknown class 'Foo'");
  rejects(`"a".foo();`, "'String' has no method 'foo'");
  rejects(`int x = 1; { int x = 2; }`, "The variable 'x' is already declared");
}

// Control flow
unittest {
  rejects(`int x; System.out.println(x);`, "The variable 'x' may not have a value yet");
  rejects(`while (true) { } int x;`, "This statement can never be reached");
  rejects(`int n = 0; Runnable r = () -> System.out.println(n); n++;`,
    "The variable 'n' is used in a lambda or inner class, so it must not be changed after its first assignment");
  rejects(`try { } catch (java.io.IOException e) { }`, "The exception 'IOException' is never thrown in the 'try' block");
  accepts(`int x; if (args.length > 0 && (x = 1) > 0) System.out.println(x);`);
  accepts(`int x; while (true) { x = 1; break; } System.out.println(x);`);
}

unittest {
  check(errorsOf("class A { void f() { throw new Exception(); } }" ~ entry),
    "1:22: error: The exception 'Exception' has to be caught or declared with 'throws'");
  foreach (source; ["class A { int f() { } }", "class A { final int x; }", "interface I { void f(); } class A implements I { }",
      "class A extends B { } class B extends A { }", "sealed interface S permits A { } class A implements S { }"]) {
    assert(errorsOf(source ~ entry).canFind("error: "), source);
  }
}

// Warnings do not stop the compilation
unittest {
  auto result = compileJava(program(`String a = "a", b = "b"; System.out.println(a == b);`));
  assert(result.succeeded && result.diagnostics.length == 1);
}

// Broken programs neither crash nor flood the user with messages
unittest {
  assert(errorsOf("").length && errorsOf("\0\x01").length && errorsOf("class").length && errorsOf("class A { \"").length);
  assert(errorsOf("class A { void f() { " ~ "x = 1; ".replicate(1000) ~ "} }").count("\n") <= 51);
  assert(errorsOf(program("int x = " ~ "(".replicate(5000) ~ "1" ~ ")".replicate(5000) ~ ";")).canFind("error: "));
  assert(errorsOf(program("{".replicate(5000) ~ "}".replicate(5000))).canFind("error: "));
}
