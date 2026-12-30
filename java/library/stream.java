package java.util.stream;

// Streams are chains of iterators, so they are lazy and may be endless.
// The classes are final here, while they are interfaces in the original.

public final class Stream<T> {
  private Iterator<T> source;

  Stream(Iterator<T> source) { this.source = source; }

  private Iterator<T> consume() {
    if (source == null) {
      throw new IllegalStateException("stream has already been operated upon or closed");
    }
    Iterator<T> result = source;
    source = null;
    return result;
  }

  public static <T> Stream<T> of(T... values) { return new Stream<>(Arrays.asList(values).iterator()); }
  public static <T> Stream<T> empty() { return new Stream<>(new ArrayList<T>().iterator()); }
  public static <T> Stream<T> ofNullable(T value) { return value == null ? Stream.<T>empty() : Stream.<T>of(value); }
  public static <T> Stream<T> generate(Supplier<? extends T> supplier) {
    return new Stream<>(new Iterator<T>() {
      public boolean hasNext() { return true; }
      public T next() { return supplier.get(); }
    });
  }
  public static <T> Stream<T> iterate(T seed, UnaryOperator<T> function) {
    return new Stream<>(new Iterator<T>() {
      private T value = seed;
      private boolean isStarted;
      public boolean hasNext() { return true; }
      public T next() {
        if (isStarted) {
          value = function.apply(value);
        }
        isStarted = true;
        return value;
      }
    });
  }
  public static <T> Stream<T> iterate(T seed, Predicate<? super T> condition, UnaryOperator<T> function) {
    return Stream.<T>iterate(seed, function).takeWhile(condition);
  }
  public static <T> Stream<T> concat(Stream<? extends T> first, Stream<? extends T> second) {
    Iterator<? extends T> left = first.iterator();
    Iterator<? extends T> right = second.iterator();
    return new Stream<>(new Iterator<T>() {
      public boolean hasNext() { return left.hasNext() || right.hasNext(); }
      public T next() { return left.hasNext() ? left.next() : right.next(); }
    });
  }

  public Iterator<T> iterator() { return consume(); }
  public Stream<T> parallel() { return this; }
  public Stream<T> sequential() { return this; }
  public Stream<T> filter(Predicate<? super T> filter) {
    Iterator<T> items = consume();
    return new Stream<>(new LookAhead<T>() {
      boolean advance() {
        while (items.hasNext()) {
          value = items.next();
          if (filter.test(value)) {
            return true;
          }
        }
        return false;
      }
    });
  }
  public <R> Stream<R> map(Function<? super T, ? extends R> function) {
    Iterator<T> items = consume();
    return new Stream<>(new Iterator<R>() {
      public boolean hasNext() { return items.hasNext(); }
      public R next() { return function.apply(items.next()); }
    });
  }
  public IntStream mapToInt(ToIntFunction<? super T> function) {
    Iterator<T> items = consume();
    return new IntStream(new Iterator<Integer>() {
      public boolean hasNext() { return items.hasNext(); }
      public Integer next() { return function.applyAsInt(items.next()); }
    });
  }
  public LongStream mapToLong(ToLongFunction<? super T> function) {
    Iterator<T> items = consume();
    return new LongStream(new Iterator<Long>() {
      public boolean hasNext() { return items.hasNext(); }
      public Long next() { return function.applyAsLong(items.next()); }
    });
  }
  public DoubleStream mapToDouble(ToDoubleFunction<? super T> function) {
    Iterator<T> items = consume();
    return new DoubleStream(new Iterator<Double>() {
      public boolean hasNext() { return items.hasNext(); }
      public Double next() { return function.applyAsDouble(items.next()); }
    });
  }
  public <R> Stream<R> flatMap(Function<? super T, ? extends Stream<? extends R>> function) {
    Iterator<T> items = consume();
    return new Stream<>(new LookAhead<R>() {
      private Iterator<? extends R> inner;
      boolean advance() {
        while (inner == null || !inner.hasNext()) {
          if (!items.hasNext()) {
            return false;
          }
          inner = function.apply(items.next()).iterator();
        }
        value = inner.next();
        return true;
      }
    });
  }
  public Stream<T> peek(Consumer<? super T> action) {
    return map(value -> {
      action.accept(value);
      return value;
    });
  }
  public Stream<T> distinct() {
    Set<T> known = new HashSet<>();
    return filter(value -> known.add(value));
  }
  // Collects the items when the first one is needed
  private static <T> Stream<T> delayed(Iterator<T> items, Consumer<List<T>> change) {
    return new Stream<>(new Iterator<T>() {
      private Iterator<T> result;
      private Iterator<T> result() {
        if (result == null) {
          List<T> list = new ArrayList<>();
          items.forEachRemaining(item -> list.add(item));
          change.accept(list);
          result = list.iterator();
        }
        return result;
      }
      public boolean hasNext() { return result().hasNext(); }
      public T next() { return result().next(); }
    });
  }
  public Stream<T> sorted() { return delayed(consume(), list -> list.sort(null)); }
  public Stream<T> sorted(Comparator<? super T> comparator) { return delayed(consume(), list -> list.sort(comparator)); }
  public Stream<T> limit(long count) {
    if (count < 0) {
      throw new IllegalArgumentException(Long.toString(count));
    }
    Iterator<T> items = consume();
    return new Stream<>(new Iterator<T>() {
      private long rest = count;
      public boolean hasNext() { return rest > 0 && items.hasNext(); }
      public T next() {
        rest--;
        return items.next();
      }
    });
  }
  public Stream<T> skip(long count) {
    Iterator<T> items = consume();
    return new Stream<>(new Iterator<T>() {
      private long rest = count;
      public boolean hasNext() {
        while (rest > 0 && items.hasNext()) {
          items.next();
          rest--;
        }
        return items.hasNext();
      }
      public T next() {
        hasNext();
        return items.next();
      }
    });
  }
  public Stream<T> takeWhile(Predicate<? super T> condition) {
    Iterator<T> items = consume();
    return new Stream<>(new LookAhead<T>() {
      boolean advance() {
        if (!items.hasNext()) {
          return false;
        }
        value = items.next();
        return condition.test(value);
      }
    });
  }
  public Stream<T> dropWhile(Predicate<? super T> condition) {
    boolean[] isStarted = new boolean[1];
    return filter(value -> isStarted[0] || (isStarted[0] = !condition.test(value)));
  }

