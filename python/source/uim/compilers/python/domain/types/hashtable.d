module uim.compilers.python.domain.types.hashtable;

import uim.compilers.python.domain.types.value;

@safe:

/// Compares two keys, may run code of the program.
alias KeyComparer = bool delegate(Value a, Value b) @safe;

/// Hash table that keeps the insertion order. Callers provide the hash of every key.
struct HashTable {
  struct Entry {
    Value key; /// Undefined for removed entries
    Value value;
    ulong hash;
  }

  private enum int empty = -1;
  private enum int removed = -2;

  Entry[] entries; /// Including removed entries
  size_t count;
  uint revision;   /// Changes whenever a key is added or removed
  private int[] _index;
  private size_t _used; /// Slots of the index that are not empty

  /**
   * Position of a key in `entries`, or -1.
   *
   * Params:
   *   cost = increased by the number of inspected entries
   *   changed = set if the comparison has modified this table
   */
  ptrdiff_t find(Value key, ulong hash, scope KeyComparer equals, ref ulong cost, out bool changed) {
    if (count == 0) {
      return -1;
    }
    const start = revision;
    const mask = _index.length - 1;
    size_t slot = spread(hash) & mask;
    while (true) {
      const position = _index[slot];
      if (position == empty) {
        return -1;
      }
      if (position >= 0 && entries[position].hash == hash) {
        auto candidate = entries[position].key;
        if (candidate.isSame(key)) {
          return position;
        }
        const isEqual = equals(candidate, key);
        if (revision != start) {
          changed = true;
          return -1;
        }
        if (isEqual) {
          return position;
        }
      }
      cost++;
      slot = (slot + 1) & mask;
    }
  }

  /// Add a key that is not in the table.
  void add(Value key, Value value, ulong hash) {
    if ((_used + 1) * 3 > _index.length * 2) {
      rebuild();
    }
    insertIndex(hash, cast(int) entries.length);
    entries ~= Entry(key, value, hash);
    count++;
    revision++;
  }

  void removeAt(size_t position) {
    const mask = _index.length - 1;
    size_t slot = spread(entries[position].hash) & mask;
    while (_index[slot] != position) {
      slot = (slot + 1) & mask;
    }
    _index[slot] = removed;
    entries[position] = Entry.init;
    count--;
    revision++;
    // Removing the last items again and again has to stay fast
    if (position + 1 == entries.length) {
      size_t length = position;
      while (length > 0 && entries[length - 1].key.isUndefined) {
        length--;
      }
      entries = entries[0 .. length];
      (() @trusted => entries.assumeSafeAppend())();
    }
  }

  void clear() {
    entries = null;
    _index = null;
    _used = 0;
    count = 0;
    revision++;
  }

  HashTable copy() {
    HashTable result;
    result.entries = entries.dup;
    result._index = _index.dup;
    result._used = _used;
    result.count = count;
    return result;
  }

  private void rebuild() {
    Entry[] kept;
    kept.reserve(count + 1);
    foreach (entry; entries) {
      if (!entry.key.isUndefined) {
        kept ~= entry;
      }
    }
    entries = kept;
    size_t size = 8;
    while (size < (count + 1) * 3) {
      size *= 2;
    }
    _index = new int[size];
    _index[] = empty;
    _used = 0;
    foreach (position, entry; entries) {
      insertIndex(entry.hash, cast(int) position);
    }
  }

  private void insertIndex(ulong hash, int position) {
    const mask = _index.length - 1;
    size_t slot = spread(hash) & mask;
    while (_index[slot] != empty) {
      slot = (slot + 1) & mask;
    }
    _index[slot] = position;
    _used++;
  }

  /// Integers are their own hash, so all bits have to influence the slot.
  private static size_t spread(ulong hash) pure nothrow @nogc {
    hash ^= hash >> 32;
    hash *= 0x9E3779B97F4A7C15;
    return cast(size_t)(hash ^ (hash >> 29));
  }
}

unittest {
  HashTable table;
  ulong cost;
  bool changed;
  bool never(Value a, Value b) @safe { return false; }

  foreach (i; 0 .. 1000) {
    table.add(Value(long(i)), Value(long(i * 2)), i);
  }
  foreach (i; 0 .. 1000) {
    const position = table.find(Value(long(i)), i, &never, cost, changed);
    assert(table.entries[position].value.integer == i * 2);
    if (i % 2) {
      table.removeAt(position);
    }
  }
  assert(table.count == 500 && table.find(Value(1L), 1, &never, cost, changed) == -1);
  assert(table.find(Value(998L), 998, &never, cost, changed) >= 0);
  // A queue adds and removes forever without growing
  foreach (i; 0 .. 100_000) {
    table.add(Value(long(i + 5000)), Value.none, i + 5000);
    table.removeAt(table.find(Value(long(i + 5000)), i + 5000, &never, cost, changed));
  }
  assert(table.count == 500 && table.entries.length < 2000);
}
