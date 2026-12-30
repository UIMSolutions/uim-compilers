package java.util;

public interface Iterator<E> {
  boolean hasNext();
  E next();
  default void remove() { throw new UnsupportedOperationException("remove"); }
  default void forEachRemaining(Consumer<? super E> action) {
    while (hasNext()) {
      action.accept(next());
    }
  }
}

public interface ListIterator<E> extends Iterator<E> {
  boolean hasPrevious();
  E previous();
  int nextIndex();
  int previousIndex();
  void set(E value);
  void add(E value);
}

public interface Collection<E> extends Iterable<E> {
  int size();
  boolean isEmpty();
  boolean contains(Object value);
  boolean add(E value);
  boolean remove(Object value);
  boolean containsAll(Collection<?> other);
  boolean addAll(Collection<? extends E> other);
  boolean removeAll(Collection<?> other);
  boolean retainAll(Collection<?> other);
  boolean removeIf(Predicate<? super E> filter);
  void clear();
  Object[] toArray();
  <T> T[] toArray(T[] target);
  default <T> T[] toArray(IntFunction<T[]> generator) { return toArray(generator.apply(0)); }
  default Stream<E> stream() { return new Stream<>(iterator()); }
}

public abstract class AbstractCollection<E> implements Collection<E> {
  public abstract Iterator<E> iterator();
  public abstract int size();
  public boolean isEmpty() { return size() == 0; }
  public boolean contains(Object value) {
    for (E item : this) {
      if (Objects.equals(value, item)) {
        return true;
      }
    }
    return false;
  }
  public boolean add(E value) { throw new UnsupportedOperationException(); }
  public boolean remove(Object value) {
    Iterator<E> iterator = iterator();
    while (iterator.hasNext()) {
      if (Objects.equals(value, iterator.next())) {
        iterator.remove();
        return true;
      }
    }
    return false;
  }
  public boolean containsAll(Collection<?> other) {
    for (Object item : other) {
      if (!contains(item)) {
        return false;
      }
    }
    return true;
  }
  public boolean addAll(Collection<? extends E> other) {
    boolean isChanged = false;
    for (E item : other) {
      isChanged |= add(item);
    }
    return isChanged;
  }
  public boolean removeAll(Collection<?> other) {
    Objects.requireNonNull(other);
    return removeIf(item -> other.contains(item));
  }
  public boolean retainAll(Collection<?> other) {
    Objects.requireNonNull(other);
    return removeIf(item -> !other.contains(item));
  }
  public boolean removeIf(Predicate<? super E> filter) {
    boolean isChanged = false;
    Iterator<E> iterator = iterator();
    while (iterator.hasNext()) {
      if (filter.test(iterator.next())) {
        iterator.remove();
        isChanged = true;
      }
    }
    return isChanged;
  }
  public void clear() {
    Iterator<E> iterator = iterator();
    while (iterator.hasNext()) {
      iterator.next();
      iterator.remove();
    }
  }
  public Object[] toArray() {
    Object[] result = new Object[size()];
    int index = 0;
    for (E item : this) {
      result[index++] = item;
    }
    return result;
  }
  public <T> T[] toArray(T[] target) {
    int size = size();
    if (target.length < size) {
      target = Arrays.copyOf(target, size);
    }
    int index = 0;
    for (E item : this) {
      target[index++] = (T) item;
    }
    if (index < target.length) {
      target[index] = null;
    }
    return target;
  }
  public String toString() {
    StringBuilder result = new StringBuilder("[");
    boolean isFirst = true;
    for (E item : this) {
      if (!isFirst) {
        result.append(", ");
      }
      isFirst = false;
      result.append(item == this ? "(this Collection)" : String.valueOf(item));
    }
    return result.append("]").toString();
  }
}

public interface SequencedCollection<E> extends Collection<E> {}

public interface List<E> extends SequencedCollection<E> {
  E get(int index);
  E set(int index, E value);
  void add(int index, E value);
  E remove(int index);
  int indexOf(Object value);
  int lastIndexOf(Object value);
  boolean addAll(int index, Collection<? extends E> other);
  List<E> subList(int start, int end);
  ListIterator<E> listIterator();
  ListIterator<E> listIterator(int index);
  void sort(Comparator<? super E> comparator);
  void replaceAll(UnaryOperator<E> operator);
  E getFirst();
  E getLast();
  E removeFirst();
  E removeLast();
  void addFirst(E value);
  void addLast(E value);
  List<E> reversed();

  static <E> List<E> of(E... values) {
    for (E value : values) {
      Objects.requireNonNull(value);
    }
    return new ImmutableList<>(Arrays.copyOf(values, values.length));
  }
  static <E> List<E> copyOf(Collection<? extends E> values) {
    if (values instanceof ImmutableList) {
      return (List<E>) (Object) values;
    }
    Object[] items = values.toArray();
    for (Object item : items) {
      Objects.requireNonNull(item);
    }
    return new ImmutableList<>((E[]) items);
  }
}

public abstract class AbstractList<E> extends AbstractCollection<E> implements List<E> {
  protected int modCount = 0;

  public abstract E get(int index);
  public E set(int index, E value) { throw new UnsupportedOperationException(); }
  public void add(int index, E value) { throw new UnsupportedOperationException(); }
  public E remove(int index) { throw new UnsupportedOperationException(); }
  public boolean add(E value) {
    add(size(), value);
    return true;
  }
  public int indexOf(Object value) {
    int size = size();
    for (int i = 0; i < size; i++) {
      if (Objects.equals(value, get(i))) {
        return i;
      }
    }
    return -1;
  }
  public int lastIndexOf(Object value) {
    for (int i = size() - 1; i >= 0; i--) {
      if (Objects.equals(value, get(i))) {
        return i;
      }
    }
    return -1;
  }
  public boolean contains(Object value) { return indexOf(value) >= 0; }
  public boolean addAll(int index, Collection<? extends E> other) {
    for (E item : other) {
      add(index++, item);
    }
    return other.size() > 0;
  }
  public void clear() {
    for (int i = size() - 1; i >= 0; i--) {
      remove(i);
    }
  }
  public Iterator<E> iterator() { return new Cursor(0); }
  public ListIterator<E> listIterator() { return new Cursor(0); }
  public ListIterator<E> listIterator(int index) {
    if (index < 0 || index > size()) {
      throw new IndexOutOfBoundsException("Index: " + index);
    }
    return new Cursor(index);
  }
  public List<E> subList(int start, int end) {
    if (start < 0) {
      throw new IndexOutOfBoundsException("fromIndex = " + start);
    }
    if (end > size()) {
      throw new IndexOutOfBoundsException("toIndex = " + end);
    }
    if (start > end) {
      throw new IllegalArgumentException("fromIndex(" + start + ") > toIndex(" + end + ")");
    }
    return new SubList<>(this, start, end - start);
  }
  public void sort(Comparator<? super E> comparator) {
    Object[] items = toArray();
    Arrays.sort((E[]) items, comparator);
    for (int i = 0; i < items.length; i++) {
      set(i, (E) items[i]);
    }
  }
  public void replaceAll(UnaryOperator<E> operator) {
    int size = size();
    for (int i = 0; i < size; i++) {
      set(i, operator.apply(get(i)));
    }
  }
  private void requireElement() {
    if (isEmpty()) {
      throw new NoSuchElementException();
    }
  }
  public E getFirst() { requireElement(); return get(0); }
  public E getLast() { requireElement(); return get(size() - 1); }
  public E removeFirst() { requireElement(); return remove(0); }
  public E removeLast() { requireElement(); return remove(size() - 1); }
  public void addFirst(E value) { add(0, value); }
  public void addLast(E value) { add(value); }
  public List<E> reversed() {
    List<E> result = new ArrayList<>(this);
    Collections.reverse(result);
    return result;
  }
  public boolean equals(Object other) {
    if (this == other) {
      return true;
    }
    if (!(other instanceof List<?> list) || list.size() != size()) {
      return false;
    }
    Iterator<?> iterator = list.iterator();
    for (E item : this) {
      if (!iterator.hasNext() || !Objects.equals(item, iterator.next())) {
        return false;
      }
    }
    return true;
  }
  public int hashCode() {
    int result = 1;
    for (E item : this) {
      result = 31 * result + (item == null ? 0 : item.hashCode());
    }
    return result;
  }

  private class Cursor implements ListIterator<E> {
    private int index;
    private int last = -1;
    private int expected = modCount;

    Cursor(int index) { this.index = index; }

    private void check() {
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
    }
    public boolean hasNext() { return index != size(); }
    public E next() {
      check();
      if (index >= size()) {
        throw new NoSuchElementException();
      }
      last = index;
      return get(index++);
    }
    public boolean hasPrevious() { return index > 0; }
    public E previous() {
      check();
      if (index <= 0) {
        throw new NoSuchElementException();
      }
      last = --index;
      return get(index);
    }
    public int nextIndex() { return index; }
    public int previousIndex() { return index - 1; }
    public void remove() {
      if (last < 0) {
        throw new IllegalStateException();
      }
      check();
      AbstractList.this.remove(last);
      if (last < index) {
        index--;
      }
      last = -1;
      expected = modCount;
    }
    public void set(E value) {
      if (last < 0) {
        throw new IllegalStateException();
      }
      check();
      AbstractList.this.set(last, value);
    }
    public void add(E value) {
      check();
      AbstractList.this.add(index++, value);
      last = -1;
      expected = modCount;
    }
  }
}

class SubList<E> extends AbstractList<E> {
  private AbstractList<E> base;
  private int offset;
  private int size;

  SubList(AbstractList<E> base, int offset, int size) {
    this.base = base;
    this.offset = offset;
    this.size = size;
    modCount = base.modCount;
  }
  private void check(int index, int limit) {
    if (base.modCount != modCount) {
      throw new ConcurrentModificationException();
    }
    if (index < 0 || index >= limit) {
      throw new IndexOutOfBoundsException("Index " + index + " out of bounds for length " + size);
    }
  }
  public int size() {
    check(0, 1);
    return size;
  }
  public E get(int index) { check(index, size); return base.get(offset + index); }
  public E set(int index, E value) { check(index, size); return base.set(offset + index, value); }
  public void add(int index, E value) {
    check(index, size + 1);
    base.add(offset + index, value);
    modCount = base.modCount;
    size++;
  }
  public E remove(int index) {
    check(index, size);
    E result = base.remove(offset + index);
    modCount = base.modCount;
    size--;
    return result;
  }
}

class ImmutableList<E> extends AbstractList<E> {
  private E[] items;

  ImmutableList(E[] items) { this.items = items; }
  public int size() { return items.length; }
  public E get(int index) {
    if (index < 0 || index >= items.length) {
      // The original has a special class for up to two elements
      throw items.length > 0 && items.length < 3
        ? new IndexOutOfBoundsException("Index: " + index + " Size: " + items.length)
        : new ArrayIndexOutOfBoundsException("Index " + index + " out of bounds for length " + items.length);
    }
    return items[index];
  }
  public boolean add(E value) { throw new UnsupportedOperationException(); }
  public boolean remove(Object value) { throw new UnsupportedOperationException(); }
  public boolean addAll(Collection<? extends E> other) { throw new UnsupportedOperationException(); }
  public boolean removeIf(Predicate<? super E> filter) { throw new UnsupportedOperationException(); }
  public void clear() { throw new UnsupportedOperationException(); }
  public void sort(Comparator<? super E> comparator) { throw new UnsupportedOperationException(); }
  public void replaceAll(UnaryOperator<E> operator) { throw new UnsupportedOperationException(); }
}

// Result of Arrays.asList()
class ArrayView<E> extends AbstractList<E> {
  private E[] items;

  ArrayView(E[] items) { this.items = items; }
  public int size() { return items.length; }
  public E get(int index) { return items[index]; }
  public E set(int index, E value) {
    E old = items[index];
    items[index] = value;
    return old;
  }
}

public interface RandomAccess {}