  public void forEach(Consumer<? super T> action) {
    Iterator<T> items = consume();
    while (items.hasNext()) {
      action.accept(items.next());
    }
  }
  public void forEachOrdered(Consumer<? super T> action) { forEach(action); }
  public <R, A> R collect(Collector<? super T, A, R> collector) {
    A container = collector.supplier().get();
    BiConsumer<A, ? super T> accumulator = collector.accumulator();
    Iterator<T> items = consume();
    while (items.hasNext()) {
      accumulator.accept(container, items.next());
    }
    return collector.finisher().apply(container);
  }
  public List<T> toList() {
    List<T> result = new ArrayList<>();
    forEach(item -> result.add(item));
    return Collections.unmodifiableList(result);
  }
  public Object[] toArray() { return toList().toArray(); }
  public <A> A[] toArray(IntFunction<A[]> generator) {
    List<T> items = toList();
    A[] result = generator.apply(items.size());
    for (int i = 0; i < result.length; i++) {
      result[i] = (A) items.get(i);
    }
    return result;
  }
  public T reduce(T start, BinaryOperator<T> operator) {
    T result = start;
    Iterator<T> items = consume();
    while (items.hasNext()) {
      result = operator.apply(result, items.next());
    }
    return result;
  }
  public Optional<T> reduce(BinaryOperator<T> operator) {
    Iterator<T> items = consume();
    if (!items.hasNext()) {
      return Optional.empty();
    }
    T result = items.next();
    while (items.hasNext()) {
      result = operator.apply(result, items.next());
    }
    return Optional.of(result);
  }
  public <U> U reduce(U start, BiFunction<U, ? super T, U> accumulator, BinaryOperator<U> combiner) {
    U result = start;
    Iterator<T> items = consume();
    while (items.hasNext()) {
      result = accumulator.apply(result, items.next());
    }
    return result;
  }
  public long count() {
    long count = 0;
    Iterator<T> items = consume();
    while (items.hasNext()) {
      items.next();
      count++;
    }
    return count;
  }
  public Optional<T> min(Comparator<? super T> comparator) { return reduce((x, y) -> comparator.compare(x, y) <= 0 ? x : y); }
  public Optional<T> max(Comparator<? super T> comparator) { return reduce((x, y) -> comparator.compare(x, y) >= 0 ? x : y); }
  public boolean anyMatch(Predicate<? super T> condition) {
    Iterator<T> items = consume();
    while (items.hasNext()) {
      if (condition.test(items.next())) {
        return true;
      }
    }
    return false;
  }
  public boolean allMatch(Predicate<? super T> condition) { return !anyMatch(value -> !condition.test(value)); }
  public boolean noneMatch(Predicate<? super T> condition) { return !anyMatch(condition); }
  public Optional<T> findFirst() {
    Iterator<T> items = consume();
    return items.hasNext() ? Optional.of(items.next()) : Optional.empty();
  }
  public Optional<T> findAny() { return findFirst(); }
}

