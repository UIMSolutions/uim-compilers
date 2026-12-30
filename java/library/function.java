package java.util.function;

public interface Supplier<T> { T get(); }
public interface Consumer<T> {
  void accept(T value);
  default Consumer<T> andThen(Consumer<? super T> after) {
    return value -> { accept(value); after.accept(value); };
  }
}
public interface BiConsumer<T, U> {
  void accept(T first, U second);
  default BiConsumer<T, U> andThen(BiConsumer<? super T, ? super U> after) {
    return (first, second) -> { accept(first, second); after.accept(first, second); };
  }
}
public interface Function<T, R> {
  R apply(T value);
  default <V> Function<T, V> andThen(Function<? super R, ? extends V> after) {
    return value -> after.apply(apply(value));
  }
  default <V> Function<V, R> compose(Function<? super V, ? extends T> before) {
    return value -> apply(before.apply(value));
  }
  static <T> Function<T, T> identity() { return value -> value; }
}
public interface BiFunction<T, U, R> {
  R apply(T first, U second);
  default <V> BiFunction<T, U, V> andThen(Function<? super R, ? extends V> after) {
    return (first, second) -> after.apply(apply(first, second));
  }
}
public interface UnaryOperator<T> extends Function<T, T> {
  static <T> UnaryOperator<T> identity() { return value -> value; }
}
public interface BinaryOperator<T> extends BiFunction<T, T, T> {
  static <T> BinaryOperator<T> minBy(Comparator<? super T> comparator) {
    return (x, y) -> comparator.compare(x, y) <= 0 ? x : y;
  }
  static <T> BinaryOperator<T> maxBy(Comparator<? super T> comparator) {
    return (x, y) -> comparator.compare(x, y) >= 0 ? x : y;
  }
}
public interface Predicate<T> {
  boolean test(T value);
  default Predicate<T> and(Predicate<? super T> other) { return value -> test(value) && other.test(value); }
  default Predicate<T> or(Predicate<? super T> other) { return value -> test(value) || other.test(value); }
  default Predicate<T> negate() { return value -> !test(value); }
  static <T> Predicate<T> not(Predicate<? super T> target) { return value -> !target.test(value); }
  static <T> Predicate<T> isEqual(Object target) { return value -> Objects.equals(target, value); }
}
public interface BiPredicate<T, U> {
  boolean test(T first, U second);
  default BiPredicate<T, U> negate() { return (first, second) -> !test(first, second); }
}
public interface BooleanSupplier { boolean getAsBoolean(); }
public interface IntSupplier { int getAsInt(); }
public interface LongSupplier { long getAsLong(); }
public interface DoubleSupplier { double getAsDouble(); }
public interface IntConsumer { void accept(int value); }
public interface LongConsumer { void accept(long value); }
public interface DoubleConsumer { void accept(double value); }
public interface IntPredicate {
  boolean test(int value);
  default IntPredicate and(IntPredicate other) { return value -> test(value) && other.test(value); }
  default IntPredicate or(IntPredicate other) { return value -> test(value) || other.test(value); }
  default IntPredicate negate() { return value -> !test(value); }
}
public interface LongPredicate { boolean test(long value); }
public interface DoublePredicate { boolean test(double value); }
public interface IntFunction<R> { R apply(int value); }
public interface LongFunction<R> { R apply(long value); }
public interface DoubleFunction<R> { R apply(double value); }
public interface IntUnaryOperator {
  int applyAsInt(int value);
  default IntUnaryOperator andThen(IntUnaryOperator after) { return value -> after.applyAsInt(applyAsInt(value)); }
  default IntUnaryOperator compose(IntUnaryOperator before) { return value -> applyAsInt(before.applyAsInt(value)); }
}
public interface LongUnaryOperator { long applyAsLong(long value); }
public interface DoubleUnaryOperator {
  double applyAsDouble(double value);
  default DoubleUnaryOperator andThen(DoubleUnaryOperator after) {
    return value -> after.applyAsDouble(applyAsDouble(value));
  }
  default DoubleUnaryOperator compose(DoubleUnaryOperator before) {
    return value -> applyAsDouble(before.applyAsDouble(value));
  }
}
public interface IntBinaryOperator { int applyAsInt(int left, int right); }
public interface LongBinaryOperator { long applyAsLong(long left, long right); }
public interface DoubleBinaryOperator { double applyAsDouble(double left, double right); }
public interface ToIntFunction<T> { int applyAsInt(T value); }
public interface ToLongFunction<T> { long applyAsLong(T value); }
public interface ToDoubleFunction<T> { double applyAsDouble(T value); }
public interface ToIntBiFunction<T, U> { int applyAsInt(T first, U second); }
public interface ToDoubleBiFunction<T, U> { double applyAsDouble(T first, U second); }
public interface IntToDoubleFunction { double applyAsDouble(int value); }
public interface IntToLongFunction { long applyAsLong(int value); }
public interface DoubleToIntFunction { int applyAsInt(double value); }
public interface ObjIntConsumer<T> { void accept(T value, int number); }
