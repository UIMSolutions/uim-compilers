module uim.compilers.python.domain.services.iterators;

import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.services.errors;
import uim.compilers.python.domain.services.operators;
import uim.compilers.python.domain.services.registry;
import uim.compilers.python.domain.services.virtualmachine;
import uim.compilers.python.domain.types;

@safe:

/// Iterator over any iterable value.
IteratorObject iterate(VirtualMachine machine, Value source) {
  machine.allocate(4);
  switch (source.kind) with (ValueKind) {
    case iterator: return source.as!IteratorObject;
    case list, tuple: return new SequenceIterator(source.as!SequenceObject);
    case text: return new TextIterator(machine, source.as!TextObject);
    case range: return new RangeIterator(source.as!RangeObject);
    case dictionary: return new TableIterator(machine, source.as!TableObject, ViewMode.keys);
    case set, frozenSet: return new TableIterator(machine, source.as!TableObject, ViewMode.keys);
    case view: return new TableIterator(machine, source.as!ViewObject.dictionary, source.as!ViewObject.mode);
    case instance:
      auto special = findSpecial(source, "__iter__");
      if (special.isUndefined) {
        break;
      }
      auto result = machine.callSpecial(source, special);
      if (result.kind == iterator) {
        return result.as!IteratorObject;
      }
      if (findSpecial(result, "__next__").isUndefined) {
        throw typeError("iter() returned non-iterator of type '" ~ typeName(result) ~ "'");
      }
      return new InstanceIterator(machine, result);
    default:
  }
  throw typeError("'" ~ typeName(source) ~ "' object is not iterable");
}

/// Visit all items until the callback returns false.
void each(VirtualMachine machine, Value source, scope bool delegate(Value) @safe action) {
  if (source.kind == ValueKind.list || source.kind == ValueKind.tuple) {
    auto sequence = source.as!SequenceObject;
    for (size_t i = 0; i < sequence.items.length; i++) {
      machine.charge(1);
      if (!action(sequence.items[i])) {
        return;
      }
    }
    return;
  }
  auto iterator = machine.iterate(source);
  Value item;
  while (iterator.next(item)) {
    machine.charge(1);
    if (!action(item)) {
      return;
    }
  }
}

/// New array with all items
Value[] collect(VirtualMachine machine, Value source) {
  if (source.kind == ValueKind.list || source.kind == ValueKind.tuple) {
    auto items = source.as!SequenceObject.items;
    machine.allocate(items.length);
    machine.charge(items.length / 8);
    return items.dup;
  }
  Value[] result;
  machine.each(source, (Value item) {
    machine.allocate(1);
    result ~= item;
    return true;
  });
  return result;
}

private final class SequenceIterator : IteratorObject {
  private SequenceObject _sequence;
  private size_t _position;

  this(SequenceObject sequence) {
    _sequence = sequence;
  }

  override bool next(out Value value) {
    if (_sequence is null) {
      return false;
    }
    if (_position >= _sequence.items.length) {
      _sequence = null;
      return false;
    }
    value = _sequence.items[_position++];
    return true;
  }

  override void visit(scope Visitor visitor) {
    if (_sequence !is null) {
      visitor(Value(_sequence));
    }
  }
}

/// Backwards through anything with an index: a sequence, text or range
final class ReverseIterator : IteratorObject {
  private Value _source;
  private long _position;
  private VirtualMachine _machine;

  this(VirtualMachine machine, Value source, long length) {
    _machine = machine;
    _source = source;
    _position = length;
  }

  override bool next(out Value value) {
    import uim.compilers.python.domain.services.subscripts : getItem;

    if (_position <= 0) {
      return false;
    }
    value = _machine.getItem(_source, Value(--_position));
    return true;
  }

  override void visit(scope Visitor visitor) { visitor(_source); }
}

private final class TextIterator : IteratorObject {
  private VirtualMachine _machine;
  private TextObject _text;
  private size_t _offset;

  this(VirtualMachine machine, TextObject text) {
    _machine = machine;
    _text = text;
  }

  override bool next(out Value value) {
    import std.utf : stride;

    if (_offset >= _text.text.length) {
      return false;
    }
    const end = _offset + stride(_text.text, _offset);
    value = _machine.text(_text.text[_offset .. end]);
    _offset = end;
    return true;
  }

  override void visit(scope Visitor visitor) { visitor(Value(_text)); }
}

private final class RangeIterator : IteratorObject {
  private long _next;
  private long _step;
  private long _remaining;

  this(const RangeObject range) {
    _next = range.start;
    _step = range.step;
    _remaining = range.length;
  }

  override bool next(out Value value) {
    if (_remaining == 0) {
      return false;
    }
    _remaining--;
    value = Value(_next);
    if (_remaining) {
      _next += _step;
    }
    return true;
  }
}