// Iterator that has to find its next value before it knows whether there is one
abstract class LookAhead<T> implements Iterator<T> {
  T value;
  private boolean isReady;
  private boolean isFinished;

  abstract boolean advance();
  public boolean hasNext() {
    if (!isReady && !isFinished) {
      isReady = advance();
      isFinished = !isReady;
    }
    return isReady;
  }
  public T next() {
    if (!hasNext()) {
      throw new NoSuchElementException();
    }
    isReady = false;
    return value;
  }
}

public final class IntStream {
  private Stream<Integer> stream;

  IntStream(Iterator<Integer> source) { stream = new Stream<>(source); }
  private static IntStream wrap(Stream<Integer> stream) { return new IntStream(stream.iterator()); }

  public static IntStream of(int... values) {
    return new IntStream(new Iterator<Integer>() {
      private int index;
      public boolean hasNext() { return index < values.length; }
      public Integer next() { return values[index++]; }
    });
  }
  public static IntStream empty() { return of(); }
  public static IntStream range(int start, int end) {
    return new IntStream(new Iterator<Integer>() {
      private int value = start;
      public boolean hasNext() { return value < end; }
      public Integer next() { return value++; }
    });
  }
  public static IntStream rangeClosed(int start, int end) {
    return new IntStream(new Iterator<Integer>() {
      private long value = start;
      public boolean hasNext() { return value <= end; }
      public Integer next() { return (int) value++; }
    });
  }
  public static IntStream iterate(int seed, IntUnaryOperator function) {
    return wrap(Stream.<Integer>iterate(seed, value -> function.applyAsInt(value)));
  }
  public static IntStream iterate(int seed, IntPredicate condition, IntUnaryOperator function) {
    return iterate(seed, function).takeWhile(condition);
  }
  public static IntStream generate(IntSupplier supplier) {
    return wrap(Stream.<Integer>generate(() -> supplier.getAsInt()));
  }
  public static IntStream concat(IntStream first, IntStream second) {
    return wrap(Stream.<Integer>concat(first.stream, second.stream));
  }

  public Iterator<Integer> iterator() { return stream.iterator(); }
  public Stream<Integer> boxed() { return stream; }
  public IntStream parallel() { return this; }
  public IntStream filter(IntPredicate filter) { return wrap(stream.filter(value -> filter.test(value))); }
  public IntStream map(IntUnaryOperator function) { return stream.mapToInt(value -> function.applyAsInt(value)); }
  public <R> Stream<R> mapToObj(IntFunction<? extends R> function) { return stream.<R>map(value -> function.apply(value)); }
  public LongStream mapToLong(IntToLongFunction function) { return stream.mapToLong(value -> function.applyAsLong(value)); }
  public DoubleStream mapToDouble(IntToDoubleFunction function) {
    return stream.mapToDouble(value -> function.applyAsDouble(value));
  }
  public LongStream asLongStream() { return stream.mapToLong(value -> value); }
  public DoubleStream asDoubleStream() { return stream.mapToDouble(value -> value); }
  public IntStream flatMap(IntFunction<? extends IntStream> function) {
    return wrap(stream.<Integer>flatMap(value -> function.apply(value).boxed()));
  }
  public IntStream distinct() { return wrap(stream.distinct()); }
  public IntStream sorted() { return wrap(stream.sorted()); }
  public IntStream limit(long count) { return wrap(stream.limit(count)); }
  public IntStream skip(long count) { return wrap(stream.skip(count)); }
  public IntStream peek(IntConsumer action) { return wrap(stream.peek(value -> action.accept(value))); }
  public IntStream takeWhile(IntPredicate condition) { return wrap(stream.takeWhile(value -> condition.test(value))); }
  public IntStream dropWhile(IntPredicate condition) { return wrap(stream.dropWhile(value -> condition.test(value))); }

