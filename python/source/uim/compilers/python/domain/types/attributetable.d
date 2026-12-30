module uim.compilers.python.domain.types.attributetable;

import uim.compilers.python.domain.types.value;

@safe:

/// Attributes of an instance in the order of their first assignment. Optimized for few entries.
struct AttributeTable {
  private struct Entry {
    string name;
    Value value; /// Undefined for removed attributes of large tables
  }

  private enum maxSearched = 8;

  private Entry[] _entries;
  private size_t[string] _index; /// Only used for more than `maxSearched` entries

  size_t length() const {
    return _entries.length;
  }

  /// Returns null if the attribute does not exist.
  Value* opBinaryRight(string operator : "in")(string name) return {
    const position = find(name);
    return position < 0 || _entries[position].value.isUndefined ? null : &_entries[position].value;
  }

  void opIndexAssign(Value value, string name) {
    const position = find(name);
    if (position >= 0) {
      _entries[position].value = value;
      return;
    }
    _entries ~= Entry(name, value);
    if (_entries.length == maxSearched + 1) {
      foreach (i, entry; _entries) {
        _index[entry.name] = i;
      }
    } else if (_entries.length > maxSearched) {
      _index[name] = _entries.length - 1;
    }
  }

  /// Returns false if the attribute did not exist.
  bool remove(string name) {
    const position = find(name);
    if (position < 0 || _entries[position].value.isUndefined) {
      return false;
    }
    if (_entries.length > maxSearched) {
      _entries[position].value = Value.init;
    } else {
      _entries = _entries[0 .. position] ~ _entries[position + 1 .. $];
    }
    return true;
  }

  int opApply(scope int delegate(string name, Value value) @safe action) {
    foreach (entry; _entries) {
      if (!entry.value.isUndefined) {
        if (auto result = action(entry.name, entry.value)) {
          return result;
        }
      }
    }
    return 0;
  }

  private ptrdiff_t find(string name) const {
    if (_entries.length > maxSearched) {
      auto position = name in _index;
      return position is null ? -1 : *position;
    }
    foreach (i, ref entry; _entries) {
      if (entry.name == name) {
        return i;
      }
    }
    return -1;
  }
}

unittest {
  import std.conv : to;

  AttributeTable table;
  foreach (i; 0 .. 20) {
    table[i.to!string] = Value(long(i));
    assert(("0" in table).integer == 0 && (i.to!string in table).integer == i);
  }
  assert(table.remove("3") && !table.remove("3") && "3" !in table);
  string names;
  foreach (name, value; table) {
    names ~= name;
  }
  assert(names == "012456789" ~ "10111213141516171819");
}