private final class TableIterator : IteratorObject {
  private VirtualMachine _machine;
  private TableObject _table;
  private ViewMode _mode;
  private size_t _position;
  private uint _revision;

  this(VirtualMachine machine, TableObject table, ViewMode mode) {
    _machine = machine;
    _table = table;
    _mode = mode;
    _revision = table.table.revision;
  }

  override bool next(out Value value) {
    if (_revision != _table.table.revision) {
      throw runtimeError((_table.kind == ValueKind.dictionary ? "dictionary" : "Set") ~ " changed size during iteration");
    }
    while (_position < _table.table.entries.length) {
      auto entry = _table.table.entries[_position++];
      if (entry.key.isUndefined) {
        _machine.charge(1);
        continue;
      }
      final switch (_mode) {
        case ViewMode.keys: value = entry.key; break;
        case ViewMode.values: value = entry.value; break;
        case ViewMode.items: value = _machine.tuple([entry.key, entry.value]); break;
      }
      return true;
    }
    return false;
  }

  override void visit(scope Visitor visitor) { visitor(Value(_table)); }
}

/// Object with a __next__ method
private final class InstanceIterator : IteratorObject {
  private VirtualMachine _machine;
  private Value _instance;

  this(VirtualMachine machine, Value instance) {
    _machine = machine;
    _instance = instance;
  }

  override bool next(out Value value) {
    try {
      value = _machine.callSpecial(_instance, findSpecial(_instance, "__next__"));
      return true;
    } catch (RaisedException error) {
      if (error.value.type.name != "StopIteration") {
        throw error;
      }
      return false;
    }
  }

  override void visit(scope Visitor visitor) { visitor(_instance); }
}

/// iter(function, end)
final class CallIterator : IteratorObject {
  private VirtualMachine _machine;
  private Value _callee;
  private Value _end;
  private bool _isDone;

  this(VirtualMachine machine, Value callee, Value end) {
    _machine = machine;
    _callee = callee;
    _end = end;
  }

  override bool next(out Value value) {
    if (!_isDone) {
      value = _machine.call(_callee, null);
      _isDone = _machine.equals(value, _end);
    }
    return !_isDone;
  }

  override void visit(scope Visitor visitor) {
    visitor(_callee);
    visitor(_end);
  }
}

/// enumerate()
final class EnumerateIterator : IteratorObject {
  private VirtualMachine _machine;
  private IteratorObject _source;
  private long _index;

  this(VirtualMachine machine, IteratorObject source, long start) {
    _machine = machine;
    _source = source;
    _index = start;
  }

  override bool next(out Value value) {
    Value item;
    if (!_source.next(item)) {
      return false;
    }
    value = _machine.tuple([Value(_index++), item]);
    return true;
  }

  override void visit(scope Visitor visitor) { visitor(Value(_source)); }
}

/// zip() and map(), which differ in what they do with the collected items
final class ParallelIterator : IteratorObject {
  private VirtualMachine _machine;
  private IteratorObject[] _sources;
  private Value _callee; /// Undefined for zip()
  private bool _isStrict;

  this(VirtualMachine machine, IteratorObject[] sources, Value callee, bool isStrict = false) {
    _machine = machine;
    _sources = sources;
    _callee = callee;
    _isStrict = isStrict;
  }

  override size_t cells() const { return 6 + _sources.length; }

  override bool next(out Value value) {
    if (_sources.length == 0) {
      return false;
    }
    Value[] items = new Value[_sources.length];
    foreach (i, source; _sources) {
      _machine.charge(1);
      if (!source.next(items[i])) {
        if (_isStrict) {
          Value ignored;
          foreach (later; _sources[i + 1 .. $]) {
            if (i > 0 || later.next(ignored)) {
              throw valueError("zip() arguments have different lengths");
            }
          }
          if (i > 0) {
            throw valueError("zip() arguments have different lengths");
          }
        }
        return false;
      }
    }
    value = _callee.isUndefined ? _machine.tuple(items) : _machine.call(_callee, items);
    return true;
  }

  override void visit(scope Visitor visitor) {
    visitor(_callee);
    foreach (source; _sources) {
      visitor(Value(source));
    }
  }
}

/// filter()
final class FilterIterator : IteratorObject {
  private VirtualMachine _machine;
  private IteratorObject _source;
  private Value _condition; /// None keeps all true items

  this(VirtualMachine machine, IteratorObject source, Value condition) {
    _machine = machine;
    _source = source;
    _condition = condition;
  }

  override bool next(out Value value) {
    import uim.compilers.python.domain.services.conversions : truthOf;

    Value item;
    while (_source.next(item)) {
      _machine.charge(1);
      if (_machine.truthOf(_condition.isNone ? item : _machine.call(_condition, [item]))) {
        value = item;
        return true;
      }
    }
    return false;
  }

  override void visit(scope Visitor visitor) {
    visitor(Value(_source));
    visitor(_condition);
  }
}