  public void forEach(IntConsumer action) { stream.forEach(value -> action.accept(value)); }
  public int sum() {
    int result = 0;
    Iterator<Integer> items = stream.iterator();
    while (items.hasNext()) {
      result += items.next();
    }
    return result;
  }
  public long count() { return stream.count(); }
  public OptionalInt min() { return reduce((x, y) -> x <= y ? x : y); }
  public OptionalInt max() { return reduce((x, y) -> x >= y ? x : y); }
  public OptionalDouble average() {
    IntSummaryStatistics statistics = summaryStatistics();
    return statistics.getCount() == 0 ? OptionalDouble.empty() : OptionalDouble.of(statistics.getAverage());
  }
  public int reduce(int start, IntBinaryOperator operator) {
    int result = start;
    Iterator<Integer> items = stream.iterator();
    while (items.hasNext()) {
      result = operator.applyAsInt(result, items.next());
    }
    return result;
  }
  public OptionalInt reduce(IntBinaryOperator operator) {
    Iterator<Integer> items = stream.iterator();
    if (!items.hasNext()) {
      return OptionalInt.empty();
    }
    int result = items.next();
    while (items.hasNext()) {
      result = operator.applyAsInt(result, items.next());
    }
    return OptionalInt.of(result);
  }
  public boolean anyMatch(IntPredicate condition) { return stream.anyMatch(value -> condition.test(value)); }
  public boolean allMatch(IntPredicate condition) { return stream.allMatch(value -> condition.test(value)); }
  public boolean noneMatch(IntPredicate condition) { return stream.noneMatch(value -> condition.test(value)); }
  public OptionalInt findFirst() {
    Iterator<Integer> items = stream.iterator();
    return items.hasNext() ? OptionalInt.of(items.next()) : OptionalInt.empty();
  }
  public OptionalInt findAny() { return findFirst(); }
  public int[] toArray() {
    List<Integer> items = stream.toList();
    int[] result = new int[items.size()];
    for (int i = 0; i < result.length; i++) {
      result[i] = items.get(i);
    }
    return result;
  }
  public IntSummaryStatistics summaryStatistics() {
    IntSummaryStatistics result = new IntSummaryStatistics();
    stream.forEach(value -> result.accept(value));
    return result;
  }
}

public final class LongStream {
  private Stream<Long> stream;

  LongStream(Iterator<Long> source) { stream = new Stream<>(source); }
  private static LongStream wrap(Stream<Long> stream) { return new LongStream(stream.iterator()); }