public class ArrayList<E> extends AbstractList<E> implements RandomAccess, Cloneable {
  private Object[] items;
  private int size;

  public ArrayList() { items = new Object[10]; }
  public ArrayList(int capacity) {
    if (capacity < 0) {
      throw new IllegalArgumentException("Illegal Capacity: " + capacity);
    }
    items = new Object[capacity];
  }
  public ArrayList(Collection<? extends E> other) {
    items = other.toArray();
    size = items.length;
  }

  private void check(int index) {
    if (index < 0 || index >= size) {
      throw new IndexOutOfBoundsException("Index " + index + " out of bounds for length " + size);
    }
  }
  private void grow(int count) {
    if (count > items.length) {
      items = Arrays.copyOf(items, Math.max(count, items.length + (items.length >> 1) + 1));
    }
  }
  public int size() { return size; }
  public boolean isEmpty() { return size == 0; }
  public E get(int index) {
    if (index < 0 || index >= size) {
      check(index);
    }
    return (E) items[index];
  }
  public E set(int index, E value) {
    check(index);
    E old = (E) items[index];
    items[index] = value;
    return old;
  }
  public boolean add(E value) {
    modCount++;
    if (size == items.length) {
      grow(size + 1);
    }
    items[size++] = value;
    return true;
  }
  public void add(int index, E value) {
    if (index < 0 || index > size) {
      throw new IndexOutOfBoundsException("Index: " + index + ", Size: " + size);
    }
    modCount++;
    grow(size + 1);
    System.arraycopy(items, index, items, index + 1, size - index);
    items[index] = value;
    size++;
  }
  public E remove(int index) {
    check(index);
    modCount++;
    E old = (E) items[index];
    System.arraycopy(items, index + 1, items, index, size - index - 1);
    items[--size] = null;
    return old;
  }
  public boolean remove(Object value) {
    int index = indexOf(value);
    if (index < 0) {
      return false;
    }
    remove(index);
    return true;
  }
  public boolean addAll(Collection<? extends E> other) {
    Object[] added = other.toArray();
    modCount++;
    grow(size + added.length);
    System.arraycopy(added, 0, items, size, added.length);
    size += added.length;
    return added.length > 0;
  }
  public boolean addAll(int index, Collection<? extends E> other) {
    if (index < 0 || index > size) {
      throw new IndexOutOfBoundsException("Index: " + index + ", Size: " + size);
    }
    Object[] added = other.toArray();
    modCount++;
    grow(size + added.length);
    System.arraycopy(items, index, items, index + added.length, size - index);
    System.arraycopy(added, 0, items, index, added.length);
    size += added.length;
    return added.length > 0;
  }
  public boolean removeIf(Predicate<? super E> filter) {
    int expected = modCount;
    Object[] kept = new Object[size];
    int count = 0;
    for (int i = 0; i < size; i++) {
      E item = (E) items[i];
      if (!filter.test(item)) {
        kept[count++] = item;
      }
    }
    if (modCount != expected) {
      throw new ConcurrentModificationException();
    }
    if (count == size) {
      return false;
    }
    modCount++;
    items = kept;
    size = count;
    return true;
  }
  public void clear() {
    modCount++;
    items = new Object[10];
    size = 0;
  }
  public int indexOf(Object value) {
    for (int i = 0; i < size; i++) {
      if (value == null ? items[i] == null : value.equals(items[i])) {
        return i;
      }
    }
    return -1;
  }
  public Object[] toArray() { return Arrays.copyOf(items, size); }
  public void sort(Comparator<? super E> comparator) {
    int expected = modCount;
    Arrays.sort((E[]) items, 0, size, comparator);
    if (modCount != expected) {
      throw new ConcurrentModificationException();
    }
    modCount++;
  }
  public void forEach(Consumer<? super E> action) {
    int expected = modCount;
    for (int i = 0; i < size && modCount == expected; i++) {
      action.accept((E) items[i]);
    }
    if (modCount != expected) {
      throw new ConcurrentModificationException();
    }
  }
  public Iterator<E> iterator() { return new ArrayCursor(); }
  public void ensureCapacity(int capacity) { grow(capacity); }
  public void trimToSize() {}
  public Object clone() { return new ArrayList<>(this); }

  private class ArrayCursor implements Iterator<E> {
    private int index;
    private int last = -1;
    private int expected = modCount;

    public boolean hasNext() { return index != size; }
    public E next() {
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      if (index >= size) {
        throw new NoSuchElementException();
      }
      last = index;
      return (E) items[index++];
    }
    public void remove() {
      if (last < 0) {
        throw new IllegalStateException();
      }
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      ArrayList.this.remove(last);
      index = last;
      last = -1;
      expected = modCount;
    }
  }
}

public class Vector<E> extends ArrayList<E> {
  public Vector() {}
  public Vector(int capacity) { super(capacity); }
  public Vector(Collection<? extends E> other) { super(other); }
  public E firstElement() { return getFirst(); }
  public E lastElement() { return getLast(); }
  public E elementAt(int index) { return get(index); }
  public void addElement(E value) { add(value); }
}

public class Stack<E> extends Vector<E> {
  public Stack() {}
  public E push(E value) {
    add(value);
    return value;
  }
  public E pop() {
    if (isEmpty()) {
      throw new EmptyStackException();
    }
    return remove(size() - 1);
  }
  public E peek() {
    if (isEmpty()) {
      throw new EmptyStackException();
    }
    return get(size() - 1);
  }
  public boolean empty() { return isEmpty(); }
  public int search(Object value) {
    int index = lastIndexOf(value);
    return index < 0 ? -1 : size() - index;
  }
}

public interface Queue<E> extends Collection<E> {
  boolean offer(E value);
  E remove();
  E poll();
  E element();
  E peek();
}

public interface Deque<E> extends Queue<E>, SequencedCollection<E> {
  void addFirst(E value);
  void addLast(E value);
  boolean offerFirst(E value);
  boolean offerLast(E value);
  E removeFirst();
  E removeLast();
  E pollFirst();
  E pollLast();
  E getFirst();
  E getLast();
  E peekFirst();
  E peekLast();
  void push(E value);
  E pop();
  Iterator<E> descendingIterator();
}

public class ArrayDeque<E> extends AbstractCollection<E> implements Deque<E> {
  private Object[] items = new Object[16];
  private int head;
  private int size;

  public ArrayDeque() {}
  public ArrayDeque(int capacity) {}
  public ArrayDeque(Collection<? extends E> other) { addAll(other); }

  private void grow() {
    if (size == items.length) {
      Object[] larger = new Object[size * 2];
      System.arraycopy(items, head, larger, 0, size - head);
      System.arraycopy(items, 0, larger, size - head, head);
      items = larger;
      head = 0;
    }
  }
  private int position(int index) { return (head + index) & (items.length - 1); }

  public int size() { return size; }
  public boolean isEmpty() { return size == 0; }
  public void addFirst(E value) {
    Objects.requireNonNull(value);
    grow();
    head = (head - 1) & (items.length - 1);
    items[head] = value;
    size++;
  }
  public void addLast(E value) {
    Objects.requireNonNull(value);
    grow();
    items[position(size)] = value;
    size++;
  }
  public boolean offerFirst(E value) { addFirst(value); return true; }
  public boolean offerLast(E value) { addLast(value); return true; }
  public E pollFirst() {
    if (size == 0) {
      return null;
    }
    E result = (E) items[head];
    items[head] = null;
    head = (head + 1) & (items.length - 1);
    size--;
    return result;
  }
  public E pollLast() {
    if (size == 0) {
      return null;
    }
    int position = position(size - 1);
    E result = (E) items[position];
    items[position] = null;
    size--;
    return result;
  }
  public E peekFirst() { return size == 0 ? null : (E) items[head]; }
  public E peekLast() { return size == 0 ? null : (E) items[position(size - 1)]; }
  private void requireElement() {
    if (size == 0) {
      throw new NoSuchElementException();
    }
  }
  public E removeFirst() { requireElement(); return pollFirst(); }
  public E removeLast() { requireElement(); return pollLast(); }
  public E getFirst() { requireElement(); return peekFirst(); }
  public E getLast() { requireElement(); return peekLast(); }
  public boolean add(E value) { addLast(value); return true; }
  public boolean offer(E value) { addLast(value); return true; }
  public E remove() { return removeFirst(); }
  public E poll() { return pollFirst(); }
  public E element() { return getFirst(); }
  public E peek() { return peekFirst(); }
  public void push(E value) { addFirst(value); }
  public E pop() { return removeFirst(); }
  public void clear() {
    items = new Object[16];
    head = 0;
    size = 0;
  }
  private void removeAt(int index) {
    for (int i = index; i < size - 1; i++) {
      items[position(i)] = items[position(i + 1)];
    }
    items[position(size - 1)] = null;
    size--;
  }
  public Iterator<E> iterator() { return new Cursor(0, 1); }
  public Iterator<E> descendingIterator() { return new Cursor(size - 1, -1); }

  private class Cursor implements Iterator<E> {
    private int index;
    private int step;
    private int last = -1;

    Cursor(int index, int step) {
      this.index = index;
      this.step = step;
    }
    public boolean hasNext() { return index >= 0 && index < size; }
    public E next() {
      if (!hasNext()) {
        throw new NoSuchElementException();
      }
      last = index;
      index += step;
      return (E) items[position(last)];
    }
    public void remove() {
      if (last < 0) {
        throw new IllegalStateException();
      }
      removeAt(last);
      if (step > 0) {
        index--;
      }
      last = -1;
    }
  }
}

public class LinkedList<E> extends AbstractList<E> implements Deque<E> {
  private static class Node<E> {
    E value;
    Node<E> previous;
    Node<E> next;
    Node(E value) { this.value = value; }
  }

  private Node<E> first;
  private Node<E> last;
  private int size;

  public LinkedList() {}
  public LinkedList(Collection<? extends E> other) { addAll(other); }

  private Node<E> node(int index) {
    if (index < 0 || index >= size) {
      throw new IndexOutOfBoundsException("Index: " + index + ", Size: " + size);
    }
    Node<E> node;
    if (index < size / 2) {
      node = first;
      for (int i = 0; i < index; i++) {
        node = node.next;
      }
    } else {
      node = last;
      for (int i = size - 1; i > index; i--) {
        node = node.previous;
      }
    }
    return node;
  }
  private void insertBefore(Node<E> next, E value) {
    Node<E> node = new Node<>(value);
    Node<E> previous = next == null ? last : next.previous;
    node.previous = previous;
    node.next = next;
    if (previous == null) {
      first = node;
    } else {
      previous.next = node;
    }
    if (next == null) {
      last = node;
    } else {
      next.previous = node;
    }
    size++;
    modCount++;
  }
  private E unlink(Node<E> node) {
    if (node.previous == null) {
      first = node.next;
    } else {
      node.previous.next = node.next;
    }
    if (node.next == null) {
      last = node.previous;
    } else {
      node.next.previous = node.previous;
    }
    size--;
    modCount++;
    return node.value;
  }

  public int size() { return size; }
  public E get(int index) { return node(index).value; }
  public E set(int index, E value) {
    Node<E> node = node(index);
    E old = node.value;
    node.value = value;
    return old;
  }
  public boolean add(E value) { insertBefore(null, value); return true; }
  public void add(int index, E value) { insertBefore(index == size ? null : node(index), value); }
  public E remove(int index) { return unlink(node(index)); }
  public boolean remove(Object value) {
    for (Node<E> node = first; node != null; node = node.next) {
      if (Objects.equals(value, node.value)) {
        unlink(node);
        return true;
      }
    }
    return false;
  }
  public int indexOf(Object value) {
    int index = 0;
    for (Node<E> node = first; node != null; node = node.next) {
      if (Objects.equals(value, node.value)) {
        return index;
      }
      index++;
    }
    return -1;
  }
  public void clear() {
    first = null;
    last = null;
    size = 0;
    modCount++;
  }
  public void addFirst(E value) { insertBefore(first, value); }
  public void addLast(E value) { insertBefore(null, value); }
  public boolean offerFirst(E value) { addFirst(value); return true; }
  public boolean offerLast(E value) { addLast(value); return true; }
  public E pollFirst() { return first == null ? null : unlink(first); }
  public E pollLast() { return last == null ? null : unlink(last); }
  public E peekFirst() { return first == null ? null : first.value; }
  public E peekLast() { return last == null ? null : last.value; }
  public boolean offer(E value) { return add(value); }
  public E remove() { return removeFirst(); }
  public E poll() { return pollFirst(); }
  public E element() { return getFirst(); }
  public E peek() { return peekFirst(); }
  public void push(E value) { addFirst(value); }
  public E pop() { return removeFirst(); }
  public Iterator<E> iterator() { return new Cursor(true); }
  public Iterator<E> descendingIterator() { return new Cursor(false); }

