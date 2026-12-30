module uim.compilers.java.domain.tests.language;

version (unittest):

import uim.compilers.java.domain.tests.runner;

@safe:

// Small programs, one topic each. Larger ones are in tests/programs.

private void prints(string statements, string expected, string members = null, size_t line = __LINE__) {
  check(run(program(statements, members)), expected, statements, line);
}

// Numbers
unittest {
  prints(`System.out.println(7 / 2 + " " + -7 / 2 + " " + -7 % 3 + " " + 7 / 2.0);`, "3 -3 -1 3.5\n");
  prints(`System.out.println(Integer.MAX_VALUE + 1);`, "-2147483648\n");
  prints(`System.out.println((byte) 200 + " " + (int) 3.99 + " " + (int) 1e20 + " " + (char) 98);`, "-56 3 2147483647 b\n");
  prints(`System.out.println((-16 >> 2) + " " + (-16 >>> 28) + " " + (1L << 40));`, "-4 15 1099511627776\n");
  prints(`System.out.println(0.1 + 0.2 + " " + 1e10 + " " + 1.0f / 3 + " " + 1.0 / 0);`,
    "0.30000000000000004 1.0E10 0.33333334 Infinity\n");
  prints(`int i = 5; i = i++ + ++i; i += 3.7; System.out.println(i);`, "15\n");
}

// Strings
unittest {
  prints(`String s = "a"; s += 1 + 2; s = 1 + 2 + s; System.out.println(s + 'c' + null);`, "3a3cnull\n");
  prints(`System.out.println("Grüße 😀".length() + " " + "Grüße".toUpperCase());`, "8 GRÜSSE\n");
  prints("String s = \"\"\"\n    a\n      \"b\"\\\n    c\n    \"\"\"; System.out.print(s);", "a\n  \"b\"c\n");
  prints(`System.out.println("a1b22".replaceAll("([0-9]+)", "<$1>") + "x".repeat(3));`, "a<1>b<22>xxx\n");
}

// Statements
unittest {
  prints(`outer: for (int i = 0; ; i++) { for (int j = 0; j < 3; j++) { if (i * j == 4) break outer; if (j > i) continue outer;
    System.out.print(i + j); } }`, "012234"[0 .. 5]);
  prints(`switch (2) { case 1: System.out.print("1"); case 2: System.out.print("2"); case 3: System.out.print("3"); break;
    default: System.out.print("d"); }`, "23");
  prints(`Object o = 5; System.out.println(switch (o) { case String s -> s; case Integer i when i > 9 -> "big";
    case Integer i -> "small"; default -> "?"; });`, "small\n");
  prints(`System.out.println(f());`, "finally\n1\n",
    `static int f() { int x = 1; try { return x; } finally { x = 2; System.out.println("finally"); } }`);
}

// Classes
unittest {
  prints(`new B();`, "B 0\nB 7\n", `static class A { A() { show(); } void show() { } }
    static class B extends A { int x = 7; B() { show(); } void show() { System.out.println("B " + x); } }`);
  prints(`System.out.println(new P(1, "a") + " " + new P(1, "a").equals(new P(1, "a")));`, "P[x=1, s=a] true\n",
    `record P(int x, String s) { }`);
  prints(`for (E e : E.values()) System.out.print(e + e.f() + e.ordinal() + " ");`, "Xx0 Yy1 ",
    `enum E { X, Y { String f() { return "y"; } }; String f() { return "x"; } }`);
  prints(`int[] n = {0}; Runnable r = () -> n[0]++; r.run(); r.run(); System.out.println(n[0]);`, "2\n");
}

// The common type of several values can be a shared interface
unittest {
  enum members = `interface Shape { int area(); } record A(int area) implements Shape { } record B(int area) implements Shape { }`;
  prints(`java.util.List<Shape> l = java.util.List.of(new A(1), new B(2)); System.out.println(l);`,
    "[A[area=1], B[area=2]]\n", members);
  prints(`for (Shape s : java.util.List.of(new A(1), new B(2))) System.out.print(s.area());`, "12", members);
}

// Input
unittest {
  check(run(program(`java.util.Scanner s = new java.util.Scanner(System.in); int a = s.nextInt(), b = s.nextInt(); s.nextLine();
    System.out.println(a * b + s.nextLine());`), ["6 7", "!"]), "42!\n");
}