  public static LongStream of(long... values) {
    return new LongStream(new Iterator<Long>() {
      private int index;
      public boolean hasNext() { return index < values.length; }
      public Long next() { return values[index++]; }
    });
  }
  public static LongStream range(long start, long end) {
    return new LongStream(new Iterator<Long>() {
      private long value = start;
      public boolean hasNext() { return value < end; }
      public Long next() { return value++; }
    });
  }
  public static LongStream rangeClosed(long start, long end) {
    return wrap(Stream.<Long>iterate(start, value -> value + 1).takeWhile(value -> value <= end));
  }
  public static LongStream iterate(long seed, LongUnaryOperator function) {
    return wrap(Stream.<Long>iterate(seed, value -> function.applyAsLong(value)));
  }
  public Iterator<Long> iterator() { return stream.iterator(); }
  public Stream<Long> boxed() { return stream; }
  public LongStream filter(LongPredicate filter) { return wrap(stream.filter(value -> filter.test(value))); }
  public LongStream map(LongUnaryOperator function) { return stream.mapToLong(value -> function.applyAsLong(value)); }
  public <R> Stream<R> mapToObj(LongFunction<? extends R> function) { return stream.<R>map(value -> function.apply(value)); }
  public LongStream limit(long count) { return wrap(stream.limit(count)); }
  public LongStream skip(long count) { return wrap(stream.skip(count)); }
  public LongStream sorted() { return wrap(stream.sorted()); }
  public LongStream takeWhile(LongPredicate condition) { return wrap(stream.takeWhile(value -> condition.test(value))); }
  public void forEach(LongConsumer action) { stream.forEach(value -> action.accept(value)); }
  public long sum() { return reduce(0, (x, y) -> x + y); }
  public long count() { return stream.count(); }
  public long reduce(long start, LongBinaryOperator operator) {
    long result = start;
    Iterator<Long> items = stream.iterator();
    while (items.hasNext()) {
      result = operator.applyAsLong(result, items.next());
    }
    return result;
  }
  public OptionalLong max() {
    Iterator<Long> items = stream.iterator();
    if (!items.hasNext()) {
      return OptionalLong.empty();
    }
    long result = items.next();
    while (items.hasNext()) {
      result = Math.max(result, items.next());
    }
    return OptionalLong.of(result);
  }
  public OptionalLong min() {
    Iterator<Long> items = stream.iterator();
    if (!items.hasNext()) {
      return OptionalLong.empty();
    }
    long result = items.next();
    while (items.hasNext()) {
      result = Math.min(result, items.next());
    }
    return OptionalLong.of(result);
  }
  public boolean anyMatch(LongPredicate condition) { return stream.anyMatch(value -> condition.test(value)); }
  public boolean allMatch(LongPredicate condition) { return stream.allMatch(value -> condition.test(value)); }
  public boolean noneMatch(LongPredicate condition) { return stream.noneMatch(value -> condition.test(value)); }
  public long[] toArray() {
    List<Long> items = stream.toList();
    long[] result = new long[items.size()];
    for (int i = 0; i < result.length; i++) {
      result[i] = items.get(i);
    }
    return result;
  }
}

public final class DoubleStream {
  private Stream<Double> stream;

  DoubleStream(Iterator<Double> source) { stream = new Stream<>(source); }
  private static DoubleStream wrap(Stream<Double> stream) { return new DoubleStream(stream.iterator()); }

  public static DoubleStream of(double... values) {
    return new DoubleStream(new Iterator<Double>() {
      private int index;
      public boolean hasNext() { return index < values.length; }
      public Double next() { return values[index++]; }
    });
  }
  public Iterator<Double> iterator() { return stream.iterator(); }
  public Stream<Double> boxed() { return stream; }
  public DoubleStream filter(DoublePredicate filter) { return wrap(stream.filter(value -> filter.test(value))); }
  public DoubleStream map(DoubleUnaryOperator function) {
    return stream.mapToDouble(value -> function.applyAsDouble(value));
  }
  public <R> Stream<R> mapToObj(DoubleFunction<? extends R> function) { return stream.<R>map(value -> function.apply(value)); }
  public IntStream mapToInt(DoubleToIntFunction function) { return stream.mapToInt(value -> function.applyAsInt(value)); }
  public DoubleStream limit(long count) { return wrap(stream.limit(count)); }
  public DoubleStream sorted() { return wrap(stream.sorted()); }
  public void forEach(DoubleConsumer action) { stream.forEach(value -> action.accept(value)); }
  public double sum() { return summaryStatistics().getSum(); }
  public long count() { return stream.count(); }
  public double reduce(double start, DoubleBinaryOperator operator) {
    double result = start;
    Iterator<Double> items = stream.iterator();
    while (items.hasNext()) {
      result = operator.applyAsDouble(result, items.next());
    }
    return result;
  }
  public OptionalDouble average() {
    DoubleSummaryStatistics statistics = summaryStatistics();
    return statistics.getCount() == 0 ? OptionalDouble.empty() : OptionalDouble.of(statistics.getAverage());
  }
  public OptionalDouble max() {
    DoubleSummaryStatistics statistics = summaryStatistics();
    return statistics.getCount() == 0 ? OptionalDouble.empty() : OptionalDouble.of(statistics.getMax());
  }
  public OptionalDouble min() {
    DoubleSummaryStatistics statistics = summaryStatistics();
    return statistics.getCount() == 0 ? OptionalDouble.empty() : OptionalDouble.of(statistics.getMin());
  }
  public boolean anyMatch(DoublePredicate condition) { return stream.anyMatch(value -> condition.test(value)); }
  public boolean allMatch(DoublePredicate condition) { return stream.allMatch(value -> condition.test(value)); }
  public double[] toArray() {
    List<Double> items = stream.toList();
    double[] result = new double[items.size()];
    for (int i = 0; i < result.length; i++) {
      result[i] = items.get(i);
    }
    return result;
  }
  public DoubleSummaryStatistics summaryStatistics() {
    DoubleSummaryStatistics result = new DoubleSummaryStatistics();
    stream.forEach(value -> result.accept(value));
    return result;
  }
}

