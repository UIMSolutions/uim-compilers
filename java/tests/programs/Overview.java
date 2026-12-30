import java.util.*;
import java.util.function.*;
import java.util.stream.*;

/** Enums, records, sealed types, inner classes, exceptions and collections. */
public class Overview {
  enum Color { RED, GREEN { @Override String tag() { return "g!"; } }, BLUE; String tag() { return name().toLowerCase(); } }
  enum Op implements IntBinaryOperator {
    ADD("+") { public int applyAsInt(int a, int b) { return a + b; } },
    MUL("*") { public int applyAsInt(int a, int b) { return a * b; } };
    final String symbol;
    Op(String symbol) { this.symbol = symbol; }
  }
  sealed interface Shape permits Circle, Square, Rect {}
  record Circle(double radius) implements Shape {}
  record Square(double side) implements Shape {}
  record Rect(double w, double h) implements Shape {
    Rect { if (w < 0) throw new IllegalArgumentException("negative: " + w); }
    static Rect unit() { return new Rect(1, 1); }
    double area() { return w * h; }
  }
  static double area(Shape s) {
    return switch (s) {
      case Circle c -> Math.PI * c.radius() * c.radius();
      case Square q -> q.side() * q.side();
      case Rect r when r.w() == r.h() -> -r.area();
      case Rect r -> r.area();
    };
  }
  static abstract class Animal {
    protected String name; static int count;
    { count++; }
    Animal(String name) { this.name = name; init(); }
    void init() { System.out.println("init " + name); }
    abstract String sound();
    public String toString() { return getClass().getSimpleName() + ":" + name + ":" + sound(); }
  }
  static class Dog extends Animal {
    int legs = 4;
    Dog(String n) { super(n); }
    void init() { System.out.println("dog init " + legs); }
    String sound() { return "Woof"; }
  }
  class Inner { int v = base * 2; class Deep { int w = v + base; } }
  int base = 21;
  static <T extends Comparable<T>> T max(List<? extends T> list) {
    T best = null;
    for (T t : list) if (best == null || t.compareTo(best) > 0) best = t;
    return best;
  }
  static int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
  static int tryIt(int k) {
    try { if (k == 0) return 1; if (k == 1) throw new IllegalStateException("k"); System.out.println("body"); }
    catch (IllegalStateException e) { System.out.println("caught " + e.getMessage()); return 2; }
    finally { System.out.println("finally " + k); }
    return 3;
  }
  static int sum(int... xs) { int s = 0; for (int x : xs) s += x; return s; }
  static String kind(Object o) {
    if (o instanceof Integer i && i > 10) return "big " + i;
    if (!(o instanceof String s)) return "other " + o;
    return "str " + s.length();
  }
  static class Res implements AutoCloseable {
    String n; Res(String n) { this.n = n; System.out.println("open " + n); }
    public void close() { System.out.println("close " + n); }
  }
  public static void main(String[] args) throws Exception {
    for (Color c : Color.values()) System.out.print(c + "/" + c.ordinal() + "/" + c.tag() + " ");
    System.out.println(Color.valueOf("BLUE").compareTo(Color.RED));
    try { Color.valueOf("X"); } catch (IllegalArgumentException e) { System.out.println(e.getMessage()); }
    for (Op o : Op.values()) System.out.println(o + o.symbol + o.applyAsInt(6, 7) + " " + o.getClass() + " " + o.getDeclaringClass());
    for (Shape s : new Shape[]{new Circle(1.5), new Square(2), new Rect(2, 3), Rect.unit()}) System.out.println(s + " " + area(s) + " " + s.hashCode());
    System.out.println(new Rect(1, 2).equals(new Rect(1, 2)) + " " + new Rect(1, 2).equals(null));
    try { new Rect(-1, 0); } catch (IllegalArgumentException e) { System.out.println(e); }
    Animal d = new Dog("Rex"); System.out.println(d + " " + Animal.count);
    Overview outer = new Overview(); Overview.Inner in = outer.new Inner(); Overview.Inner.Deep deep = in.new Deep(); System.out.println(in.v + " " + deep.w);
    System.out.println(max(Arrays.asList(3, 9, 2)) + max(List.of("a", "zz", "m")));
    System.out.println(fib(20));
    for (int k = 0; k < 3; k++) System.out.println(tryIt(k));
    System.out.println(sum() + sum(1) + sum(1, 2, 3));
    System.out.println(kind(5) + kind(50) + kind("hey") + kind(null));
    try (Res a = new Res("a"); Res b = new Res("b")) { System.out.println("in"); throw new RuntimeException("x"); } catch (RuntimeException e) { System.out.println("after " + e); }
    int[][] grid = new int[3][4]; grid[1][2] = 7; System.out.println(Arrays.deepToString(grid)); int[][] jag = {{1}, {2, 3}, {}}; System.out.println(jag[1].length + Arrays.toString(jag[1]));
    Map<String, Integer> counts = new TreeMap<>(); for (String w : "the cat the dog the end".split(" ")) counts.merge(w, 1, Integer::sum); System.out.println(counts);
    Map<String, List<Integer>> hm = new HashMap<>(); for (int i = 0; i < 20; i++) hm.computeIfAbsent("k" + i % 7, k -> new ArrayList<>()).add(i); System.out.println(hm);
    System.out.println(IntStream.rangeClosed(1, 5).mapToObj(i -> "n" + i).collect(Collectors.joining(",", "[", "]")));
    System.out.println(Stream.of("x", "yy", "zzz", "ww").collect(Collectors.groupingBy(String::length, Collectors.counting())));
    System.out.println(Stream.iterate(1, x -> x * 2).limit(10).filter(x -> x > 10).map(String::valueOf).toList());
    List<String> names = new ArrayList<>(List.of("bob", "Al", "christine", "dave")); names.sort(Comparator.comparing(String::length).thenComparing(Comparator.reverseOrder())); System.out.println(names);
    StringBuilder sb = new StringBuilder(); outer: for (int i = 0; i < 5; i++) { for (int j = 0; j < 5; j++) { if (j == 3) continue outer; if (i == 3) break outer; sb.append(i * j).append(' '); } } System.out.println(sb.reverse());
    String day = "TUE"; switch (day) { case "MON": System.out.println("m"); case "TUE": System.out.println("t"); case "WED": System.out.println("w"); break; default: System.out.println("d"); }
    int q = switch (day) { case "MON", "TUE" -> { int z = 5; yield z * 2; } default -> 0; }; System.out.println(q);
    long big = Integer.MAX_VALUE; big++; int ov = Integer.MAX_VALUE; ov++; System.out.println(big + " " + ov + " " + (byte) 200 + " " + (char) 66 + " " + (int) 'x' + " " + (5 / 2) + (-5 / 2) + (-5 % 3) + (5.0 / 2) + " " + (1 << 33) + " " + (1L << 33) + " " + (-16 >>> 28) + " " + (-16 >> 2));
    System.out.println(1.0f / 3 + " " + 1.0 / 3 + " " + 1e10 + " " + 100.0 + " " + 1e-5 + " " + (float) 1e10 + " " + 0.1f + " " + (0.1f + 0.2) + " " + (double) 0.1f + " " + 1.0 / 0 + " " + 0.0 / 0 + " " + (int) 3.99e20 + " " + (long) -2.7 + " " + Double.MIN_VALUE + " " + Float.MAX_VALUE);
    char ch = 'a'; ch += 2; ch++; System.out.println(ch + 1); System.out.println(ch); System.out.println((char) (ch + 1)); short sh = 10; sh *= 1.5; System.out.println(sh); int xx = 5; xx += 3.7; System.out.println(xx);
    Supplier<Supplier<String>> ss = () -> () -> "nested"; System.out.println(ss.get().get()); Function<Integer, Function<Integer, Integer>> add = a -> b -> a + b; System.out.println(add.apply(3).apply(4));
    Runnable r = () -> System.out.println("run " + names.size()); r.run(); BiFunction<String, Integer, Character> at = String::charAt; System.out.println(at.apply("hello", 1)); Function<String, Integer> len = String::length; Supplier<List<String>> mk = ArrayList::new; System.out.println(len.andThen(x -> x * x).apply("four") + "" + mk.get()); IntFunction<int[]> mkArr = int[]::new; System.out.println(mkArr.apply(3).length);
    System.out.println(String.format("%5d|%-5s|%05.1f|%x|%c|%b|%,d|%e|%s", 42, "ab", 3.14159, 255, 'z', true, 1234567, 12345.678, List.of(1, 2)));
    Integer i1 = 127, i2 = 127, i3 = 1000, i4 = 1000; System.out.println((i1 == i2) + " " + (i3 == i4) + " " + i3.equals(i4));
    String text = """
        Hello
          "World" \
        joined
        end"""; System.out.println(text);
    Object o = new int[]{1}; System.out.println(o instanceof int[] ? "arr" : "no"); Iterator<Integer> it = new Iterator<>() { int n = 0; public boolean hasNext() { return n < 3; } public Integer next() { return n++; } }; while (it.hasNext()) System.out.print(it.next() + ";"); System.out.println();
    do { xx--; } while (xx > 3); System.out.println(xx); var list = new LinkedList<Integer>(); list.add(1); list.addFirst(0); list.removeLast(); System.out.println(list); int t = xx > 2 ? 1 : 0; System.out.println(t); System.out.println(Objects.hash(1, 2, "a") + " " + "hello".hashCode() + " " + Double.hashCode(1.5) + " " + Boolean.hashCode(true) + " " + List.of(1, 2).hashCode() + " " + Map.of("a", 1).hashCode());
  }
}
