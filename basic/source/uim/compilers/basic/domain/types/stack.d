module uim.compilers.basic.domain.types.stack;

@safe:

/// Growing stack. Unlike a D slice it keeps its capacity after a pop.
struct Stack(T) {
  private T[] _items;
  private size_t _length;

  size_t length() const pure nothrow @nogc {
    return _length;
  }

  void push(T item) {
    if (_length == _items.length) {
      _items.length = _items.length ? _items.length * 2 : 16;
    }
    _items[_length++] = item;
  }

  T pop() {
    return _items[--_length];
  }

  /// Drop everything above the given length.
  void truncate(size_t length) pure nothrow @nogc
  in (length <= _length) {
    _length = length;
  }

  /// View of the topmost items.
  inout(T)[] top(size_t count) inout pure nothrow @nogc return {
    return _items[_length - count .. _length];
  }
}