public class IntSummaryStatistics {
  private long count;
  private long sum;
  private int min = Integer.MAX_VALUE;
  private int max = Integer.MIN_VALUE;

  public IntSummaryStatistics() {}
  public void accept(int value) {
    count++;
    sum += value;
    min = Math.min(min, value);
    max = Math.max(max, value);
  }
  public long getCount() { return count; }
  public long getSum() { return sum; }
  public int getMin() { return min; }
  public int getMax() { return max; }
  public double getAverage() { return count == 0 ? 0.0 : (double) sum / count; }
  public String toString() {
    return String.format("IntSummaryStatistics{count=%d, sum=%d, min=%d, average=%f, max=%d}", count, sum, min, getAverage(), max);
  }
}

public class DoubleSummaryStatistics {
  private long count;
  private double sum;
  private double compensation;
  private double simpleSum;
  private double min = Double.POSITIVE_INFINITY;
  private double max = Double.NEGATIVE_INFINITY;

  public DoubleSummaryStatistics() {}
  // Compensated summation like in the original, which gives the same rounding errors
  public void accept(double value) {
    count++;
    simpleSum += value;
    double corrected = value - compensation;
    double result = sum + corrected;
    compensation = result - sum - corrected;
    sum = result;
    min = Math.min(min, value);
    max = Math.max(max, value);
  }
  public long getCount() { return count; }
  public double getSum() {
    double result = sum - compensation;
    return Double.isNaN(result) && Double.isInfinite(simpleSum) ? simpleSum : result;
  }
  public double getMin() { return min; }
  public double getMax() { return max; }
  public double getAverage() { return count == 0 ? 0.0 : getSum() / count; }
  public String toString() {
    return String.format("DoubleSummaryStatistics{count=%d, sum=%f, min=%f, average=%f, max=%f}", count, getSum(), min,
      getAverage(), max);
  }
}

public final class Collector<T, A, R> {
  private Supplier<A> supplier;
  private BiConsumer<A, T> accumulator;
  private Function<A, R> finisher;

  Collector(Supplier<A> supplier, BiConsumer<A, T> accumulator, Function<A, R> finisher) {
    this.supplier = supplier;
    this.accumulator = accumulator;
    this.finisher = finisher;
  }
  public Supplier<A> supplier() { return supplier; }
  public BiConsumer<A, T> accumulator() { return accumulator; }
  public Function<A, R> finisher() { return finisher; }
}

public final class Collectors {
  private Collectors() {}