  private class Cursor implements Iterator<E> {
    private Node<E> node;
    private Node<E> returned;
    private boolean isForward;
    private int expected = modCount;

    Cursor(boolean isForward) {
      this.isForward = isForward;
      node = isForward ? first : last;
    }
    public boolean hasNext() { return node != null; }
    public E next() {
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      if (node == null) {
        throw new NoSuchElementException();
      }
      returned = node;
      node = isForward ? node.next : node.previous;
      return returned.value;
    }
    public void remove() {
      if (returned == null) {
        throw new IllegalStateException();
      }
      unlink(returned);
      returned = null;
      expected = modCount;
    }
  }
}

public class PriorityQueue<E> extends AbstractCollection<E> implements Queue<E> {
  private Object[] items = new Object[11];
  private int size;
  private Comparator<? super E> comparator;

  public PriorityQueue() {}
  public PriorityQueue(int capacity) {}
  public PriorityQueue(Comparator<? super E> comparator) { this.comparator = comparator; }
  public PriorityQueue(int capacity, Comparator<? super E> comparator) { this.comparator = comparator; }
  public PriorityQueue(Collection<? extends E> other) {
    items = Arrays.copyOf(other.toArray(), other.size() + 1);
    size = other.size();
    for (int i = (size >>> 1) - 1; i >= 0; i--) {
      siftDown(i, (E) items[i]);
    }
  }

  private int compare(Object x, Object y) {
    return comparator == null ? ((Comparable<Object>) x).compareTo(y) : comparator.compare((E) x, (E) y);
  }
  private void siftUp(int index, E value) {
    while (index > 0) {
      int parent = (index - 1) >>> 1;
      if (compare(value, items[parent]) >= 0) {
        break;
      }
      items[index] = items[parent];
      index = parent;
    }
    items[index] = value;
  }
  private void siftDown(int index, E value) {
    int half = size >>> 1;
    while (index < half) {
      int child = 2 * index + 1;
      if (child + 1 < size && compare(items[child], items[child + 1]) > 0) {
        child++;
      }
      if (compare(value, items[child]) <= 0) {
        break;
      }
      items[index] = items[child];
      index = child;
    }
    items[index] = value;
  }

  public int size() { return size; }
  public boolean offer(E value) {
    Objects.requireNonNull(value);
    if (size == items.length) {
      items = Arrays.copyOf(items, size * 2);
    }
    if (size == 0 && comparator == null) {
      ((Comparable<Object>) value).compareTo(value);
    }
    size++;
    siftUp(size - 1, value);
    return true;
  }
  public boolean add(E value) { return offer(value); }
  public E peek() { return (E) items[0]; }
  public E element() {
    if (size == 0) {
      throw new NoSuchElementException();
    }
    return (E) items[0];
  }
  public E poll() {
    if (size == 0) {
      return null;
    }
    E result = (E) items[0];
    E moved = (E) items[--size];
    items[size] = null;
    if (size > 0) {
      siftDown(0, moved);
    }
    return result;
  }
  public E remove() {
    if (size == 0) {
      throw new NoSuchElementException();
    }
    return poll();
  }
  public void clear() {
    items = new Object[11];
    size = 0;
  }
  private void removeAt(int index) {
    E moved = (E) items[--size];
    items[size] = null;
    if (index != size) {
      siftDown(index, moved);
      if (items[index] == moved) {
        siftUp(index, moved);
      }
    }
  }
  public boolean remove(Object value) {
    for (int i = 0; i < size; i++) {
      if (value.equals(items[i])) {
        removeAt(i);
        return true;
      }
    }
    return false;
  }
  public boolean removeIf(Predicate<? super E> filter) {
    List<E> kept = new ArrayList<>();
    for (E item : this) {
      if (!filter.test(item)) {
        kept.add(item);
      }
    }
    boolean isChanged = kept.size() < size;
    clear();
    addAll(kept);
    return isChanged;
  }
  public Iterator<E> iterator() {
    return new Iterator<E>() {
      private int index;
      public boolean hasNext() { return index < size; }
      public E next() {
        if (index >= size) {
          throw new NoSuchElementException();
        }
        return (E) items[index++];
      }
      public void remove() { removeAt(--index); }
    };
  }
}

public interface Set<E> extends Collection<E> {
  static <E> Set<E> of(E... values) {
    Set<E> result = new LinkedHashSet<>();
    for (E value : values) {
      if (!result.add(Objects.requireNonNull(value))) {
        throw new IllegalArgumentException("duplicate element: " + value);
      }
    }
    return new ImmutableSet<>(result);
  }
  static <E> Set<E> copyOf(Collection<? extends E> values) { return new ImmutableSet<>(new LinkedHashSet<E>(values)); }
}

public abstract class AbstractSet<E> extends AbstractCollection<E> implements Set<E> {
  public boolean equals(Object other) {
    return this == other || other instanceof Set<?> set && set.size() == size() && containsAll(set);
  }
  public int hashCode() {
    int result = 0;
    for (E item : this) {
      result += Objects.hashCode(item);
    }
    return result;
  }
}

class ImmutableSet<E> extends AbstractSet<E> {
  private Collection<E> items;

  ImmutableSet(Collection<E> items) { this.items = items; }
  public int size() { return items.size(); }
  public boolean contains(Object value) { return items.contains(value); }
  public boolean remove(Object value) { throw new UnsupportedOperationException(); }
  public boolean removeIf(Predicate<? super E> filter) { throw new UnsupportedOperationException(); }
  public void clear() { throw new UnsupportedOperationException(); }
  public Iterator<E> iterator() {
    Iterator<E> iterator = items.iterator();
    return new Iterator<E>() {
      public boolean hasNext() { return iterator.hasNext(); }
      public E next() { return iterator.next(); }
    };
  }
}

public class HashSet<E> extends AbstractSet<E> implements Cloneable {
  HashMap<E, Object> map;

  public HashSet() { map = new HashMap<>(); }
  public HashSet(int capacity) { map = new HashMap<>(capacity); }
  public HashSet(int capacity, float loadFactor) { map = new HashMap<>(capacity); }
  public HashSet(Collection<? extends E> other) {
    map = new HashMap<>(Math.max((int) (other.size() / 0.75f) + 1, 16));
    addAll(other);
  }
  public int size() { return map.size(); }
  public boolean contains(Object value) { return map.containsKey(value); }
  public boolean add(E value) { return map.put(value, this) == null; }
  public boolean remove(Object value) { return map.remove(value) != null; }
  public void clear() { map.clear(); }
  public Iterator<E> iterator() { return map.keySet().iterator(); }
}

public class LinkedHashSet<E> extends HashSet<E> implements SequencedCollection<E> {
  public LinkedHashSet() { map = new LinkedHashMap<>(); }
  public LinkedHashSet(int capacity) { map = new LinkedHashMap<>(); }
  public LinkedHashSet(Collection<? extends E> other) {
    map = new LinkedHashMap<>();
    addAll(other);
  }
  public E getFirst() { return iterator().next(); }
}

public interface SortedSet<E> extends Set<E> {
  E first();
  E last();
}

public interface NavigableSet<E> extends SortedSet<E> {
  E lower(E value);
  E floor(E value);
  E ceiling(E value);
  E higher(E value);
  E pollFirst();
  E pollLast();
}

public class TreeSet<E> extends AbstractSet<E> implements NavigableSet<E> {
  private TreeMap<E, Object> map;

  public TreeSet() { map = new TreeMap<>(); }
  public TreeSet(Comparator<? super E> comparator) { map = new TreeMap<>(comparator); }
  public TreeSet(Collection<? extends E> other) {
    map = new TreeMap<>();
    addAll(other);
  }
  public int size() { return map.size(); }
  public boolean contains(Object value) { return map.containsKey(value); }
  public boolean add(E value) { return map.put(value, this) == null; }
  public boolean remove(Object value) { return map.remove(value) != null; }
  public void clear() { map.clear(); }
  public Iterator<E> iterator() { return map.keySet().iterator(); }
  public E first() { return map.firstKey(); }
  public E last() { return map.lastKey(); }
  public E getFirst() { return map.firstKey(); }
  public E getLast() { return map.lastKey(); }
  public E lower(E value) { return map.lowerKey(value); }
  public E floor(E value) { return map.floorKey(value); }
  public E ceiling(E value) { return map.ceilingKey(value); }
  public E higher(E value) { return map.higherKey(value); }
  public E pollFirst() {
    Map.Entry<E, Object> entry = map.pollFirstEntry();
    return entry == null ? null : entry.getKey();
  }
  public E pollLast() {
    Map.Entry<E, Object> entry = map.pollLastEntry();
    return entry == null ? null : entry.getKey();
  }
  private TreeSet<E> copy(E low, boolean withLow, E high, boolean withHigh, boolean hasLow, boolean hasHigh) {
    TreeSet<E> result = new TreeSet<>(map.comparator());
    for (E item : this) {
      if ((!hasLow || map.compare(item, low) > (withLow ? -1 : 0))
          && (!hasHigh || map.compare(item, high) < (withHigh ? 1 : 0))) {
        result.add(item);
      }
    }
    return result;
  }
  public SortedSet<E> headSet(E high) { return copy(null, false, high, false, false, true); }
  public NavigableSet<E> headSet(E high, boolean withHigh) { return copy(null, false, high, withHigh, false, true); }
  public SortedSet<E> tailSet(E low) { return copy(low, true, null, false, true, false); }
  public NavigableSet<E> tailSet(E low, boolean withLow) { return copy(low, withLow, null, false, true, false); }
  public SortedSet<E> subSet(E low, E high) { return copy(low, true, high, false, true, true); }
  public NavigableSet<E> descendingSet() {
    TreeSet<E> result = new TreeSet<>(map.comparator() == null ? (Comparator<E>) (Object) Comparator.reverseOrder()
        : map.comparator().reversed());
    result.addAll(this);
    return result;
  }
  public Iterator<E> descendingIterator() { return descendingSet().iterator(); }
}

public interface Map<K, V> {
  int size();
  boolean isEmpty();
  V get(Object key);
  V put(K key, V value);
  V remove(Object key);
  boolean containsKey(Object key);
  boolean containsValue(Object value);
  void putAll(Map<? extends K, ? extends V> other);
  void clear();
  Set<K> keySet();
  Collection<V> values();
  Set<Map.Entry<K, V>> entrySet();

