import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Iterator;
import java.util.NoSuchElementException;
import java.util.Objects;
import java.util.PriorityQueue;
import java.util.Queue;
import java.util.function.BiFunction;
import java.util.function.Consumer;

/** Data structures and algorithms. */
public class Structures {
  static class LinkedStack<E> implements Iterable<E> {
    private class Node { E item; Node next; Node(E item, Node next) { this.item = item; this.next = next; } }
    private Node head; private int size;
    void push(E e) { head = new Node(e, head); size++; }
    E pop() { if (head == null) throw new NoSuchElementException("empty stack"); E e = head.item; head = head.next; --size; return e; }
    boolean isEmpty() { return head == null; }
    @Override public Iterator<E> iterator() {
      return new Iterator<E>() {
        private Node current = head;
        @Override public boolean hasNext() { return current != null; }
        @Override public E next() { E e = current.item; current = current.next; return e; }
      };
    }
  }
  static class Tree<K extends Comparable<? super K>, V> {
    private static final class Node<K, V> { final K key; V value; Node<K, V> left, right; int height = 1; Node(K k, V v) { key = k; value = v; } }
    private Node<K, V> root;
    private static int h(Node<?, ?> n) { return n == null ? 0 : n.height; }
    private Node<K, V> fix(Node<K, V> n) {
      n.height = 1 + Math.max(h(n.left), h(n.right));
      int b = h(n.left) - h(n.right);
      if (b > 1) { if (h(n.left.left) < h(n.left.right)) n.left = rotL(n.left); return rotR(n); }
      if (b < -1) { if (h(n.right.right) < h(n.right.left)) n.right = rotR(n.right); return rotL(n); }
      return n;
    }
    private Node<K, V> rotL(Node<K, V> n) { Node<K, V> r = n.right; n.right = r.left; r.left = n; fix(n); return fix(r); }
    private Node<K, V> rotR(Node<K, V> n) { Node<K, V> l = n.left; n.left = l.right; l.right = n; fix(n); return fix(l); }
    void put(K k, V v) { root = put(root, k, v); }
    private Node<K, V> put(Node<K, V> n, K k, V v) {
      if (n == null) return new Node<>(k, v);
      int c = k.compareTo(n.key);
      if (c < 0) n.left = put(n.left, k, v); else if (c > 0) n.right = put(n.right, k, v); else n.value = v;
      return fix(n);
    }
    V get(K k) { Node<K, V> n = root; while (n != null) { int c = k.compareTo(n.key); if (c == 0) return n.value; n = c < 0 ? n.left : n.right; } return null; }
    void walk(Consumer<? super V> f) { walk(root, f); }
    private void walk(Node<K, V> n, Consumer<? super V> f) { if (n != null) { walk(n.left, f); f.accept(n.value); walk(n.right, f); } }
    int height() { return h(root); }
  }
  static class Matrix {
    final double[][] d;
    Matrix(int r, int c) { d = new double[r][c]; }
    Matrix(double[]... rows) { d = rows; }
    Matrix times(Matrix o) {
      Matrix m = new Matrix(d.length, o.d[0].length);
      for (int i = 0; i < d.length; i++) for (int j = 0; j < o.d[0].length; j++) for (int k = 0; k < o.d.length; k++) m.d[i][j] += d[i][k] * o.d[k][j];
      return m;
    }
    @Override public String toString() { StringBuilder sb = new StringBuilder(); for (double[] row : d) { for (double v : row) sb.append(v).append(' '); sb.setLength(sb.length() - 1); sb.append('\n'); } return sb.toString(); }
  }
  static final class Pair<A, B> {
    final A a; final B b; Pair(A a, B b) { this.a = a; this.b = b; }
    @Override public boolean equals(Object o) { if (this == o) return true; if (!(o instanceof Pair)) return false; Pair<?, ?> p = (Pair<?, ?>) o; return Objects.equals(a, p.a) && Objects.equals(b, p.b); }
    @Override public int hashCode() { return Objects.hash(a, b); }
    <C> Pair<C, B> withA(C c) { return new Pair<>(c, b); }
  }
  static int[][] DIRS = {{0, 1}, {1, 0}, {0, -1}, {-1, 0}};
  static int bfs(char[][] g) {
    int n = g.length, m = g[0].length; boolean[][] seen = new boolean[n][m]; Queue<int[]> q = new ArrayDeque<>(); q.offer(new int[]{0, 0, 0}); seen[0][0] = true;
    while (!q.isEmpty()) { int[] cur = q.poll(); if (cur[0] == n - 1 && cur[1] == m - 1) return cur[2];
      for (int[] d : DIRS) { int x = cur[0] + d[0], y = cur[1] + d[1]; if (x < 0 || y < 0 || x >= n || y >= m || g[x][y] == '#' || seen[x][y]) continue; seen[x][y] = true; q.add(new int[]{x, y, cur[2] + 1}); } }
    return -1;
  }
  static int eval(String expr) {
    Deque<Integer> v = new ArrayDeque<>(); Deque<Character> ops = new ArrayDeque<>();
    BiFunction<Character, int[], Integer> f = (op, p) -> switch (op) { case '+' -> p[0] + p[1]; case '-' -> p[0] - p[1]; case '*' -> p[0] * p[1]; case '/' -> p[0] / p[1]; default -> throw new IllegalStateException("op " + op); };
    for (int i = 0; i < expr.length(); i++) { char c = expr.charAt(i);
      if (Character.isDigit(c)) { int n = 0; while (i < expr.length() && Character.isDigit(expr.charAt(i))) n = n * 10 + (expr.charAt(i++) - '0'); i--; v.push(n); }
      else if (c == '(') ops.push(c);
      else if (c == ')') { while (ops.peek() != '(') { int b = v.pop(), a = v.pop(); v.push(f.apply(ops.pop(), new int[]{a, b})); } ops.pop(); }
      else if (c != ' ') { while (!ops.isEmpty() && prec(ops.peek()) >= prec(c)) { int b = v.pop(), a = v.pop(); v.push(f.apply(ops.pop(), new int[]{a, b})); } ops.push(c); } }
    while (!ops.isEmpty()) { int b = v.pop(), a = v.pop(); v.push(f.apply(ops.pop(), new int[]{a, b})); }
    return v.pop();
  }
  static int prec(char c) { switch (c) { case '+': case '-': return 1; case '*': case '/': return 2; } return -1; }
  static void permute(String prefix, String rest, java.util.List<String> out) { if (rest.isEmpty()) { out.add(prefix); return; } for (int i = 0; i < rest.length(); i++) permute(prefix + rest.charAt(i), rest.substring(0, i) + rest.substring(i + 1), out); }
  static <T extends Comparable<T>> void quick(T[] a, int lo, int hi) { if (lo >= hi) return; T p = a[(lo + hi) >>> 1]; int i = lo, j = hi; do { while (a[i].compareTo(p) < 0) i++; while (a[j].compareTo(p) > 0) j--; if (i <= j) { T t = a[i]; a[i++] = a[j]; a[j--] = t; } } while (i <= j); quick(a, lo, j); quick(a, i, hi); }
  public static void main(String... args) {
    LinkedStack<String> st = new LinkedStack<>(); for (String s : "to be or not to be".split(" ")) st.push(s);
    for (String s : st) System.out.print(s + " "); System.out.println(st.size); while (!st.isEmpty()) st.pop();
    try { st.pop(); } catch (NoSuchElementException e) { System.out.println(e.getMessage()); }
    Tree<String, Integer> t = new Tree<>(); for (int i = 0; i < 200; i++) t.put("k" + (i * 37 % 200), i); System.out.println(t.height() + " " + t.get("k5") + " " + t.get("zz")); int[] sum = {0}; t.walk(x -> sum[0] += x); System.out.println(sum[0]);
    System.out.print(new Matrix(new double[]{1, 2}, new double[]{3, 4}).times(new Matrix(new double[][]{{0, 1}, {1, 0}})));
    System.out.println(new Pair<>("x", 1).equals(new Pair<>("x", 1)) + " " + new Pair<>("x", 1).withA(2.5).a + " " + new Pair<>("x", null).hashCode());
    System.out.println(bfs(new char[][]{"..#.".toCharArray(), "#...".toCharArray(), "..#.".toCharArray()}));
    System.out.println(eval("2 * (3 + 4) - 10 / 5") + " " + eval("((7))"));
    java.util.List<String> perms = new java.util.ArrayList<>(); permute("", "abc", perms); System.out.println(perms);
    Integer[] arr = {5, 3, 9, 1, 5, -2}; quick(arr, 0, arr.length - 1); System.out.println(java.util.Arrays.toString(arr));
    PriorityQueue<Pair<String, Integer>> pq = new PriorityQueue<>((x, y) -> y.b - x.b); pq.add(new Pair<>("lo", 1)); pq.add(new Pair<>("hi", 9)); pq.add(new Pair<>("mid", 5)); StringBuilder sb = new StringBuilder(); while (pq.size() > 0) sb.append(pq.remove().a).append(pq.isEmpty() ? "" : ","); System.out.println(sb.reverse());
    outer: for (int i = 2; ; i++) { for (int j = 2; j * j <= i; j++) if (i % j == 0) continue outer; if (i > 100) { System.out.println(i); break; } }
    long h = 1125899906842597L; for (char c : "hash".toCharArray()) h = 31 * h + c; System.out.println(h + " " + Long.toHexString(h) + " " + (int) (h ^ (h >>> 32)));
    int x = 0b1010, y = 0x1F, z = 017, w = 1_000; System.out.println(x + y + z + w + " " + (x << 3 | y & ~z) + " " + (char) (x + 'a') + (byte) 200 + (short) 70000);
    String text = "x"; switch (text) { case "x": System.out.print("fall "); case "y": System.out.println("through"); break; default: System.out.println("no"); }
    Object[] objs = {1, "two", 3.0, 'c', null, new int[]{1}, 5L, true}; for (Object o : objs) { String d = switch (o) { case null -> "null!"; case Integer i when i > 0 -> "int+" + i; case Integer i -> "int" + i; case String s -> "str" + s.length(); case Character c -> "chr" + (int) c; case int[] a -> "arr" + a.length; case Number n -> "num" + n.intValue(); default -> o.getClass().getName(); }; System.out.print(d + " "); } System.out.println();
  }
}
