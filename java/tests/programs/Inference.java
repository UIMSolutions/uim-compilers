import java.util.*;
import java.util.stream.*;
/** Type arguments that are inferred from several values. */
public class Inference {
  interface Shape { double area(); default String nm() { return "s" + area(); } }
  record Circle(double r) implements Shape { public double area() { return r; } }
  record Rect(double w, double h) implements Shape { public double area() { return w * h; } }
  enum Unit implements Shape { ONE; public double area() { return 1; } }
  enum Other implements Shape { TWO, THREE; public double area() { return ordinal() + 2; } }
  static abstract class Base { int id() { return 7; } }
  static class A extends Base implements Shape { public double area() { return 5; } }
  static class B extends Base implements Shape, Comparable<B> { public double area() { return 6; } public int compareTo(B b) { return 0; } }
  static double total(List<Shape> l) { double t = 0; for (Shape s : l) t += s.area(); return t; }
  static double wild(Collection<? extends Shape> l) { return l.stream().mapToDouble(Shape::area).sum(); }
  @SafeVarargs static <T> List<T> listOf(T... x) { return Arrays.asList(x); }
  static <T> T pick(T a, T b) { return a; }
  public static void main(String[] args) {
    List<Shape> a = List.of(new Circle(1), new Rect(2, 3), Unit.ONE);
    System.out.println(total(a) + total(List.of(new Rect(1, 1), new Circle(2))) + total(Arrays.asList(new A(), new Circle(3), new B())));
    for (Shape s : List.of(new Circle(1), new Rect(2, 3))) System.out.println(s.nm() + s);
    for (Shape s : new Shape[]{new Circle(4), Other.THREE}) System.out.println(s.area());
    System.out.println(Stream.of(new Circle(1), new Rect(2, 3)).mapToDouble(s -> s.area()).sum());
    System.out.println(Stream.of(new Circle(9), new Rect(2, 3)).map(Shape::area).collect(Collectors.toList()));
    var v = List.of(Unit.ONE, Other.TWO); System.out.println(v.get(0).area() + v.get(1).area());
    var w = List.of(new A(), new B()); System.out.println(w.get(0).id());
    System.out.println(wild(List.of(new Circle(1), Unit.ONE)) + wild(Set.of(new Circle(1))));
    Shape p = pick(new Circle(5), new Rect(1, 1)); System.out.println(p);
    System.out.println(pick(new Circle(5), new Rect(1, 1)).area());
    Object o = pick(1, "a"); Comparable<?> c = pick(1, "a"); System.out.println(o + "" + c);
    Number n = pick(1, 2.5); System.out.println(n + " " + pick(1, 2.5).intValue());
    boolean f = args.length == 0; Shape t = f ? new Circle(8) : new Rect(1, 2); System.out.println(t + " " + (f ? new Circle(8) : Unit.ONE).area());
    Map<String, Shape> m = Map.of("a", new Circle(1)); Map<String, Shape> m2 = new TreeMap<>(Map.of("a", new Circle(1), "b", new Rect(1, 5))); System.out.println(m + "" + m2);
    List<Object> ol = List.of(1, "a", 2.0); List<Number> nl = Arrays.asList(1, 2.5, 3L); List<Comparable<?>> cl = new ArrayList<>(); System.out.println(ol + "" + nl + cl);
    Optional<Shape> op = Optional.of(new Circle(1)); System.out.println(op.get().area());
    List<List<Shape>> ll = List.of(List.of(new Circle(1), new Rect(1, 2)), List.of(Unit.ONE)); System.out.println(ll);
    List<? extends Shape> le = List.of(new Circle(1), new Rect(1, 2)); System.out.println(le.get(1).area());
    List<Shape> ls = Stream.<Shape>of(new Circle(1), new Rect(3, 2)).sorted(Comparator.comparingDouble(Shape::area).reversed()).toList(); System.out.println(ls);
    List<Shape> lc = new ArrayList<>(List.of(new Circle(1), new Rect(3, 2))); lc.add(Unit.ONE); System.out.println(lc);
    Collections.addAll(lc, new Circle(3), new Rect(1, 1)); System.out.println(lc.size() + "" + listOf(new Circle(3), Unit.ONE));
  }
}