  default V getOrDefault(Object key, V fallback) {
    V value = get(key);
    return value != null || containsKey(key) ? value : fallback;
  }
  default void forEach(BiConsumer<? super K, ? super V> action) {
    for (Map.Entry<K, V> entry : entrySet()) {
      action.accept(entry.getKey(), entry.getValue());
    }
  }
  default void replaceAll(BiFunction<? super K, ? super V, ? extends V> function) {
    for (Map.Entry<K, V> entry : entrySet()) {
      entry.setValue(function.apply(entry.getKey(), entry.getValue()));
    }
  }
  default V putIfAbsent(K key, V value) {
    V old = get(key);
    if (old == null) {
      put(key, value);
    }
    return old;
  }
  default boolean remove(Object key, Object value) {
    if (!containsKey(key) || !Objects.equals(get(key), value)) {
      return false;
    }
    remove(key);
    return true;
  }
  default V replace(K key, V value) { return containsKey(key) ? put(key, value) : null; }
  default V computeIfAbsent(K key, Function<? super K, ? extends V> function) {
    V value = get(key);
    if (value == null) {
      value = function.apply(key);
      if (value != null) {
        put(key, value);
      }
    }
    return value;
  }
  default V computeIfPresent(K key, BiFunction<? super K, ? super V, ? extends V> function) {
    V old = get(key);
    return old == null ? null : store(key, function.apply(key, old));
  }
  default V compute(K key, BiFunction<? super K, ? super V, ? extends V> function) {
    return store(key, function.apply(key, get(key)));
  }
  default V merge(K key, V value, BiFunction<? super V, ? super V, ? extends V> function) {
    Objects.requireNonNull(value);
    V old = get(key);
    return store(key, old == null ? value : function.apply(old, value));
  }
  private V store(K key, V value) {
    if (value == null) {
      remove(key);
    } else {
      put(key, value);
    }
    return value;
  }

  interface Entry<K, V> {
    K getKey();
    V getValue();
    V setValue(V value);
    static <K extends Comparable<? super K>, V> Comparator<Map.Entry<K, V>> comparingByKey() {
      return (x, y) -> x.getKey().compareTo(y.getKey());
    }
    static <K, V extends Comparable<? super V>> Comparator<Map.Entry<K, V>> comparingByValue() {
      return (x, y) -> x.getValue().compareTo(y.getValue());
    }
    static <K, V> Comparator<Map.Entry<K, V>> comparingByKey(Comparator<? super K> comparator) {
      return (x, y) -> comparator.compare(x.getKey(), y.getKey());
    }
    static <K, V> Comparator<Map.Entry<K, V>> comparingByValue(Comparator<? super V> comparator) {
      return (x, y) -> comparator.compare(x.getValue(), y.getValue());
    }
  }

  static <K, V> Map.Entry<K, V> entry(K key, V value) {
    return new ImmutableEntry<>(Objects.requireNonNull(key), Objects.requireNonNull(value));
  }
  static <K, V> Map<K, V> ofEntries(Map.Entry<? extends K, ? extends V>... entries) {
    ImmutableMap<K, V> result = new ImmutableMap<>();
    for (Map.Entry<? extends K, ? extends V> entry : entries) {
      result.fill(entry.getKey(), entry.getValue());
    }
    return result;
  }
  static <K, V> Map<K, V> copyOf(Map<? extends K, ? extends V> other) {
    ImmutableMap<K, V> result = new ImmutableMap<>();
    for (Map.Entry<? extends K, ? extends V> entry : other.entrySet()) {
      result.fill(entry.getKey(), entry.getValue());
    }
    return result;
  }
  static <K, V> Map<K, V> of() { return new ImmutableMap<>(); }
  static <K, V> Map<K, V> of(K k1, V v1) { return new ImmutableMap<K, V>().fill(k1, v1); }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2) { return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2); }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2, K k3, V v3) {
    return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2).fill(k3, v3);
  }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2, K k3, V v3, K k4, V v4) {
    return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2).fill(k3, v3).fill(k4, v4);
  }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2, K k3, V v3, K k4, V v4, K k5, V v5) {
    return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2).fill(k3, v3).fill(k4, v4).fill(k5, v5);
  }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2, K k3, V v3, K k4, V v4, K k5, V v5, K k6, V v6) {
    return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2).fill(k3, v3).fill(k4, v4).fill(k5, v5).fill(k6, v6);
  }
  static <K, V> Map<K, V> of(K k1, V v1, K k2, V v2, K k3, V v3, K k4, V v4, K k5, V v5, K k6, V v6, K k7, V v7) {
    return new ImmutableMap<K, V>().fill(k1, v1).fill(k2, v2).fill(k3, v3).fill(k4, v4).fill(k5, v5).fill(k6, v6)
      .fill(k7, v7);
  }
}

public abstract class AbstractMap<K, V> implements Map<K, V> {
  public abstract Set<Map.Entry<K, V>> entrySet();
  public int size() { return entrySet().size(); }
  public boolean isEmpty() { return size() == 0; }
  public V put(K key, V value) { throw new UnsupportedOperationException(); }
  private Map.Entry<K, V> find(Object key) {
    for (Map.Entry<K, V> entry : entrySet()) {
      if (Objects.equals(key, entry.getKey())) {
        return entry;
      }
    }
    return null;
  }
  public V get(Object key) {
    Map.Entry<K, V> entry = find(key);
    return entry == null ? null : entry.getValue();
  }
  public boolean containsKey(Object key) { return find(key) != null; }
  public V remove(Object key) {
    V old = get(key);
    keySet().remove(key);
    return old;
  }
  public boolean containsValue(Object value) {
    for (Map.Entry<K, V> entry : entrySet()) {
      if (Objects.equals(value, entry.getValue())) {
        return true;
      }
    }
    return false;
  }
  public void putAll(Map<? extends K, ? extends V> other) {
    for (Map.Entry<? extends K, ? extends V> entry : other.entrySet()) {
      put(entry.getKey(), entry.getValue());
    }
  }
  public void clear() { entrySet().clear(); }
  public Set<K> keySet() {
    return new AbstractSet<K>() {
      public int size() { return AbstractMap.this.size(); }
      public boolean contains(Object key) { return containsKey(key); }
      public Iterator<K> iterator() {
        Iterator<Map.Entry<K, V>> entries = entrySet().iterator();
        return new Iterator<K>() {
          public boolean hasNext() { return entries.hasNext(); }
          public K next() { return entries.next().getKey(); }
          public void remove() { entries.remove(); }
        };
      }
    };
  }
  public Collection<V> values() {
    return new AbstractCollection<V>() {
      public int size() { return AbstractMap.this.size(); }
      public Iterator<V> iterator() {
        Iterator<Map.Entry<K, V>> entries = entrySet().iterator();
        return new Iterator<V>() {
          public boolean hasNext() { return entries.hasNext(); }
          public V next() { return entries.next().getValue(); }
          public void remove() { entries.remove(); }
        };
      }
    };
  }
  public String toString() {
    StringBuilder result = new StringBuilder("{");
    boolean isFirst = true;
    for (Map.Entry<K, V> entry : entrySet()) {
      if (!isFirst) {
        result.append(", ");
      }
      isFirst = false;
      K key = entry.getKey();
      V value = entry.getValue();
      result.append(key == this ? "(this Map)" : String.valueOf(key));
      result.append('=');
      result.append(value == this ? "(this Map)" : String.valueOf(value));
    }
    return result.append("}").toString();
  }
  public boolean equals(Object other) {
    if (this == other) {
      return true;
    }
    if (!(other instanceof Map<?, ?> map) || map.size() != size()) {
      return false;
    }
    for (Map.Entry<K, V> entry : entrySet()) {
      K key = entry.getKey();
      if (!map.containsKey(key) || !Objects.equals(entry.getValue(), map.get(key))) {
        return false;
      }
    }
    return true;
  }
  public int hashCode() {
    int result = 0;
    for (Map.Entry<K, V> entry : entrySet()) {
      result += entry.hashCode();
    }
    return result;
  }

  public static class SimpleEntry<K, V> implements Map.Entry<K, V> {
    private K key;
    V value;
    public SimpleEntry(K key, V value) {
      this.key = key;
      this.value = value;
    }
    public K getKey() { return key; }
    public V getValue() { return value; }
    public V setValue(V value) {
      V old = this.value;
      this.value = value;
      return old;
    }
    public String toString() { return key + "=" + value; }
    public boolean equals(Object other) {
      return other instanceof Map.Entry<?, ?> entry && Objects.equals(key, entry.getKey())
        && Objects.equals(value, entry.getValue());
    }
    public int hashCode() { return Objects.hashCode(key) ^ Objects.hashCode(value); }
  }
}

class ImmutableEntry<K, V> extends AbstractMap.SimpleEntry<K, V> {
  ImmutableEntry(K key, V value) { super(key, value); }
  public V setValue(V value) { throw new UnsupportedOperationException(); }
}

class ImmutableMap<K, V> extends AbstractMap<K, V> {
  private Map<K, V> items = new LinkedHashMap<>();

  ImmutableMap<K, V> fill(K key, V value) {
    if (items.put(Objects.requireNonNull(key), Objects.requireNonNull(value)) != null) {
      throw new IllegalArgumentException("duplicate key: " + key);
    }
    return this;
  }
  public int size() { return items.size(); }
  public V get(Object key) { return items.get(key); }
  public boolean containsKey(Object key) { return items.containsKey(key); }
  public V remove(Object key) { throw new UnsupportedOperationException(); }
  public void clear() { throw new UnsupportedOperationException(); }
  public Set<Map.Entry<K, V>> entrySet() { return new ImmutableSet<>(items.entrySet()); }
  public V computeIfAbsent(K key, Function<? super K, ? extends V> function) { throw new UnsupportedOperationException(); }
  public V merge(K key, V value, BiFunction<? super V, ? super V, ? extends V> function) {
    throw new UnsupportedOperationException();
  }
  public void replaceAll(BiFunction<? super K, ? super V, ? extends V> function) { throw new UnsupportedOperationException(); }
}

// Uses the same table sizes and hash values as the original, so that the order of the entries is the same
public class HashMap<K, V> extends AbstractMap<K, V> implements Cloneable {
  static class Node<K, V> extends AbstractMap.SimpleEntry<K, V> {
    int hash;
    Node<K, V> next;
    Node<K, V> before;
    Node<K, V> after;
    Node(int hash, K key, V value) {
      super(key, value);
      this.hash = hash;
    }
  }

  private Node<K, V>[] table;
  int size;
  int modCount;

  public HashMap() { table = (Node<K, V>[]) new Node[16]; }
  public HashMap(int capacity) {
    if (capacity < 0) {
      throw new IllegalArgumentException("Illegal initial capacity: " + capacity);
    }
    int length = 1;
    while (length < capacity) {
      length <<= 1;
    }
    table = (Node<K, V>[]) new Node[length];
  }
  public HashMap(int capacity, float loadFactor) { this(capacity); }
  public HashMap(Map<? extends K, ? extends V> other) {
    this((int) (other.size() / 0.75f) + 1);
    putAll(other);
  }

  private static int spread(Object key) {
    if (key == null) {
      return 0;
    }
    int hash = key.hashCode();
    return hash ^ hash >>> 16;
  }
  Node<K, V> findNode(Object key) {
    int hash = spread(key);
    Node<K, V> node = table[hash & (table.length - 1)];
    while (node != null) {
      if (node.hash == hash) {
        K known = node.getKey();
        if (known == key || key != null && key.equals(known)) {
          return node;
        }
      }
      node = node.next;
    }
    return null;
  }
  private void resize() {
    Node<K, V>[] old = table;
    Node<K, V>[] larger = (Node<K, V>[]) new Node[old.length * 2];
    Node<K, V>[] tails = (Node<K, V>[]) new Node[old.length * 2];
    for (Node<K, V> node : old) {
      while (node != null) {
        Node<K, V> next = node.next;
        node.next = null;
        int index = node.hash & (larger.length - 1);
        if (tails[index] == null) {
          larger[index] = node;
        } else {
          tails[index].next = node;
        }
        tails[index] = node;
        node = next;
      }
    }
    table = larger;
  }

  // For LinkedHashMap
  void afterInsert(Node<K, V> node) {}
  void afterAccess(Node<K, V> node) {}
  void afterRemove(Node<K, V> node) {}

