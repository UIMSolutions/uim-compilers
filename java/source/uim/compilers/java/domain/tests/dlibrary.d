module uim.compilers.java.domain.tests.dlibrary;

version (unittest):

import std.algorithm : canFind;
import std.exception : collectException, enforce;
import uim.compilers.java.domain;
import uim.compilers.java.domain.tests.runner;

// D code as an application could have it

enum Color { red, darkGreen }

int twice(int value) @safe { return value * 2; }
string twice(string value) @safe { return value ~ value; }
ubyte small(ubyte value) @safe { return value; }
ulong huge(bool isHuge) @safe { return isHuge ? ulong.max : 7; }
string join(string x, string y = "!", int count = 1) @safe { foreach (_; 0 .. count) { x ~= y; } return x; }
Color next(Color color) @safe { return color == Color.red ? Color.darkGreen : Color.red; }
double[] scaled(const double[] values, double factor) @safe { double[] r; foreach (v; values) { r ~= v * factor; } return r; }
void sortNumbers(int[] values) @safe { import std.algorithm : sort; values.sort; }
int[][] table(int rows) @safe { int[][] r; foreach (i; 0 .. rows) { r ~= new int[i]; } return r; }
string[] words(string text) @safe { import std.array : split; return text.split; }
ubyte[4] address() @safe { return [192, 168, 0, 1]; }
int total(int[] values...) @safe { int sum; foreach (v; values) { sum += v; } return sum; }
int parse(string text) @safe { import std.conv : to; return text.to!int; }
int broken(int index) @safe { auto a = [1, 2]; return a[index]; }
T largest(T)(T x, T y) { return x > y ? x : y; }
void changes(ref int value) @safe { value++; }
wchar letter(char c) @safe { return c; }

class Counter {
  private int _count;
  string label;
  this(string label) @safe { this(label, 0); }
  this(string label, int start) @safe { enforce(start >= 0, "negative start"); this.label = label; _count = start; }
  int count() const @property @safe { return _count; }
  Counter add(int step = 1) @safe { _count += step; return this; }
  Counter copy() @safe { return new Counter(label, _count); }
  static Counter named(string label) @safe { return label.length ? new Counter(label) : null; }
  void merge(Counter other) @safe { _count += other._count; }
  void visit(void delegate(int) action) { action(_count); }
  override string toString() const @safe { import std.conv : to; return label ~ "=" ~ _count.to!string; }
  private void secret() @safe { }
}

struct Point {
  int x, y;
  Point plus(Point other) const @safe { return Point(x + other.x, y + other.y); }
  void move(int dx) @safe { x += dx; }
}

@safe:

private DLibrary createLibrary() {
  auto library = new DLibrary;
  library.addFunctions!(twice, small, huge, join, next, scaled, sortNumbers, table, words, address, total, parse, broken, letter)(
    "tools.Tools");
  library.addFunction!(largest!long)("tools.Tools", "largest");
  library.addType!Counter("tools.Counter").addType!Point("tools.geometry.Point");
  return library;
}

private void prints(string statements, string expected, size_t line = __LINE__) {
  check(run("import tools.*; import tools.geometry.Point; " ~ program(statements), null, ExecutionLimits.init, createLibrary),
    expected, statements, line);
}

private void raises(string statements, string message) {
  auto error = collectException!JavaRuntimeException(run("import tools.*; " ~ program(statements), null,
      ExecutionLimits.init, createLibrary));
  assert(error !is null, statements);
  assert(error.msg == message, error.msg);
  assert(error.sourceLine == 1);
}

private void rejects(string statements, string message) {
  const errors = errorsOf("import tools.*; " ~ program(statements), createLibrary);
  assert(errors.canFind(message), errors);
}

// Functions
unittest {
  prints(`System.out.println(Tools.twice(21) + Tools.twice("ä😀") + Tools.small(255) + " " + Tools.huge(false));`, "42ä😀ä😀255 7\n");
  prints(`System.out.println(Tools.join("a") + Tools.join("b", "?") + Tools.join("c", "-", 3));`, "a!b?c---\n");
  prints(`System.out.println(Tools.next("red") + Tools.largest(3, 5) + Tools.letter('x'));`, "darkGreen5x\n");
  prints(`System.out.println(tools.Tools.twice(1));`, "2\n");
  prints(`java.util.function.IntUnaryOperator f = Tools::twice; System.out.println(f.applyAsInt(4));`, "8\n");
}

// Arrays
unittest {
  prints(`double[] r = Tools.scaled(new double[]{1, 2.5}, 2); System.out.println(r.length + " " + r[1]);`, "2 5.0\n");
  prints(`int[] a = {3, 1, 2}; Tools.sortNumbers(a); System.out.println(java.util.Arrays.toString(a) + Tools.total(a));`, "[1, 2, 3]6\n");
  prints(`int[][] t = Tools.table(3); System.out.println(t.length + "" + t[2].length + t.getClass().getName());`, "32[[I\n");
  prints(`System.out.println(String.join("|", Tools.words("to be or")) + Tools.words("").length);`, "to|be|or0\n");
  prints(`System.out.println(java.util.Arrays.toString(Tools.address()));`, "[-64, -88, 0, 1]\n");
}

