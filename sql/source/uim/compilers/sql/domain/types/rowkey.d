module uim.compilers.sql.domain.types.rowkey;

import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.types.value;

@safe:

/// Values used as the key of a hash table. NULL equals NULL here.
struct RowKey {
  private const(Value)[] _values;

  this(const(Value)[] values) pure nothrow {
    auto copy = new Value[values.length];
    foreach (i, value; values) {
      copy[i] = normalized(value);
    }
    _values = copy;
  }

  bool hasNull() const pure nothrow @nogc {
    foreach (ref value; _values) {
      if (value.isNull) {
        return true;
      }
    }
    return false;
  }

  size_t toHash() const pure nothrow {
    size_t hash = _values.length;
    foreach (ref value; _values) {
      hash = value.kind == DataKind.text ? hashOf(value.text, hash) : hashOf(value.integer, hash + value.kind);
    }
    return hash;
  }

  bool opEquals(const RowKey other) const pure nothrow @nogc {
    if (_values.length != other._values.length) {
      return false;
    }
    foreach (i, ref a; _values) {
      const b = &other._values[i];
      if (a.kind != b.kind || a.scale != b.scale || a.integer != b.integer || a.text != b.text) {
        return false;
      }
    }
    return true;
  }

  /// Equal numbers get the same representation: 1.50 and 1.5, 0.0 and -0.0.
  private static Value normalized(Value value) pure nothrow @nogc {
    if (value.kind == DataKind.decimal) {
      while (value.scale > 0 && value.integer % 10 == 0) {
        value.integer /= 10;
        value.scale--;
      }
    } else if (value.kind == DataKind.floating && value.floating == 0) {
      value.floating = 0.0;
    }
    return value;
  }
}

unittest {
  bool[RowKey] seen;
  seen[RowKey([Value.ofDecimal(150, 2), Value.init])] = true;
  assert(RowKey([Value.ofDecimal(15, 1), Value.init]) in seen);
  assert(RowKey([Value.ofDecimal(15, 1), Value.ofText("")]) !in seen);
  assert(RowKey([Value.ofFloating(-0.0)]) == RowKey([Value.ofFloating(0.0)]));
}