  public int size() { return size; }
  public boolean isEmpty() { return size == 0; }
  public V get(Object key) {
    Node<K, V> node = findNode(key);
    if (node == null) {
      return null;
    }
    afterAccess(node);
    return node.value;
  }
  public boolean containsKey(Object key) { return findNode(key) != null; }
  public V getOrDefault(Object key, V fallback) {
    Node<K, V> node = findNode(key);
    if (node == null) {
      return fallback;
    }
    afterAccess(node);
    return node.value;
  }
  public V put(K key, V value) {
    Node<K, V> known = findNode(key);
    if (known != null) {
      V old = known.value;
      known.value = value;
      afterAccess(known);
      return old;
    }
    int hash = spread(key);
    Node<K, V> node = new Node<>(hash, key, value);
    int index = hash & (table.length - 1);
    Node<K, V> tail = table[index];
    if (tail == null) {
      table[index] = node;
    } else {
      while (tail.next != null) {
        tail = tail.next;
      }
      tail.next = node;
    }
    modCount++;
    size++;
    if (size > table.length * 3 / 4) {
      resize();
    }
    afterInsert(node);
    return null;
  }
  public V remove(Object key) {
    int hash = spread(key);
    int index = hash & (table.length - 1);
    Node<K, V> previous = null;
    Node<K, V> node = table[index];
    while (node != null) {
      if (node.hash == hash && Objects.equals(key, node.getKey())) {
        if (previous == null) {
          table[index] = node.next;
        } else {
          previous.next = node.next;
        }
        modCount++;
        size--;
        afterRemove(node);
        return node.value;
      }
      previous = node;
      node = node.next;
    }
    return null;
  }
  public void clear() {
    modCount++;
    size = 0;
    table = (Node<K, V>[]) new Node[table.length];
  }
  public Object clone() { return new HashMap<>(this); }

  Iterator<Map.Entry<K, V>> entries() { return new TableCursor(); }

  public Set<Map.Entry<K, V>> entrySet() {
    return new AbstractSet<Map.Entry<K, V>>() {
      public int size() { return size; }
      public Iterator<Map.Entry<K, V>> iterator() { return entries(); }
      public void clear() { HashMap.this.clear(); }
    };
  }
  public Set<K> keySet() {
    return new AbstractSet<K>() {
      public int size() { return size; }
      public boolean contains(Object key) { return containsKey(key); }
      public boolean remove(Object key) {
        int before = size;
        HashMap.this.remove(key);
        return size < before;
      }
      public void clear() { HashMap.this.clear(); }
      public Iterator<K> iterator() {
        Iterator<Map.Entry<K, V>> entries = entries();
        return new Iterator<K>() {
          public boolean hasNext() { return entries.hasNext(); }
          public K next() { return entries.next().getKey(); }
          public void remove() { entries.remove(); }
        };
      }
    };
  }

  private class TableCursor implements Iterator<Map.Entry<K, V>> {
    private int index;
    private Node<K, V> node;
    private Node<K, V> returned;
    private int expected = modCount;

    TableCursor() { advance(); }
    private void advance() {
      while (node == null && index < table.length) {
        node = table[index++];
      }
    }
    public boolean hasNext() { return node != null; }
    public Map.Entry<K, V> next() {
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      if (node == null) {
        throw new NoSuchElementException();
      }
      returned = node;
      node = node.next;
      advance();
      return returned;
    }
    public void remove() {
      if (returned == null) {
        throw new IllegalStateException();
      }
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      HashMap.this.remove(returned.getKey());
      returned = null;
      expected = modCount;
    }
  }
}

public class LinkedHashMap<K, V> extends HashMap<K, V> {
  private HashMap.Node<K, V> first;
  private HashMap.Node<K, V> last;
  private boolean isAccessOrder;

  public LinkedHashMap() {}
  public LinkedHashMap(int capacity) { super(capacity); }
  public LinkedHashMap(int capacity, float loadFactor) { super(capacity); }
  public LinkedHashMap(int capacity, float loadFactor, boolean isAccessOrder) {
    super(capacity);
    this.isAccessOrder = isAccessOrder;
  }
  public LinkedHashMap(Map<? extends K, ? extends V> other) { putAll(other); }

  protected boolean removeEldestEntry(Map.Entry<K, V> eldest) { return false; }

  private void append(HashMap.Node<K, V> node) {
    node.before = last;
    node.after = null;
    if (last == null) {
      first = node;
    } else {
      last.after = node;
    }
    last = node;
  }
  void afterInsert(HashMap.Node<K, V> node) {
    append(node);
    if (removeEldestEntry(first)) {
      remove(first.getKey());
    }
  }
  void afterRemove(HashMap.Node<K, V> node) {
    if (node.before == null) {
      first = node.after;
    } else {
      node.before.after = node.after;
    }
    if (node.after == null) {
      last = node.before;
    } else {
      node.after.before = node.before;
    }
  }
  void afterAccess(HashMap.Node<K, V> node) {
    if (isAccessOrder && node != last) {
      afterRemove(node);
      append(node);
      modCount++;
    }
  }
  public void clear() {
    super.clear();
    first = null;
    last = null;
  }
  public Object clone() { return new LinkedHashMap<>(this); }
  public Map.Entry<K, V> firstEntry() { return first; }
  public Map.Entry<K, V> lastEntry() { return last; }

  Iterator<Map.Entry<K, V>> entries() {
    return new Iterator<Map.Entry<K, V>>() {
      private HashMap.Node<K, V> node = first;
      private HashMap.Node<K, V> returned;
      private int expected = modCount;

      public boolean hasNext() { return node != null; }
      public Map.Entry<K, V> next() {
        if (modCount != expected) {
          throw new ConcurrentModificationException();
        }
        if (node == null) {
          throw new NoSuchElementException();
        }
        returned = node;
        node = node.after;
        return returned;
      }
      public void remove() {
        if (returned == null) {
          throw new IllegalStateException();
        }
        LinkedHashMap.this.remove(returned.getKey());
        returned = null;
        expected = modCount;
      }
    };
  }
}

public class Hashtable<K, V> extends HashMap<K, V> {
  public Hashtable() {}
}

public interface SortedMap<K, V> extends Map<K, V> {
  K firstKey();
  K lastKey();
}

public interface NavigableMap<K, V> extends SortedMap<K, V> {
  Map.Entry<K, V> firstEntry();
  Map.Entry<K, V> lastEntry();
  Map.Entry<K, V> floorEntry(K key);
  Map.Entry<K, V> lowerEntry(K key);
  Map.Entry<K, V> ceilingEntry(K key);
  Map.Entry<K, V> higherEntry(K key);
  K floorKey(K key);
  K lowerKey(K key);
  K ceilingKey(K key);
  K higherKey(K key);
  Map.Entry<K, V> pollFirstEntry();
  Map.Entry<K, V> pollLastEntry();
}

// Balanced by AA rotations: every node has a level, and red links only go to the right
public class TreeMap<K, V> extends AbstractMap<K, V> implements NavigableMap<K, V> {
  private static class Node<K, V> extends AbstractMap.SimpleEntry<K, V> {
    Node<K, V> left;
    Node<K, V> right;
    int level = 1;
    Node(K key, V value) { super(key, value); }
  }

  private Node<K, V> root;
  private int size;
  private int modCount;
  private Comparator<? super K> comparator;
  private Node<K, V> removed;

  public TreeMap() {}
  public TreeMap(Comparator<? super K> comparator) { this.comparator = comparator; }
  public TreeMap(Map<? extends K, ? extends V> other) { putAll(other); }

  public Comparator<? super K> comparator() { return comparator; }
  int compare(Object x, Object y) {
    return comparator == null ? ((Comparable<Object>) x).compareTo(y) : comparator.compare((K) x, (K) y);
  }

  private static <K, V> Node<K, V> skew(Node<K, V> node) {
    Node<K, V> left = node.left;
    if (left != null && left.level == node.level) {
      node.left = left.right;
      left.right = node;
      return left;
    }
    return node;
  }
  private static <K, V> Node<K, V> split(Node<K, V> node) {
    Node<K, V> right = node.right;
    if (right != null && right.right != null && right.right.level == node.level) {
      node.right = right.left;
      right.left = node;
      right.level++;
      return right;
    }
    return node;
  }
  private Node<K, V> insert(Node<K, V> node, K key, V value) {
    if (node == null) {
      return new Node<>(key, value);
    }
    if (compare(key, node.getKey()) < 0) {
      node.left = insert(node.left, key, value);
    } else {
      node.right = insert(node.right, key, value);
    }
    return split(skew(node));
  }
  private Node<K, V> delete(Node<K, V> node, Object key) {
    int order = compare(key, node.getKey());
    if (order < 0) {
      node.left = delete(node.left, key);
    } else if (order > 0) {
      node.right = delete(node.right, key);
    } else {
      removed = node;
      if (node.left == null) {
        return node.right;
      }
      if (node.right == null) {
        return node.left;
      }
      // The next node takes the place, iterators keep working because entries are not changed
      Node<K, V> next = node.right;
      while (next.left != null) {
        next = next.left;
      }
      Node<K, V> target = node;
      Node<K, V> right = delete(node.right, next.getKey());
      removed = target;
      next.left = node.left;
      next.right = right;
      next.level = node.level;
      node = next;
    }
    int level = Math.min(node.left == null ? 0 : node.left.level, node.right == null ? 0 : node.right.level) + 1;
    if (level < node.level) {
      node.level = level;
      if (node.right != null && level < node.right.level) {
        node.right.level = level;
      }
    }
    node = skew(node);
    if (node.right != null) {
      node.right = skew(node.right);
      if (node.right.right != null) {
        node.right.right = skew(node.right.right);
      }
    }
    node = split(node);
    if (node.right != null) {
      node.right = split(node.right);
    }
    return node;
  }
  private Node<K, V> find(Object key) {
    if (key == null && comparator == null) {
      throw new NullPointerException();
    }
    Node<K, V> node = root;
    while (node != null) {
      int order = compare(key, node.getKey());
      if (order == 0) {
        return node;
      }
      node = order < 0 ? node.left : node.right;
    }
    return null;
  }
  // The nearest entry in one direction
  private Node<K, V> nearest(K key, boolean isLower, boolean withEqual) {
    Node<K, V> node = root;
    Node<K, V> best = null;
    while (node != null) {
      int order = compare(node.getKey(), key);
      if (order == 0 && withEqual) {
        return node;
      }
      if (isLower ? order < 0 : order > 0) {
        best = node;
        node = isLower ? node.right : node.left;
      } else {
        node = isLower ? node.left : node.right;
      }
    }
    return best;
  }

  public int size() { return size; }
  public V get(Object key) {
    Node<K, V> node = find(key);
    return node == null ? null : node.getValue();
  }
  public boolean containsKey(Object key) { return find(key) != null; }
  public V put(K key, V value) {
    if (root == null) {
      compare(key, key);
    }
    Node<K, V> node = find(key);
    if (node != null) {
      return node.setValue(value);
    }
    root = insert(root, key, value);
    size++;
    modCount++;
    return null;
  }
  public V remove(Object key) {
    Node<K, V> node = find(key);
    if (node == null) {
      return null;
    }
    root = delete(root, key);
    removed = null;
    size--;
    modCount++;
    return node.getValue();
  }
  public void clear() {
    root = null;
    size = 0;
    modCount++;
  }

