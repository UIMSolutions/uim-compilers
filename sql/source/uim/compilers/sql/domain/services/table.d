module uim.compilers.sql.domain.services.table;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.expressions : BoundExpression;
import uim.compilers.sql.domain.types;

@safe:

enum size_t noRow = size_t.max;

/// Hash index. Rows with NULL in the key are left out, because a comparison never finds them.
final class Index {
  private static struct Chain {
    size_t first;
    size_t last;
  }

  IndexSchema schema;
  private Chain[RowKey] _chains;
  // Doubly linked lists over the row ids, so that entries of frequent keys can be removed quickly
  private size_t[] _next;
  private size_t[] _previous;

  this(IndexSchema schema) {
    this.schema = schema;
  }

  RowKey keyOf(const(Value)[] row) const {
    return keyOf(row, schema.columns);
  }

  static RowKey keyOf(const(Value)[] row, const size_t[] columns) {
    Value[8] buffer;
    if (columns.length > buffer.length) {
      auto values = new Value[columns.length];
      foreach (i, column; columns) {
        values[i] = row[column];
      }
      return RowKey(values);
    }
    foreach (i, column; columns) {
      buffer[i] = row[column];
    }
    // The key copies the values
    return (() @trusted => RowKey(buffer[0 .. columns.length]))();
  }

  /// First row with this key, or `noRow`.
  size_t find(const RowKey key) const {
    const chain = key in _chains;
    return chain is null ? noRow : chain.first;
  }

  /// Next row with the same key, or `noRow`.
  size_t next(size_t rowId) const {
    return _next[rowId];
  }

  /// Returns false if the index is unique and contains the key already.
  bool add(size_t rowId, const(Value)[] row) {
    const key = keyOf(row);
    if (key.hasNull) {
      return true;
    }
    if (rowId >= _next.length) {
      const length = (rowId + 1) * 2;
      _next.length = length;
      _previous.length = length;
    }
    _next[rowId] = noRow;
    _previous[rowId] = noRow;
    if (auto chain = key in _chains) {
      if (schema.isUnique) {
        return false;
      }
      _next[chain.last] = rowId;
      _previous[rowId] = chain.last;
      chain.last = rowId;
    } else {
      _chains[key] = Chain(rowId, rowId);
    }
    return true;
  }

  void remove(size_t rowId, const(Value)[] row) {
    auto key = keyOf(row);
    if (key.hasNull) {
      return;
    }
    auto chain = key in _chains;
    const next = _next[rowId], previous = _previous[rowId];
    if (next == noRow && previous == noRow) {
      _chains.remove(key);
      return;
    }
    if (previous == noRow) {
      chain.first = next;
    } else {
      _next[previous] = next;
    }
    if (next == noRow) {
      chain.last = previous;
    } else {
      _previous[next] = previous;
    }
  }
}

/// CHECK constraint
struct CheckRule {
  string name;
  BoundExpression condition; /// The row is in slot 0
}

/// Rows of a table with their indexes.
final class Table {
  TableSchema schema;
  const(Value)[][] rows; /// Deleted rows are null and keep their place
  Index[] indexes;
  CheckRule[] checks;
  long lastIdentity;

  this(TableSchema schema, CheckRule[] checks) {
    this.schema = schema;
    this.checks = checks;
    foreach (index; schema.indexes) {
      indexes ~= new Index(index);
    }
  }

  Index indexById(uint id) {
    foreach (index; indexes) {
      if (index.schema.id == id) {
        return index;
      }
    }
    return null;
  }

  Index indexOn(const size_t[] columns) {
    foreach (index; indexes) {
      if (index.schema.columns == columns) {
        return index;
      }
    }
    return null;
  }

  /// Returns the violated index, or null.
  Index addToIndexes(size_t rowId) {
    foreach (index; indexes) {
      if (!index.add(rowId, rows[rowId])) {
        return index;
      }
    }
    return null;
  }

  void removeFromIndexes(size_t rowId) {
    foreach (index; indexes) {
      index.remove(rowId, rows[rowId]);
    }
  }
}

unittest {
  auto index = new Index(IndexSchema(1, "i", [0]));
  auto one = [Value.ofInteger(1)], two = [Value.ofInteger(2)];
  foreach (id; 0 .. 4) {
    index.add(id, id == 2 ? two : one);
  }
  index.add(4, [Value.init]);

  size_t[] found() {
    size_t[] result;
    for (size_t id = index.find(RowKey(one)); id != noRow; id = index.next(id)) {
      result ~= id;
    }
    return result;
  }

  assert(found == [0, 1, 3]);
  index.remove(1, one);
  assert(found == [0, 3]);
  index.remove(0, one);
  index.remove(3, one);
  index.remove(4, [Value.init]);
  assert(found.length == 0 && index.find(RowKey(two)) == 2);
}