  public static <T> Collector<T, ?, List<T>> toList() {
    return new Collector<T, List<T>, List<T>>(() -> new ArrayList<>(), (list, item) -> list.add(item), list -> list);
  }
  public static <T> Collector<T, ?, List<T>> toUnmodifiableList() {
    return new Collector<T, List<T>, List<T>>(() -> new ArrayList<>(), (list, item) -> list.add(item),
      list -> Collections.unmodifiableList(list));
  }
  public static <T> Collector<T, ?, Set<T>> toSet() {
    return new Collector<T, Set<T>, Set<T>>(() -> new HashSet<>(), (set, item) -> set.add(item), set -> set);
  }
  public static <T, C extends Collection<T>> Collector<T, ?, C> toCollection(Supplier<C> factory) {
    return new Collector<T, C, C>(factory, (items, item) -> items.add(item), items -> items);
  }
  public static Collector<CharSequence, ?, String> joining() { return joining("", "", ""); }
  public static Collector<CharSequence, ?, String> joining(CharSequence separator) { return joining(separator, "", ""); }
  public static Collector<CharSequence, ?, String> joining(CharSequence separator, CharSequence prefix, CharSequence suffix) {
    return new Collector<CharSequence, StringJoiner, String>(() -> new StringJoiner(separator, prefix, suffix),
      (joiner, item) -> joiner.add(item), joiner -> joiner.toString());
  }
  public static <T> Collector<T, ?, Long> counting() {
    return new Collector<T, long[], Long>(() -> new long[1], (count, item) -> count[0]++, count -> count[0]);
  }
  public static <T> Collector<T, ?, Integer> summingInt(ToIntFunction<? super T> function) {
    return new Collector<T, int[], Integer>(() -> new int[1], (sum, item) -> sum[0] += function.applyAsInt(item), sum -> sum[0]);
  }
  public static <T> Collector<T, ?, Long> summingLong(ToLongFunction<? super T> function) {
    return new Collector<T, long[], Long>(() -> new long[1], (sum, item) -> sum[0] += function.applyAsLong(item), sum -> sum[0]);
  }
  public static <T> Collector<T, ?, Double> summingDouble(ToDoubleFunction<? super T> function) {
    return new Collector<T, DoubleSummaryStatistics, Double>(() -> new DoubleSummaryStatistics(),
      (sum, item) -> sum.accept(function.applyAsDouble(item)), sum -> sum.getSum());
  }
  public static <T> Collector<T, ?, Double> averagingInt(ToIntFunction<? super T> function) {
    return new Collector<T, IntSummaryStatistics, Double>(() -> new IntSummaryStatistics(),
      (sum, item) -> sum.accept(function.applyAsInt(item)), sum -> sum.getAverage());
  }
  public static <T> Collector<T, ?, Double> averagingDouble(ToDoubleFunction<? super T> function) {
    return new Collector<T, DoubleSummaryStatistics, Double>(() -> new DoubleSummaryStatistics(),
      (sum, item) -> sum.accept(function.applyAsDouble(item)), sum -> sum.getAverage());
  }
  public static <T> Collector<T, ?, IntSummaryStatistics> summarizingInt(ToIntFunction<? super T> function) {
    return new Collector<T, IntSummaryStatistics, IntSummaryStatistics>(() -> new IntSummaryStatistics(),
      (sum, item) -> sum.accept(function.applyAsInt(item)), sum -> sum);
  }
  public static <T> Collector<T, ?, DoubleSummaryStatistics> summarizingDouble(ToDoubleFunction<? super T> function) {
    return new Collector<T, DoubleSummaryStatistics, DoubleSummaryStatistics>(() -> new DoubleSummaryStatistics(),
      (sum, item) -> sum.accept(function.applyAsDouble(item)), sum -> sum);
  }
  public static <T> Collector<T, ?, Optional<T>> minBy(Comparator<? super T> comparator) {
    return maxBy((x, y) -> comparator.compare(y, x));
  }
  public static <T> Collector<T, ?, Optional<T>> maxBy(Comparator<? super T> comparator) {
    return new Collector<T, List<T>, Optional<T>>(() -> new ArrayList<>(), (best, item) -> {
      if (best.isEmpty()) {
        best.add(item);
      } else if (comparator.compare(item, best.get(0)) > 0) {
        best.set(0, item);
      }
    }, best -> best.isEmpty() ? Optional.<T>empty() : Optional.of(best.get(0)));
  }
  public static <T, U, A, R> Collector<T, ?, R> mapping(Function<? super T, ? extends U> function,
      Collector<? super U, A, R> downstream) {
    BiConsumer<A, ? super U> accumulator = downstream.accumulator();
    return new Collector<T, A, R>(downstream.supplier(), (container, item) -> accumulator.accept(container, function.apply(item)),
      downstream.finisher());
  }
  public static <T, A, R> Collector<T, ?, R> filtering(Predicate<? super T> filter, Collector<? super T, A, R> downstream) {
    BiConsumer<A, ? super T> accumulator = downstream.accumulator();
    return new Collector<T, A, R>(downstream.supplier(), (container, item) -> {
      if (filter.test(item)) {
        accumulator.accept(container, item);
      }
    }, downstream.finisher());
  }
  public static <T, A, R, S> Collector<T, A, S> collectingAndThen(Collector<T, A, R> downstream, Function<R, S> function) {
    Function<A, R> finisher = downstream.finisher();
    return new Collector<T, A, S>(downstream.supplier(), downstream.accumulator(),
      container -> function.apply(finisher.apply(container)));
  }
  public static <T> Collector<T, ?, T> reducing(T start, BinaryOperator<T> operator) {
    return new Collector<T, List<T>, T>(() -> new ArrayList<>(Arrays.asList(start)),
      (result, item) -> result.set(0, operator.apply(result.get(0), item)), result -> result.get(0));
  }
  public static <T, K> Collector<T, ?, Map<K, List<T>>> groupingBy(Function<? super T, ? extends K> key) {
    return new Collector<T, Map<K, List<T>>, Map<K, List<T>>>(() -> new HashMap<>(),
      (map, item) -> map.computeIfAbsent(key.apply(item), any -> new ArrayList<>()).add(item), map -> map);
  }
  public static <T, K, A, D> Collector<T, ?, Map<K, D>> groupingBy(Function<? super T, ? extends K> key,
      Collector<? super T, A, D> downstream) {
    return new Collector<T, Map<K, Object>, Map<K, D>>(() -> new HashMap<>(), (map, item) -> collectGroup(map, key, downstream, item),
      map -> finishGroups(map, downstream));
  }
  public static <T, K, D, A, M extends Map<K, D>> Collector<T, ?, M> groupingBy(Function<? super T, ? extends K> key,
      Supplier<M> factory, Collector<? super T, A, D> downstream) {
    return new Collector<T, Map<K, Object>, M>(() -> (Map<K, Object>) (Object) factory.get(),
      (map, item) -> collectGroup(map, key, downstream, item), map -> (M) (Object) finishGroups(map, downstream));
  }
  private static <T, K, A, D> void collectGroup(Map<K, Object> map, Function<? super T, ? extends K> key,
      Collector<? super T, A, D> downstream, T item) {
    K group = Objects.requireNonNull(key.apply(item), "element cannot be mapped to a null key");
    Object container = map.get(group);
    if (container == null) {
      container = downstream.supplier().get();
      map.put(group, container);
    }
    BiConsumer<A, ? super T> accumulator = downstream.accumulator();
    accumulator.accept((A) container, item);
  }
  private static <K, A, D> Map<K, D> finishGroups(Map<K, Object> map, Collector<?, A, D> downstream) {
    Function<A, D> finisher = downstream.finisher();
    map.replaceAll((group, container) -> finisher.apply((A) container));
    return (Map<K, D>) (Object) map;
  }
  public static <T> Collector<T, ?, Map<Boolean, List<T>>> partitioningBy(Predicate<? super T> condition) {
    return partitioningBy(condition, Collectors.<T>toList());
  }
  public static <T, A, D> Collector<T, ?, Map<Boolean, D>> partitioningBy(Predicate<? super T> condition,
      Collector<? super T, A, D> downstream) {
    return new Collector<T, Map<Boolean, Object>, Map<Boolean, D>>(() -> {
      Map<Boolean, Object> map = new LinkedHashMap<>();
      map.put(false, downstream.supplier().get());
      map.put(true, downstream.supplier().get());
      return map;
    }, (map, item) -> {
      BiConsumer<A, ? super T> accumulator = downstream.accumulator();
      accumulator.accept((A) map.get(condition.test(item)), item);
    }, map -> finishGroups(map, downstream));
  }
  public static <T, K, U> Collector<T, ?, Map<K, U>> toMap(Function<? super T, ? extends K> key,
      Function<? super T, ? extends U> value) {
    return new Collector<T, Map<K, U>, Map<K, U>>(() -> new HashMap<>(), (map, item) -> {
      K name = key.apply(item);
      U content = Objects.requireNonNull(value.apply(item));
      U old = map.putIfAbsent(name, content);
      if (old != null) {
        throw new IllegalStateException("Duplicate key " + name + " (attempted merging values " + old + " and " + content + ")");
      }
    }, map -> map);
  }
  public static <T, K, U> Collector<T, ?, Map<K, U>> toMap(Function<? super T, ? extends K> key,
      Function<? super T, ? extends U> value, BinaryOperator<U> merge) {
    return new Collector<T, Map<K, U>, Map<K, U>>(() -> new HashMap<>(),
      (map, item) -> map.merge(key.apply(item), value.apply(item), merge), map -> map);
  }
  public static <T, K, U, M extends Map<K, U>> Collector<T, ?, M> toMap(Function<? super T, ? extends K> key,
      Function<? super T, ? extends U> value, BinaryOperator<U> merge, Supplier<M> factory) {
    return new Collector<T, M, M>(factory, (map, item) -> map.merge(key.apply(item), value.apply(item), merge), map -> map);
  }
}