  public Map.Entry<K, V> firstEntry() {
    Node<K, V> node = root;
    while (node != null && node.left != null) {
      node = node.left;
    }
    return node;
  }
  public Map.Entry<K, V> lastEntry() {
    Node<K, V> node = root;
    while (node != null && node.right != null) {
      node = node.right;
    }
    return node;
  }
  private K keyOf(Map.Entry<K, V> entry) { return entry == null ? null : entry.getKey(); }
  private K requiredKey(Map.Entry<K, V> entry) {
    if (entry == null) {
      throw new NoSuchElementException();
    }
    return entry.getKey();
  }
  public K firstKey() { return requiredKey(firstEntry()); }
  public K lastKey() { return requiredKey(lastEntry()); }
  public Map.Entry<K, V> floorEntry(K key) { return nearest(key, true, true); }
  public Map.Entry<K, V> lowerEntry(K key) { return nearest(key, true, false); }
  public Map.Entry<K, V> ceilingEntry(K key) { return nearest(key, false, true); }
  public Map.Entry<K, V> higherEntry(K key) { return nearest(key, false, false); }
  public K floorKey(K key) { return keyOf(floorEntry(key)); }
  public K lowerKey(K key) { return keyOf(lowerEntry(key)); }
  public K ceilingKey(K key) { return keyOf(ceilingEntry(key)); }
  public K higherKey(K key) { return keyOf(higherEntry(key)); }
  public Map.Entry<K, V> pollFirstEntry() {
    Map.Entry<K, V> entry = firstEntry();
    if (entry != null) {
      remove(entry.getKey());
    }
    return entry;
  }
  public Map.Entry<K, V> pollLastEntry() {
    Map.Entry<K, V> entry = lastEntry();
    if (entry != null) {
      remove(entry.getKey());
    }
    return entry;
  }
  private TreeMap<K, V> copy(K low, boolean withLow, K high, boolean withHigh, boolean hasLow, boolean hasHigh) {
    TreeMap<K, V> result = new TreeMap<>(comparator);
    for (Map.Entry<K, V> entry : entrySet()) {
      K key = entry.getKey();
      if ((!hasLow || compare(key, low) > (withLow ? -1 : 0)) && (!hasHigh || compare(key, high) < (withHigh ? 1 : 0))) {
        result.put(key, entry.getValue());
      }
    }
    return result;
  }
  public SortedMap<K, V> headMap(K high) { return copy(null, false, high, false, false, true); }
  public NavigableMap<K, V> headMap(K high, boolean withHigh) { return copy(null, false, high, withHigh, false, true); }
  public SortedMap<K, V> tailMap(K low) { return copy(low, true, null, false, true, false); }
  public NavigableMap<K, V> tailMap(K low, boolean withLow) { return copy(low, withLow, null, false, true, false); }
  public SortedMap<K, V> subMap(K low, K high) { return copy(low, true, high, false, true, true); }
  public NavigableMap<K, V> descendingMap() {
    TreeMap<K, V> result = new TreeMap<>(comparator == null ? (Comparator<K>) (Object) Comparator.reverseOrder()
        : comparator.reversed());
    result.putAll(this);
    return result;
  }
  public Set<K> descendingKeySet() { return descendingMap().keySet(); }

  public Set<Map.Entry<K, V>> entrySet() {
    return new AbstractSet<Map.Entry<K, V>>() {
      public int size() { return size; }
      public void clear() { TreeMap.this.clear(); }
      public Iterator<Map.Entry<K, V>> iterator() { return new TreeCursor(); }
    };
  }

  private class TreeCursor implements Iterator<Map.Entry<K, V>> {
    private ArrayDeque<Node<K, V>> path = new ArrayDeque<>();
    private Node<K, V> returned;
    private int expected = modCount;

    TreeCursor() { descend(root); }
    private void descend(Node<K, V> node) {
      while (node != null) {
        path.push(node);
        node = node.left;
      }
    }
    public boolean hasNext() { return !path.isEmpty(); }
    public Map.Entry<K, V> next() {
      if (modCount != expected) {
        throw new ConcurrentModificationException();
      }
      returned = path.pop();
      descend(returned.right);
      return returned;
    }
    public void remove() {
      if (returned == null) {
        throw new IllegalStateException();
      }
      K key = returned.getKey();
      TreeMap.this.remove(key);
      returned = null;
      expected = modCount;
      // The rotations have changed the path to the next node
      path.clear();
      Node<K, V> node = root;
      while (node != null) {
        if (compare(node.getKey(), key) > 0) {
          path.push(node);
          node = node.left;
        } else {
          node = node.right;
        }
      }
    }
  }
}

public class EnumMap<K, V> extends TreeMap<K, V> {
  public EnumMap(Class<K> type) {}
  public EnumMap(Map<K, ? extends V> other) { super(other); }
}

public interface Comparator<T> {
  int compare(T first, T second);
  boolean equals(Object other);
  default Comparator<T> reversed() { return (x, y) -> compare(y, x); }
  default Comparator<T> thenComparing(Comparator<? super T> other) {
    return (x, y) -> {
      int result = compare(x, y);
      return result != 0 ? result : other.compare(x, y);
    };
  }
  default <U extends Comparable<? super U>> Comparator<T> thenComparing(Function<? super T, ? extends U> key) {
    return thenComparing((x, y) -> key.apply(x).compareTo(key.apply(y)));
  }
  default <U> Comparator<T> thenComparing(Function<? super T, ? extends U> key, Comparator<? super U> comparator) {
    return thenComparing((x, y) -> comparator.compare(key.apply(x), key.apply(y)));
  }
  default Comparator<T> thenComparingInt(ToIntFunction<? super T> key) {
    return thenComparing((x, y) -> Integer.compare(key.applyAsInt(x), key.applyAsInt(y)));
  }
  default Comparator<T> thenComparingLong(ToLongFunction<? super T> key) {
    return thenComparing((x, y) -> Long.compare(key.applyAsLong(x), key.applyAsLong(y)));
  }
  default Comparator<T> thenComparingDouble(ToDoubleFunction<? super T> key) {
    return thenComparing((x, y) -> Double.compare(key.applyAsDouble(x), key.applyAsDouble(y)));
  }
  static <T, U extends Comparable<? super U>> Comparator<T> comparing(Function<? super T, ? extends U> key) {
    return (x, y) -> key.apply(x).compareTo(key.apply(y));
  }
  static <T, U> Comparator<T> comparing(Function<? super T, ? extends U> key, Comparator<? super U> comparator) {
    return (x, y) -> comparator.compare(key.apply(x), key.apply(y));
  }
  static <T> Comparator<T> comparingInt(ToIntFunction<? super T> key) {
    return (x, y) -> Integer.compare(key.applyAsInt(x), key.applyAsInt(y));
  }
  static <T> Comparator<T> comparingLong(ToLongFunction<? super T> key) {
    return (x, y) -> Long.compare(key.applyAsLong(x), key.applyAsLong(y));
  }
  static <T> Comparator<T> comparingDouble(ToDoubleFunction<? super T> key) {
    return (x, y) -> Double.compare(key.applyAsDouble(x), key.applyAsDouble(y));
  }
  static <T extends Comparable<? super T>> Comparator<T> naturalOrder() { return (x, y) -> x.compareTo(y); }
  static <T extends Comparable<? super T>> Comparator<T> reverseOrder() { return (x, y) -> y.compareTo(x); }
  static <T> Comparator<T> nullsFirst(Comparator<? super T> comparator) {
    return (x, y) -> x == null ? (y == null ? 0 : -1) : y == null ? 1 : comparator.compare(x, y);
  }
  static <T> Comparator<T> nullsLast(Comparator<? super T> comparator) {
    return (x, y) -> x == null ? (y == null ? 0 : 1) : y == null ? -1 : comparator.compare(x, y);
  }
}

public final class Objects {
  private Objects() {}
  public static boolean equals(Object x, Object y) { return x == y || x != null && x.equals(y); }
  public static int hashCode(Object object) { return object == null ? 0 : object.hashCode(); }
  public static int hash(Object... values) { return Arrays.hashCode(values); }
  public static String toString(Object object) { return String.valueOf(object); }
  public static String toString(Object object, String fallback) { return object == null ? fallback : object.toString(); }
  public static boolean isNull(Object object) { return object == null; }
  public static boolean nonNull(Object object) { return object != null; }
  public static <T> T requireNonNull(T object) {
    if (object == null) {
      throw new NullPointerException();
    }
    return object;
  }
  public static <T> T requireNonNull(T object, String message) {
    if (object == null) {
      throw new NullPointerException(message);
    }
    return object;
  }
  public static <T> T requireNonNullElse(T object, T fallback) { return object != null ? object : requireNonNull(fallback); }
  public static int checkIndex(int index, int length) {
    if (index < 0 || index >= length) {
      throw new IndexOutOfBoundsException("Index " + index + " out of bounds for length " + length);
    }
    return index;
  }
}

public final class Arrays {
  private Arrays() {}

  private static native Object copyRange(Object array, int start, int end);
  private static native void sortRange(Object array, int start, int end);
  private static native void fillRange(Object array, int start, int end, Object value);
  private static native boolean equalElements(Object x, Object y);

  private static void checkRange(int length, int start, int end) {
    if (start > end) {
      throw new IllegalArgumentException("fromIndex(" + start + ") > toIndex(" + end + ")");
    }
    if (start < 0) {
      throw new ArrayIndexOutOfBoundsException(start);
    }
    if (end > length) {
      throw new ArrayIndexOutOfBoundsException(end);
    }
  }

  public static <T> T[] copyOf(T[] array, int length) { return (T[]) copyRange(array, 0, length); }
  public static boolean[] copyOf(boolean[] array, int length) { return (boolean[]) copyRange(array, 0, length); }
  public static byte[] copyOf(byte[] array, int length) { return (byte[]) copyRange(array, 0, length); }
  public static char[] copyOf(char[] array, int length) { return (char[]) copyRange(array, 0, length); }
  public static int[] copyOf(int[] array, int length) { return (int[]) copyRange(array, 0, length); }
  public static long[] copyOf(long[] array, int length) { return (long[]) copyRange(array, 0, length); }
  public static double[] copyOf(double[] array, int length) { return (double[]) copyRange(array, 0, length); }
  public static <T> T[] copyOfRange(T[] array, int start, int end) { return (T[]) copyRange(array, start, end); }
  public static boolean[] copyOfRange(boolean[] array, int start, int end) { return (boolean[]) copyRange(array, start, end); }
  public static byte[] copyOfRange(byte[] array, int start, int end) { return (byte[]) copyRange(array, start, end); }
  public static char[] copyOfRange(char[] array, int start, int end) { return (char[]) copyRange(array, start, end); }
  public static int[] copyOfRange(int[] array, int start, int end) { return (int[]) copyRange(array, start, end); }
  public static long[] copyOfRange(long[] array, int start, int end) { return (long[]) copyRange(array, start, end); }
  public static double[] copyOfRange(double[] array, int start, int end) { return (double[]) copyRange(array, start, end); }

  public static void fill(Object[] array, Object value) { fillRange(array, 0, array.length, value); }
  public static void fill(boolean[] array, boolean value) { fillRange(array, 0, array.length, value); }
  public static void fill(byte[] array, byte value) { fillRange(array, 0, array.length, value); }
  public static void fill(char[] array, char value) { fillRange(array, 0, array.length, value); }
  public static void fill(int[] array, int value) { fillRange(array, 0, array.length, value); }
  public static void fill(long[] array, long value) { fillRange(array, 0, array.length, value); }
  public static void fill(double[] array, double value) { fillRange(array, 0, array.length, value); }
  public static void fill(int[] array, int start, int end, int value) {
    checkRange(array.length, start, end);
    fillRange(array, start, end, value);
  }
  public static void fill(char[] array, int start, int end, char value) {
    checkRange(array.length, start, end);
    fillRange(array, start, end, value);
  }

