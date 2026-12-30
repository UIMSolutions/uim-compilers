import java.util.*;
import java.util.function.*;
import java.util.stream.*;
/** Common patterns: visitor, builder, caches, functions and random numbers. */
public class Idioms {
  private static final Map<Integer, Long> memo = new HashMap<>();
  static long fib(int n) { if (n < 2) return n; if (memo.containsKey(n)) return memo.get(n); long r = fib(n - 1) + fib(n - 2); memo.put(n, r); return r; }
  static Function<Integer, Function<Integer, Integer>> add = a -> b -> a + b;
  static <T, R> List<R> mapAll(List<T> in, Function<? super T, ? extends R> f) { List<R> out = new ArrayList<>(); for (T t : in) out.add(f.apply(t)); return out; }
  static String roman(int n) { int[] v = {1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1}; String[] s = {"M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I"}; StringBuilder b = new StringBuilder(); for (int i = 0; i < v.length; i++) while (n >= v[i]) { b.append(s[i]); n -= v[i]; } return b.toString(); }
  static int gcd(int a, int b) { return b == 0 ? a : gcd(b, a % b); }
  record Point(int x, int y) { Point { if (x < 0) x = 0; } Point() { this(1, 1); } double dist(Point o) { return Math.sqrt(Math.pow(x - o.x, 2) + Math.pow(y - o.y(), 2)); } static Point origin() { return new Point(0, 0); } }
  record Person(String name, int age, String city) {}
  enum Planet { MERCURY(3.303e+23, 2.4397e6), EARTH(5.976e+24, 6.37814e6); private final double mass, radius; Planet(double m, double r) { mass = m; radius = r; } static final double G = 6.67300E-11; double g() { return G * mass / (radius * radius); } }
  static int depth = 0; static void deep() { depth++; deep(); }
  public static void main(String[] args) throws Exception {
    Expr e = new Bin('+', new Num(2), new Bin('*', new Num(3), new Num(4)));
    int val = e.accept(new Visitor<Integer>() { public Integer visitNum(Num n) { return n.v; } public Integer visitBin(Bin b) { int l = b.l.accept(this), r = b.r.accept(this); return b.op == '+' ? l + r : l * r; } });
    String str = e.accept(new Visitor<String>() { public String visitNum(Num n) { return "" + n.v; } public String visitBin(Bin b) { return "(" + b.l.accept(this) + b.op + b.r.accept(this) + ")"; } });
    System.out.println(str + "=" + val + " " + Event.builder().name("go").prio(3).build());
    Singleton.get(); Singleton.get(); System.out.println(Singleton.get().hits());
    Bus bus = new Bus(); bus.on(String.class, s -> System.out.println("S:" + s.length())); bus.on(Integer.class, i -> System.out.println("I:" + (i + 1))); bus.emit("hello"); bus.emit(41); bus.emit(2.0);
    LRU<String, Integer> lru = new LRU<>(2); lru.put("a", 1); lru.put("b", 2); lru.get("a"); lru.put("c", 3); System.out.println(lru.keySet());
    System.out.println(fib(80) + " " + add.apply(3).apply(4) + " " + mapAll(List.of("a", "bb"), String::length) + roman(1994) + gcd(84, 36));
    System.out.println(new Point(-3, 4) + " " + new Point().dist(Point.origin()) + " " + new Point(1, 2).equals(new Point(1, 2)));
    for (Planet p : Planet.values()) System.out.printf("%s %.2f %e%n", p, p.g(), p.mass);
    List<Person> ps = List.of(new Person("Ann", 30, "Bonn"), new Person("Bob", 25, "Köln"), new Person("Cid", 35, "Bonn"), new Person("Dee", 25, "Ulm"));
    System.out.println(ps.stream().sorted(Comparator.comparingInt(Person::age).thenComparing(Person::name, Comparator.reverseOrder())).map(Person::name).toList());
    System.out.println(ps.stream().collect(Collectors.partitioningBy(p -> p.age() > 28, Collectors.mapping(Person::name, Collectors.toList()))));
    System.out.println(new TreeMap<>(ps.stream().collect(Collectors.groupingBy(Person::city, Collectors.averagingInt(Person::age)))));
    Map<String, Integer> pm = ps.stream().collect(Collectors.toMap(Person::name, Person::age, (a, b) -> a, LinkedHashMap::new)); System.out.println(pm);
    Map<String, Integer> cnt = new HashMap<>(); for (char c : "mississippi".toCharArray()) cnt.merge(String.valueOf(c), 1, Integer::sum);
    cnt.entrySet().stream().sorted(Map.Entry.<String, Integer>comparingByValue().reversed().thenComparing(Map.Entry.comparingByKey())).limit(3).forEach(en -> System.out.print(en.getKey() + "=" + en.getValue() + " ")); System.out.println();
    System.out.println(IntStream.iterate(1, i -> i * 2).limit(10).boxed().map(String::valueOf).collect(Collectors.joining("|")) + " " + Stream.iterate(new long[]{0, 1}, p -> new long[]{p[1], p[0] + p[1]}).limit(8).map(p -> p[0]).toList());
    System.out.println(Arrays.stream(new int[]{3, 1, 2}).map(i -> i * i).sum() + " " + Arrays.stream("b a c".split(" ")).sorted().toList() + " " + IntStream.range(0, 5).filter(i -> i % 2 == 0).average().getAsDouble() + " " + Stream.of(1, 2, 3, 4).reduce(1, (a, b) -> a * b));
    try { deep(); } catch (StackOverflowError so) { System.out.println("deep " + (depth > 1000)); }
    try { Object o = "s"; Integer i = (Integer) o; } catch (ClassCastException ex) { System.out.println("cce"); }
    try { System.out.println(String.class.cast(null) + Integer.class.cast(5) + Runnable.class.isInterface()); String.class.cast(5); } catch (ClassCastException ex) { System.out.println(ex.getMessage()); } try { int[] a = new int[2]; a[2] = 1; } catch (ArrayIndexOutOfBoundsException ex) { System.out.println(ex.getMessage()); }
    try { Integer.parseInt("x1"); } catch (NumberFormatException ex) { System.out.println(ex.getMessage()); }
    try { throw new Exception("outer", new RuntimeException("inner")); } catch (Exception ex) { System.out.println(ex + " <- " + ex.getCause().getMessage()); }
    List<Integer> li = new ArrayList<>(List.of(1, 2, 3, 4, 5, 6)); li.removeIf(i -> i % 2 == 0); li.remove(Integer.valueOf(5)); li.remove(0); System.out.println(li); try { for (Integer i : li) li.add(i); } catch (ConcurrentModificationException ex) { System.out.println("cme"); }
    Iterator<Integer> it = li.iterator(); while (it.hasNext()) if (it.next() == 3) it.remove(); System.out.println(li + " " + li.contains(3) + " " + li.indexOf(9));
    StringBuilder sb = new StringBuilder("hello"); sb.insert(0, 'X').append(1).append(2.5f).append(true).deleteCharAt(1).replace(0, 2, "__").setCharAt(2, 'L'); System.out.println(sb + " " + sb.indexOf("o") + " " + sb.charAt(3));
    String s = "  Trim me  "; System.out.println("[" + s.trim() + "][" + s.strip().replace(' ', '_') + "]" + s.isBlank() + "a,b,,c,,".split(",").length + String.join("-", List.of("x", "y")) + "abc".contains("bc") + "abcabc".lastIndexOf("bc") + "Hi".chars().sum() + "x".compareTo("abc") + "AbC".equalsIgnoreCase("aBc"));
    System.out.println(1.0 / 0 + " " + 0.0 / 0 + " " + (0.1 + 0.2) + " " + 1e10 + " " + 100.0 + " " + 1.0f / 3 + " " + (int) 3.99 + " " + (int) -3.99 + " " + Math.round(-2.5) + " " + Math.floorMod(-7, 3) + " " + -7 % 3 + " " + -7 / 2 + " " + 5 / 2.0 + " " + Integer.MAX_VALUE + 1 + " " + (Integer.MAX_VALUE + 1) + " " + Long.MIN_VALUE + " " + Double.MIN_VALUE);
    int i = 5; i = i++ + ++i; i += 3.7; System.out.println(i + " " + (i > 3 ? "big" : "small") + " " + (5 & 3 | 4 ^ 1) + " " + (-16 >> 2) + " " + (-16 >>> 28) + " " + (1L << 40)); var list = new ArrayList<Map<String, List<Integer>>>(); list.add(new HashMap<>(Map.of("k", List.of(1)))); for (var m : list) for (var en : m.entrySet()) System.out.println(en.getKey() + en.getValue().get(0)); char c = 'a'; c += 1; c++; System.out.println(c + " " + (c + 1) + " " + (char) (c + 1) + Character.getNumericValue('7') + Character.isLetterOrDigit('_'));
    Supplier<Supplier<String>> ss = () -> () -> "nested"; System.out.println(ss.get().get()); Runnable r = () -> { class Local { int q = 4; } System.out.println(new Local().q + args.length); }; r.run(); UnaryOperator<String> up = String::toUpperCase; System.out.println(up.andThen(q -> q + "!").apply("abc")); BinaryOperator<Integer> mx = BinaryOperator.maxBy(Comparator.naturalOrder()); System.out.println(mx.apply(3, 8)); Predicate<String> p1 = String::isEmpty; System.out.println(p1.negate().or(q -> q == null).test("")); int[][] tri = new int[5][]; for (int a = 0; a < 5; a++) { tri[a] = new int[a + 1]; tri[a][0] = tri[a][a] = 1; for (int b = 1; b < a; b++) tri[a][b] = tri[a - 1][b - 1] + tri[a - 1][b]; } System.out.println(Arrays.toString(tri[4])); int[] cp = Arrays.copyOfRange(tri[4], 1, 4); Arrays.sort(cp); Arrays.fill(tri[0], 9); System.out.println(Arrays.stream(cp).max().getAsInt() + " " + Arrays.equals(cp, new int[]{4, 4, 6}) + Arrays.asList(1, 2).hashCode() + Arrays.binarySearch(cp, 6));
    Integer a1 = 127, a2 = 127, b1 = 1000, b2 = 1000; System.out.println((a1 == a2) + " " + b1.equals(b2) + " " + (b1 == b2)); String t1 = "hi", t2 = "hi", t3 = new String("hi"); System.out.println((t1 == t2) + " " + (t1 == t3) + " " + (t1 == t3.intern())); long start = System.currentTimeMillis(), nano = System.nanoTime(); System.out.println(start > 0 && System.nanoTime() >= nano); Random rnd = new Random(42); System.out.println(rnd.nextInt(100) + " " + rnd.nextInt() + " " + rnd.nextDouble() + " " + rnd.nextBoolean() + " " + rnd.nextInt(5, 10) + " " + rnd.nextGaussian());
    System.out.println(Integer.toBinaryString(42) + Integer.bitCount(255) + Integer.toString(255, 16) + Integer.parseInt("-7f", 16) + Long.parseLong("123") + Double.parseDouble("1.5e3") + Integer.compare(3, 5) + Boolean.parseBoolean("TRUE") + Integer.reverse(1) + Integer.highestOneBit(100));
  }
}
interface Visitor<R> { R visitNum(Num n); R visitBin(Bin b); }
abstract class Expr { abstract <R> R accept(Visitor<R> v); }
class Num extends Expr { final int v; Num(int v) { this.v = v; } <R> R accept(Visitor<R> vis) { return vis.visitNum(this); } }
class Bin extends Expr { final char op; final Expr l, r; Bin(char op, Expr l, Expr r) { this.op = op; this.l = l; this.r = r; } <R> R accept(Visitor<R> vis) { return vis.visitBin(this); } }
class Event { private final String name; private final int prio; private Event(Builder b) { name = b.name; prio = b.prio; } static Builder builder() { return new Builder(); }
  static class Builder { private String name = "?"; private int prio; Builder name(String n) { name = n; return this; } Builder prio(int p) { this.prio = p; return this; } Event build() { return new Event(this); } }
  @Override public String toString() { return name + "@" + prio; } }
class Singleton { private static Singleton instance; private int hits; private Singleton() {} static synchronized Singleton get() { if (instance == null) instance = new Singleton(); instance.hits++; return instance; } int hits() { return hits; } }
class Bus { private final Map<Class<?>, List<Consumer<Object>>> subs = new HashMap<>(); <T> void on(Class<T> c, Consumer<? super T> f) { subs.computeIfAbsent(c, k -> new ArrayList<>()).add(o -> f.accept(c.cast(o))); } void emit(Object o) { subs.getOrDefault(o.getClass(), List.of()).forEach(f -> f.accept(o)); } }
class LRU<K, V> extends LinkedHashMap<K, V> { private final int cap; LRU(int cap) { super(16, 0.75f, true); this.cap = cap; } @Override protected boolean removeEldestEntry(Map.Entry<K, V> e) { return size() > cap; } }