// Classes keep their state in D
unittest {
  prints(`Counter c = new Counter("n"); c.add().add(5); System.out.println(c + " " + c.count() + " " + c.label());`, "n=6 6 n\n");
  prints(`Counter c = new Counter("a", 3); Counter d = c.copy(); d.label("b"); c.merge(d); System.out.println(c + " " + d);`, "a=6 b=3\n");
  prints(`Counter c = Counter.named("x"); System.out.println(c.add().equals(c) + " " + c.equals(c.copy()) + " " + Counter.named(""));`,
    "true false null\n");
  prints(`java.util.Map<Point, String> m = new java.util.HashMap<>(); m.put(new Point(1, 2), "a");
    System.out.println(m.get(new Point(0, 1).plus(new Point(1, 1))));`, "a\n");
  prints(`Point p = new Point(1, 2); p.move(4); p.y(9); System.out.println(p.x() + p.y() + " " + new Point().x());`, "14 0\n");
}

// Exceptions
unittest {
  prints(`try { Tools.parse("x"); } catch (dlang.DException e) { System.out.println(e.getMessage().length() > 0); }`, "true\n");
  prints(`try { new Counter("a", -1); } catch (RuntimeException e) { System.out.println(e); }`, "dlang.DException: negative start\n");
  raises(`Tools.small(256);`, "java.lang.IllegalArgumentException: 256 does not fit to the D type ubyte");
  raises(`Tools.next("blue");`, "java.lang.IllegalArgumentException: 'blue' is not a member of Color");
  raises(`Tools.huge(true);`, "java.lang.ArithmeticException: The result 18446744073709551615 of D code does not fit to long");
  raises(`String s = null; Tools.twice(s);`, "java.lang.NullPointerException: D code needs a String");
  raises(`new Counter("a").merge(null);`, "java.lang.NullPointerException: D code needs an instance of Counter");
  raises(`try { Tools.broken(2); } catch (Throwable e) { }`, "D code failed: index [2] is out of bounds for array of length 2");
}

// The compiler checks calls of D code
unittest {
  rejects(`Tools.twice(1.5);`, "'twice' cannot be called with (double)");
  rejects(`String s = Tools.small(1);`, "'int' cannot be converted to 'String'");
  rejects(`Tools.twice$0(1);`, "error");
  rejects(`new Tools();`, "error");
  rejects(`new Counter(null, null, null);`, "error");
  rejects(`new Counter("a").secret();`, "'Counter' has no method 'secret'");
  rejects(`new Counter("a").visit(null);`, "'Counter' has no method 'visit'");
  assert(errorsOf(program("Tools.twice(1);"), createLibrary).canFind("add 'import tools.Tools;'"));
  assert(errorsOf("import tools.*; " ~ program("")).canFind("The package 'tools' is not supported"));
}

// Delegates can use the state of the application
unittest {
  int calls;
  auto library = new DLibrary;
  library.addCall("app.Host", "count", (int step) { calls += step; return calls; });
  check(run(program("app.Host.count(2); System.out.println(app.Host.count(3));"), null, ExecutionLimits.init, library), "5\n");
  assert(calls == 5);
}

// Whole modules
unittest {
  import std.ascii;

  auto library = new DLibrary;
  library.addModule!(std.ascii)("ascii.Ascii").validate();
  check(run(program("System.out.println(ascii.Ascii.isPunctuation('!') + \" \" + ascii.Ascii.isUpper('a'));"), null,
      ExecutionLimits.init, library), "true false\n");
}

// Registration
unittest {
  auto library = createLibrary();
  library.validate();
  assert(library.classNames == ["tools.Counter", "tools.Tools", "tools.geometry.Point"]);
  assert(library.signaturesOf("Point").canFind("Point plus(Point)"));
  assert(library.signaturesOf("tools.Counter").canFind("Counter(String, int)"));
  assert(library.signaturesOf("Missing") is null);

  assert(collectException!ValidationException(library.addFunctions!twice("Tools")));
  assert(collectException!ValidationException(library.addFunctions!twice("tools.String")));
  assert(collectException!ValidationException(library.addFunctions!twice("java.util.Tools")));
  assert(collectException!ValidationException(library.addFunctions!twice("tools.Bad Name")));
  assert(collectException!ValidationException(library.addFunctions!twice("tools.Counter")));
  assert(collectException!ValidationException(library.addFunctions!changes("tools.More")));

  static Point origin() { return Point(); }
  auto incomplete = new DLibrary;
  incomplete.addCall("tools.Tools", "origin", &origin);
  assert(collectException!ValidationException(incomplete.validate()));
}

// D code counts as steps, and its results as memory
unittest {
  ExecutionLimits limits;
  limits.maxSteps = 1_000_000;
  assert(collectException!LimitExceededException(run("import tools.*; " ~ program(`while (true) Tools.twice(1);`), null, limits, createLibrary)));
  limits.maxSteps = ulong.max;
  limits.maxTextLength = 10_000;
  assert(collectException!LimitExceededException(run("import tools.*; " ~ program(`String s = "a"; while (true) s = Tools.twice(s);`), null,
      limits, createLibrary)));
}