  public static void sort(byte[] array) { sortRange(array, 0, array.length); }
  public static void sort(char[] array) { sortRange(array, 0, array.length); }
  public static void sort(short[] array) { sortRange(array, 0, array.length); }
  public static void sort(int[] array) { sortRange(array, 0, array.length); }
  public static void sort(long[] array) { sortRange(array, 0, array.length); }
  public static void sort(float[] array) { sortRange(array, 0, array.length); }
  public static void sort(double[] array) { sortRange(array, 0, array.length); }
  public static void sort(int[] array, int start, int end) {
    checkRange(array.length, start, end);
    sortRange(array, start, end);
  }
  public static void sort(Object[] array) { sort(array, 0, array.length, null); }
  public static <T> void sort(T[] array, Comparator<? super T> comparator) { sort(array, 0, array.length, comparator); }
  public static <T> void sort(T[] array, int start, int end, Comparator<? super T> comparator) {
    checkRange(array.length, start, end);
    if (end - start < 2) {
      return;
    }
    Comparator<Object> order = comparator == null
      ? (x, y) -> ((Comparable<Object>) x).compareTo(y) : (Comparator<Object>) (Object) comparator;
    Object[] target = array;
    // Short runs are sorted by insertion, then merged from the bottom up
    int run = 8;
    for (int low = start; low < end; low += run) {
      int high = Math.min(low + run, end);
      for (int i = low + 1; i < high; i++) {
        Object value = target[i];
        int position = i - 1;
        while (position >= low && order.compare(target[position], value) > 0) {
          target[position + 1] = target[position];
          position--;
        }
        target[position + 1] = value;
      }
    }
    Object[] buffer = end - start > run ? new Object[end - start] : null;
    for (int width = run; width < end - start; width *= 2) {
      for (int low = start; low + width < end; low += 2 * width) {
        int middle = low + width;
        int high = Math.min(middle + width, end);
        if (order.compare(target[middle - 1], target[middle]) <= 0) {
          continue;
        }
        int count = middle - low;
        System.arraycopy(target, low, buffer, 0, count);
        int left = 0;
        int right = middle;
        int position = low;
        while (left < count && right < high) {
          target[position++] = order.compare(buffer[left], target[right]) <= 0 ? buffer[left++] : target[right++];
        }
        System.arraycopy(buffer, left, target, position, count - left);
      }
    }
  }

  public static int binarySearch(int[] array, int value) {
    int low = 0;
    int high = array.length - 1;
    while (low <= high) {
      int middle = (low + high) >>> 1;
      if (array[middle] < value) {
        low = middle + 1;
      } else if (array[middle] > value) {
        high = middle - 1;
      } else {
        return middle;
      }
    }
    return -low - 1;
  }
  public static int binarySearch(Object[] array, Object value) {
    return Collections.search(Arrays.asList(array), value, null);
  }

  public static boolean equals(Object[] x, Object[] y) {
    if (x == y) {
      return true;
    }
    if (x == null || y == null || x.length != y.length) {
      return false;
    }
    for (int i = 0; i < x.length; i++) {
      if (!Objects.equals(x[i], y[i])) {
        return false;
      }
    }
    return true;
  }
  public static boolean equals(boolean[] x, boolean[] y) { return equalElements(x, y); }
  public static boolean equals(byte[] x, byte[] y) { return equalElements(x, y); }
  public static boolean equals(char[] x, char[] y) { return equalElements(x, y); }
  public static boolean equals(int[] x, int[] y) { return equalElements(x, y); }
  public static boolean equals(long[] x, long[] y) { return equalElements(x, y); }
  public static boolean equals(double[] x, double[] y) { return equalElements(x, y); }
  private static boolean deepEqual(Object x, Object y) {
    return x instanceof Object[] left && y instanceof Object[] right ? deepEquals(left, right)
      : Objects.equals(x, y) || equalElements(x, y);
  }
  public static boolean deepEquals(Object[] x, Object[] y) {
    if (x == y) {
      return true;
    }
    if (x == null || y == null || x.length != y.length) {
      return false;
    }
    for (int i = 0; i < x.length; i++) {
      if (!deepEqual(x[i], y[i])) {
        return false;
      }
    }
    return true;
  }

  public static int hashCode(Object[] array) {
    if (array == null) {
      return 0;
    }
    int result = 1;
    for (Object item : array) {
      result = 31 * result + (item == null ? 0 : item.hashCode());
    }
    return result;
  }
  public static int hashCode(int[] array) {
    if (array == null) {
      return 0;
    }
    int result = 1;
    for (int item : array) {
      result = 31 * result + item;
    }
    return result;
  }
  public static int hashCode(char[] array) {
    if (array == null) {
      return 0;
    }
    int result = 1;
    for (char item : array) {
      result = 31 * result + item;
    }
    return result;
  }

  // Texts of primitive arrays, null for other objects
  private static native String primitiveText(Object array);
  private static String text(Object array) { return array == null ? "null" : primitiveText(array); }
  public static String toString(boolean[] array) { return text(array); }
  public static String toString(byte[] array) { return text(array); }
  public static String toString(short[] array) { return text(array); }
  public static String toString(char[] array) { return text(array); }
  public static String toString(int[] array) { return text(array); }
  public static String toString(long[] array) { return text(array); }
  public static String toString(float[] array) { return text(array); }
  public static String toString(double[] array) { return text(array); }
  public static String toString(Object[] array) { return array == null ? "null" : asList(array).toString(); }
  public static String deepToString(Object[] array) {
    if (array == null) {
      return "null";
    }
    StringBuilder result = new StringBuilder("[");
    for (int i = 0; i < array.length; i++) {
      if (i > 0) {
        result.append(", ");
      }
      Object item = array[i];
      if (item instanceof Object[] nested) {
        result.append(nested == array ? "[...]" : deepToString(nested));
      } else {
        String text = item == null ? null : primitiveText(item);
        result.append(text == null ? String.valueOf(item) : text);
      }
    }
    return result.append("]").toString();
  }

  public static <T> List<T> asList(T... values) { return new ArrayView<>(values); }
  public static <T> Stream<T> stream(T[] array) { return new Stream<>(asList(array).iterator()); }
  public static IntStream stream(int[] array) { return IntStream.of(array); }
  public static LongStream stream(long[] array) { return LongStream.of(array); }
  public static DoubleStream stream(double[] array) { return DoubleStream.of(array); }
  public static <T> void setAll(T[] array, IntFunction<? extends T> generator) {
    for (int i = 0; i < array.length; i++) {
      array[i] = generator.apply(i);
    }
  }
  public static void setAll(int[] array, IntUnaryOperator generator) {
    for (int i = 0; i < array.length; i++) {
      array[i] = generator.applyAsInt(i);
    }
  }
}

public final class Collections {
  private Collections() {}

  public static <T extends Comparable<? super T>> void sort(List<T> list) { list.sort(null); }
  public static <T> void sort(List<T> list, Comparator<? super T> comparator) { list.sort(comparator); }
  public static void reverse(List<?> list) {
    List<Object> items = (List<Object>) (Object) list;
    for (int i = 0, j = items.size() - 1; i < j; i++, j--) {
      Object item = items.get(i);
      items.set(i, items.get(j));
      items.set(j, item);
    }
  }
  public static void swap(List<?> list, int i, int j) {
    List<Object> items = (List<Object>) (Object) list;
    items.set(i, items.set(j, items.get(i)));
  }
  public static void shuffle(List<?> list) { shuffle(list, new Random()); }
  public static void shuffle(List<?> list, Random random) {
    for (int i = list.size(); i > 1; i--) {
      swap(list, i - 1, random.nextInt(i));
    }
  }
  public static <T extends Comparable<? super T>> T max(Collection<? extends T> items) {
    Iterator<? extends T> iterator = items.iterator();
    T best = iterator.next();
    while (iterator.hasNext()) {
      T item = iterator.next();
      if (item.compareTo(best) > 0) {
        best = item;
      }
    }
    return best;
  }
  public static <T> T max(Collection<? extends T> items, Comparator<? super T> comparator) {
    Iterator<? extends T> iterator = items.iterator();
    T best = iterator.next();
    while (iterator.hasNext()) {
      T item = iterator.next();
      if (comparator.compare(item, best) > 0) {
        best = item;
      }
    }
    return best;
  }
  public static <T extends Comparable<? super T>> T min(Collection<? extends T> items) {
    Iterator<? extends T> iterator = items.iterator();
    T best = iterator.next();
    while (iterator.hasNext()) {
      T item = iterator.next();
      if (item.compareTo(best) < 0) {
        best = item;
      }
    }
    return best;
  }
  public static <T> T min(Collection<? extends T> items, Comparator<? super T> comparator) {
    return max(items, comparator.reversed());
  }
  public static int frequency(Collection<?> items, Object value) {
    int count = 0;
    for (Object item : items) {
      if (Objects.equals(value, item)) {
        count++;
      }
    }
    return count;
  }
  public static <T> boolean addAll(Collection<? super T> target, T... values) {
    boolean isChanged = false;
    for (T value : values) {
      isChanged |= target.add(value);
    }
    return isChanged;
  }
  public static <T> void fill(List<? super T> list, T value) {
    for (int i = 0; i < list.size(); i++) {
      list.set(i, value);
    }
  }
  static int search(List<?> list, Object value, Comparator<Object> comparator) {
    int low = 0;
    int high = list.size() - 1;
    while (low <= high) {
      int middle = (low + high) >>> 1;
      Object item = list.get(middle);
      int order = comparator == null ? ((Comparable<Object>) item).compareTo(value) : comparator.compare(item, value);
      if (order < 0) {
        low = middle + 1;
      } else if (order > 0) {
        high = middle - 1;
      } else {
        return middle;
      }
    }
    return -low - 1;
  }
  public static <T> int binarySearch(List<? extends Comparable<? super T>> list, T value) { return search(list, value, null); }
  public static <T> int binarySearch(List<? extends T> list, T value, Comparator<? super T> comparator) {
    return search(list, value, (Comparator<Object>) (Object) comparator);
  }
  public static <T> List<T> nCopies(int count, T value) {
    if (count < 0) {
      throw new IllegalArgumentException("List length = " + count);
    }
    Object[] items = new Object[count];
    Arrays.fill(items, value);
    return new ImmutableList<>((T[]) items);
  }
  public static <T> Comparator<T> reverseOrder() { return (x, y) -> ((Comparable<Object>) y).compareTo(x); }
  public static <T> Comparator<T> reverseOrder(Comparator<T> comparator) { return comparator.reversed(); }
  public static <T> List<T> emptyList() { return new ImmutableList<>((T[]) new Object[0]); }
  public static <T> Set<T> emptySet() { return new ImmutableSet<>(new ArrayList<>()); }
  public static <K, V> Map<K, V> emptyMap() { return new ImmutableMap<>(); }
  public static <T> List<T> singletonList(T value) { return nCopies(1, value); }
  public static <T> Set<T> singleton(T value) { return new ImmutableSet<>(nCopies(1, value)); }
  public static <K, V> Map<K, V> singletonMap(K key, V value) { return Map.of(key, value); }

  public static <T> List<T> unmodifiableList(List<? extends T> list) {
    return new AbstractList<T>() {
      public int size() { return list.size(); }
      public T get(int index) { return list.get(index); }
      public boolean remove(Object value) { throw new UnsupportedOperationException(); }
      public boolean removeIf(Predicate<? super T> filter) { throw new UnsupportedOperationException(); }
      public void clear() { throw new UnsupportedOperationException(); }
      public void sort(Comparator<? super T> comparator) { throw new UnsupportedOperationException(); }
    };
  }
  public static <T> Set<T> unmodifiableSet(Set<? extends T> set) { return new ImmutableSet<>((Set<T>) (Object) set); }
  public static <T> Collection<T> unmodifiableCollection(Collection<? extends T> items) {
    return new ImmutableSet<>((Collection<T>) (Object) items);
  }
  public static <K, V> Map<K, V> unmodifiableMap(Map<? extends K, ? extends V> map) {
    Map<K, V> items = (Map<K, V>) (Object) map;
    return new AbstractMap<K, V>() {
      public int size() { return items.size(); }
      public V get(Object key) { return items.get(key); }
      public boolean containsKey(Object key) { return items.containsKey(key); }
      public V remove(Object key) { throw new UnsupportedOperationException(); }
      public void clear() { throw new UnsupportedOperationException(); }
      public Set<Map.Entry<K, V>> entrySet() { return new ImmutableSet<>(items.entrySet()); }
    };
  }
  public static <T> List<T> synchronizedList(List<T> list) { return list; }
  public static <K, V> Map<K, V> synchronizedMap(Map<K, V> map) { return map; }
}

public final class Optional<T> {
  private T value;

  private Optional(T value) { this.value = value; }
  public static <T> Optional<T> of(T value) { return new Optional<>(Objects.requireNonNull(value)); }
  public static <T> Optional<T> ofNullable(T value) { return new Optional<>(value); }
  public static <T> Optional<T> empty() { return new Optional<>(null); }
  public boolean isPresent() { return value != null; }
  public boolean isEmpty() { return value == null; }
  public T get() {
    if (value == null) {
      throw new NoSuchElementException("No value present");
    }
    return value;
  }
  public T orElseThrow() { return get(); }
  public <X extends Throwable> T orElseThrow(Supplier<? extends X> supplier) throws X {
    if (value == null) {
      throw supplier.get();
    }
    return value;
  }
  public T orElse(T other) { return value != null ? value : other; }
  public T orElseGet(Supplier<? extends T> supplier) { return value != null ? value : supplier.get(); }
  public void ifPresent(Consumer<? super T> action) {
    if (value != null) {
      action.accept(value);
    }
  }
  public void ifPresentOrElse(Consumer<? super T> action, Runnable otherwise) {
    if (value != null) {
      action.accept(value);
    } else {
      otherwise.run();
    }
  }
  public Optional<T> filter(Predicate<? super T> filter) { return value == null || filter.test(value) ? this : empty(); }
  public <U> Optional<U> map(Function<? super T, ? extends U> function) {
    return value == null ? new Optional<U>(null) : new Optional<U>(function.apply(value));
  }
  public <U> Optional<U> flatMap(Function<? super T, ? extends Optional<? extends U>> function) {
    return value == null ? new Optional<U>(null) : (Optional<U>) (Object) function.apply(value);
  }
  public Optional<T> or(Supplier<? extends Optional<? extends T>> supplier) {
    return value != null ? this : (Optional<T>) (Object) supplier.get();
  }
  public Stream<T> stream() { return value == null ? Stream.<T>empty() : Stream.<T>of(value); }
  public String toString() { return value == null ? "Optional.empty" : "Optional[" + value + "]"; }
  public boolean equals(Object other) { return other instanceof Optional<?> optional && Objects.equals(value, optional.value); }
  public int hashCode() { return Objects.hashCode(value); }
}

public final class OptionalInt {
  private int value;
  private boolean isPresent;

  private OptionalInt(int value, boolean isPresent) {
    this.value = value;
    this.isPresent = isPresent;
  }
  public static OptionalInt of(int value) { return new OptionalInt(value, true); }
  public static OptionalInt empty() { return new OptionalInt(0, false); }
  public boolean isPresent() { return isPresent; }
  public boolean isEmpty() { return !isPresent; }
  public int getAsInt() {
    if (!isPresent) {
      throw new NoSuchElementException("No value present");
    }
    return value;
  }
  public int orElseThrow() { return getAsInt(); }
  public int orElse(int other) { return isPresent ? value : other; }
  public void ifPresent(IntConsumer action) {
    if (isPresent) {
      action.accept(value);
    }
  }
  public String toString() { return isPresent ? "OptionalInt[" + value + "]" : "OptionalInt.empty"; }
}

public final class OptionalLong {
  private long value;
  private boolean isPresent;

  private OptionalLong(long value, boolean isPresent) {
    this.value = value;
    this.isPresent = isPresent;
  }
  public static OptionalLong of(long value) { return new OptionalLong(value, true); }
  public static OptionalLong empty() { return new OptionalLong(0, false); }
  public boolean isPresent() { return isPresent; }
  public boolean isEmpty() { return !isPresent; }
  public long getAsLong() {
    if (!isPresent) {
      throw new NoSuchElementException("No value present");
    }
    return value;
  }
  public long orElse(long other) { return isPresent ? value : other; }
  public String toString() { return isPresent ? "OptionalLong[" + value + "]" : "OptionalLong.empty"; }
}

public final class OptionalDouble {
  private double value;
  private boolean isPresent;

  private OptionalDouble(double value, boolean isPresent) {
    this.value = value;
    this.isPresent = isPresent;
  }
  public static OptionalDouble of(double value) { return new OptionalDouble(value, true); }
  public static OptionalDouble empty() { return new OptionalDouble(0, false); }
  public boolean isPresent() { return isPresent; }
  public boolean isEmpty() { return !isPresent; }
  public double getAsDouble() {
    if (!isPresent) {
      throw new NoSuchElementException("No value present");
    }
    return value;
  }
  public double orElseThrow() { return getAsDouble(); }
  public double orElse(double other) { return isPresent ? value : other; }
  public void ifPresent(DoubleConsumer action) {
    if (isPresent) {
      action.accept(value);
    }
  }
  public String toString() { return isPresent ? "OptionalDouble[" + value + "]" : "OptionalDouble.empty"; }
}

// The same generator as the original, so equal seeds give equal numbers
public class Random {
  private long seed;
  private double nextGaussian;
  private boolean hasGaussian;

  public Random() { setSeed(System.nanoTime() ^ (long) (Math.random() * 281474976710656.0)); }
  public Random(long seed) { setSeed(seed); }
  public void setSeed(long seed) {
    this.seed = (seed ^ 0x5DEECE66DL) & 0xFFFFFFFFFFFFL;
    hasGaussian = false;
  }
  protected int next(int bits) {
    seed = seed * 0x5DEECE66DL + 0xBL & 0xFFFFFFFFFFFFL;
    return (int) (seed >>> 48 - bits);
  }
  public int nextInt() { return next(32); }
  public int nextInt(int bound) {
    if (bound <= 0) {
      throw new IllegalArgumentException("bound must be positive");
    }
    int value = next(31);
    int last = bound - 1;
    if ((bound & last) == 0) {
      return (int) (bound * (long) value >> 31);
    }
    for (int bits = value; bits - (value = bits % bound) + last < 0; bits = next(31)) {}
    return value;
  }
  public int nextInt(int origin, int bound) {
    if (origin >= bound) {
      throw new IllegalArgumentException("bound must be greater than origin");
    }
    int value = nextInt();
    int count = bound - origin;
    if (count > 0) {
      int last = count - 1;
      if ((count & last) == 0) {
        return (value & last) + origin;
      }
      for (int bits = value >>> 1; bits + last - (value = bits % count) < 0; bits = nextInt() >>> 1) {}
      return value + origin;
    }
    while (value < origin || value >= bound) {
      value = nextInt();
    }
    return value;
  }
  public long nextLong() { return ((long) next(32) << 32) + next(32); }
  public boolean nextBoolean() { return next(1) != 0; }
  public float nextFloat() { return next(24) * 5.9604645e-8f; }
  public double nextDouble() { return (((long) next(26) << 27) + next(27)) * 1.1102230246251565E-16; }
  public double nextGaussian() {
    if (hasGaussian) {
      hasGaussian = false;
      return nextGaussian;
    }
    double x;
    double y;
    double square;
    do {
      x = 2 * nextDouble() - 1;
      y = 2 * nextDouble() - 1;
      square = x * x + y * y;
    } while (square >= 1 || square == 0);
    double factor = Math.sqrt(-2 * Math.log(square) / square);
    nextGaussian = y * factor;
    hasGaussian = true;
    return x * factor;
  }
  public IntStream ints(long count, int origin, int bound) {
    int[] values = new int[(int) count];
    for (int i = 0; i < values.length; i++) {
      values[i] = nextInt(origin, bound);
    }
    return IntStream.of(values);
  }
}

public final class Scanner implements AutoCloseable {
  private InputStream stream;
  private String line;
  private int position;
  private boolean isFinished;

  public Scanner(InputStream stream) { this.stream = stream; }
  public Scanner(String text) {
    line = text.isEmpty() ? null : text;
    isFinished = true;
  }

  // Make sure that there is a line with unread characters or a line end
  private boolean fill() {
    if (line != null) {
      return true;
    }
    if (isFinished) {
      return false;
    }
    line = stream.readText();
    position = 0;
    isFinished = line == null;
    return !isFinished;
  }
  private String find(boolean isRead) {
    while (fill()) {
      int start = position;
      while (start < line.length() && Character.isWhitespace(line.charAt(start))) {
        start++;
      }
      if (start < line.length()) {
        int end = start;
        while (end < line.length() && !Character.isWhitespace(line.charAt(end))) {
          end++;
        }
        if (isRead) {
          position = end;
        }
        return line.substring(start, end);
      }
      line = null;
    }
    return null;
  }
  public boolean hasNext() { return find(false) != null; }
  public String next() {
    String result = find(true);
    if (result == null) {
      throw new NoSuchElementException();
    }
    return result;
  }
  public boolean hasNextLine() { return fill(); }
  public String nextLine() {
    if (!fill()) {
      throw new NoSuchElementException("No line found");
    }
    int end = isFinished ? line.indexOf('\n', position) : -1;
    if (end >= 0) {
      String result = line.substring(position, end);
      position = end + 1;
      if (position == line.length()) {
        line = null;
      }
      return result;
    }
    String result = line.substring(position);
    line = null;
    return result;
  }
  public boolean hasNextInt() {
    String text = find(false);
    try {
      return text != null && Integer.toString(Integer.parseInt(text)) != null;
    } catch (NumberFormatException error) {
      return false;
    }
  }
  public boolean hasNextDouble() {
    String text = find(false);
    try {
      return text != null && !Double.isNaN(Double.parseDouble(text));
    } catch (NumberFormatException error) {
      return false;
    }
  }
  private String required() {
    String text = find(false);
    if (text == null) {
      throw new NoSuchElementException();
    }
    return text;
  }
  public int nextInt() {
    String text = required();
    try {
      int result = Integer.parseInt(text);
      find(true);
      return result;
    } catch (NumberFormatException error) {
      throw text.matches("[+-]?\\d+") ? new InputMismatchException(error.getMessage()) : new InputMismatchException();
    }
  }
  public long nextLong() {
    String text = required();
    try {
      long result = Long.parseLong(text);
      find(true);
      return result;
    } catch (NumberFormatException error) {
      throw text.matches("[+-]?\\d+") ? new InputMismatchException(error.getMessage()) : new InputMismatchException();
    }
  }
  public double nextDouble() {
    String text = required();
    try {
      double result = Double.parseDouble(text);
      find(true);
      return result;
    } catch (NumberFormatException error) {
      throw text.matches("[+-]?\\d+") ? new InputMismatchException(error.getMessage()) : new InputMismatchException();
    }
  }
  public boolean nextBoolean() {
    String text = required();
    if (!text.equalsIgnoreCase("true") && !text.equalsIgnoreCase("false")) {
      throw new InputMismatchException("For input string: \"" + text + "\"");
    }
    find(true);
    return Boolean.parseBoolean(text);
  }
  public void close() {}
}

public final class StringJoiner {
  private String separator;
  private String prefix;
  private String suffix;
  private StringBuilder content;

  public StringJoiner(CharSequence separator) { this(separator, "", ""); }
  public StringJoiner(CharSequence separator, CharSequence prefix, CharSequence suffix) {
    this.separator = separator.toString();
    this.prefix = prefix.toString();
    this.suffix = suffix.toString();
  }
  public StringJoiner add(CharSequence text) {
    if (content == null) {
      content = new StringBuilder();
    } else {
      content.append(separator);
    }
    content.append(text);
    return this;
  }
  public int length() { return toString().length(); }
  public String toString() { return prefix + (content == null ? "" : content.toString()) + suffix; }
}

public class NoSuchElementException extends RuntimeException {
  public NoSuchElementException() {}
  public NoSuchElementException(String message) { super(message); }
}

public class InputMismatchException extends NoSuchElementException {
  public InputMismatchException() {}
  public InputMismatchException(String message) { super(message); }
}

public class ConcurrentModificationException extends RuntimeException {
  public ConcurrentModificationException() {}
  public ConcurrentModificationException(String message) { super(message); }
}

public class EmptyStackException extends RuntimeException {
  public EmptyStackException() {}
}

public class IllegalFormatException extends IllegalArgumentException {
  public IllegalFormatException() {}
  public IllegalFormatException(String message) { super(message); }
}
