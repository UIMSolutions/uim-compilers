module uim.compilers.cobol.domain.services.layouter;

import std.conv : to;
import std.int128 : Int128;
import std.utf : toUTF32;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.services.pictures;
import uim.compilers.cobol.domain.services.storage;
import uim.compilers.cobol.domain.services.texts;
import uim.compilers.cobol.domain.types;

@safe:

/// Level 88 entry.
struct ConditionName {
  int field;
  ValueRange[] values;
  Expression falseValue;
}

/// Names of one program.
final class Scope {
  int[][string] fields;
  ConditionName[][string] conditions;
  int[][int] indexes;      /// Indexes of a table
  KeyName[][int] keys;     /// Keys of a table
  Reference[int] sizes;    /// DEPENDING ON items that are not resolved yet
  int[string] linkage;     /// Top-level items without storage
  int[] localRecords;      /// Items that are reset by every call
}

/// Assigns a place in the storage to every data item. The storage is shared by all programs.
struct Layouter {
  private enum long maxStorage = 100_000_000;

  Field[] fields;
  int[] records;
  int argumentCount;
  private long _storageLength;
  private DiagnosticBag _diagnostics;
  private Scope _scope;
  private DataEntry[] _entries;
  private size_t _next;
  private int[] _pending; /// Indexes without storage

  this(DiagnosticBag diagnostics) {
    _diagnostics = diagnostics;
  }

  int storageLength() const pure nothrow @nogc {
    return cast(int) _storageLength;
  }

  Scope addProgram(ProgramUnit unit) {
    auto result = new Scope;
    _scope = result;
    addRecords(unit.storage, false, false);
    addRecords(unit.localStorage, true, false);
    addRecords(unit.linkage, false, true);
    return result;
  }

  /// Reserve storage for a temporary copy of a field. Tables become single items.
  int addCopy(int source) {
    Field copy = fields[source];
    copy.occurs = 0;
    copy.parent = -1;
    copy.children = null;
    copy.argument = -1;
    copy.valueKind = ValueKind.none;
    return addRecord(copy);
  }

  /// Reserve storage for a temporary text.
  int addText(int length) {
    Field field;
    field.kind = FieldKind.alphanumeric;
    field.length = length;
    return addRecord(field);
  }

  /// Reserve storage for a temporary number.
  int addNumber(int digits, int decimals, SignKind sign) {
    Field field;
    field.kind = FieldKind.display;
    field.digits = digits;
    field.decimals = decimals;
    field.sign = sign;
    field.length = .storageLength(field.kind, digits, sign);
    return addRecord(field);
  }

  private int addRecord(Field field) {
    field.offset = cast(int) _storageLength;
    reserve(field.totalLength, Position.init);
    fields ~= field;
    const index = cast(int) fields.length - 1;
    records ~= index;
    return index;
  }

  private void reserve(long length, Position position) {
    if (_storageLength + length > maxStorage) {
      _diagnostics.error(position, "The data items are larger than 100,000,000 characters");
    } else {
      _storageLength += length;
    }
  }

  private void addRecords(DataEntry[] entries, bool isLocal, bool isLinkage) {
    _entries = entries;
    _next = 0;
    int previous = -1;
    while (_next < entries.length && !_diagnostics.isFull) {
      const entry = entries[_next];
      if (entry.level == 88) {
        addCondition(previous);
        continue;
      }
      if (entry.level != 1 && entry.level != 77) {
        _diagnostics.error(entry.position, "The level number does not belong to the item above");
        _next++;
        continue;
      }
      const target = entry.redefines.length ? findRecord(entry.redefines, entry.position) : -1;
      if (isLinkage) {
        argumentCount++;
      }
      const start = isLinkage ? 0 : target >= 0 ? fields[target].offset : _storageLength;
      const argument = !isLinkage ? -1 : target >= 0 ? fields[target].argument : argumentCount - 1;
      const index = addItem(-1, start, Usage.inherited, argument);
      previous = index;
      if (fields[index].occurs) {
        _diagnostics.error(entry.position, "A table cannot have the level 1 or 77");
      }
      if (isLinkage) {
        if (fields[index].name.length) {
          _scope.linkage[fields[index].name] = index;
        }
        continue;
      }
      const end = start + fields[index].totalLength;
      if (target < 0) {
        records ~= index;
        if (isLocal) {
          _scope.localRecords ~= index;
        }
      }
      if (end > _storageLength) {
        reserve(end - _storageLength, entry.position);
      }
    }
  }

  private int findRecord(string name, Position position) {
    foreach_reverse (index; _scope.fields.get(name, null)) {
      if (fields[index].parent < 0) {
        return index;
      }
    }
    _diagnostics.error(position, "REDEFINES needs an item with the same level in front of it");
    return -1;
  }

  /// Add the next entry with everything below it.
  private int addItem(int parent, long start, Usage inherited, int argument) {
    auto entry = _entries[_next++];
    const index = cast(int) fields.length;
    Field field;
    field.name = entry.name;
    field.parent = parent;
    field.argument = argument;
    field.offset = cast(int) start;
    field.occurs = entry.occurs;
    field.minimum = entry.minimum;
    field.isRedefinition = entry.redefines.length > 0;
    field.isJustified = entry.isJustified;
    field.isBlankWhenZero = entry.isBlankWhenZero;
    fields ~= field;
    if (entry.name.length) {
      _scope.fields[entry.name] ~= index;
    }
    if (entry.size !is null) {
      _scope.sizes[index] = entry.size;
    }
    const usage = entry.usage == Usage.inherited ? inherited : entry.usage;

    long cursor = start;
    int[] children;
    const hasChildren = entry.level != 77 && _next < _entries.length && _entries[_next].level > entry.level
      && _entries[_next].level < 50;
    while (entry.level != 77 && _next < _entries.length && _entries[_next].level > entry.level
        && _entries[_next].level != 77 && !_diagnostics.isFull) {
      const next = _entries[_next];
      if (next.level == 88) {
        addCondition(children.length ? children[$ - 1] : index);
        continue;
      }
      if (!hasChildren) {
        break;
      }
      long childStart = cursor;
      int target = -1;
      if (next.redefines.length) {
        foreach (child; children) {
          if (fields[child].name == next.redefines) {
            target = child;
            childStart = fields[child].offset;
          }
        }
        if (target < 0) {
          _diagnostics.error(next.position, "REDEFINES needs an item with the same level in front of it");
        }
      }
      const child = addItem(index, childStart, usage, argument);
      children ~= child;
      const end = childStart + fields[child].totalLength;
      if (target >= 0 && fields[child].totalLength > fields[target].totalLength) {
        _diagnostics.error(next.position, "The item is larger than the one it redefines");
      }
      if (end - start > maxStorage) {
        _diagnostics.error(next.position, "The data items are larger than 100,000,000 characters");
        break;
      }
      cursor = end > cursor ? end : cursor;
    }

    if (hasChildren) {
      fields[index].kind = FieldKind.group;
      fields[index].children = children;
      fields[index].length = cast(int)(cursor - start);
      if (entry.picture.length || entry.isJustified || entry.isBlankWhenZero) {
        _diagnostics.error(entry.position, "A group cannot have a picture or a format");
      }
    } else {
      setFormat(fields[index], entry, usage);
    }
    if (fields[index].totalLength > maxStorage) {
      _diagnostics.error(entry.position, "The data items are larger than 100,000,000 characters");
      fields[index].occurs = 1;
    }
    setValue(index, entry);
    foreach (name; entry.indexes) {
      const indexField = addIndex(name);
      _scope.indexes[index] ~= indexField;
    }
    if (entry.keys.length) {
      _scope.keys[index] = entry.keys;
    }
    return index;
  }

  private int addIndex(string name) {
    Field field;
    field.name = name;
    field.valueKind = ValueKind.number;
    field.number = Decimal(1);
    setIndexFormat(field);
    const result = addPending(field);
    _scope.fields[name] ~= result;
    return result;
  }

  /// The place of an index cannot be inside of the current record.
  private int addPending(Field field) {
    fields ~= field;
    _pending ~= cast(int) fields.length - 1;
    return _pending[$ - 1];
  }

  /// Has to be called after all programs were added.
  void finish() {
    foreach (index; _pending) {
      fields[index].offset = cast(int) _storageLength;
      reserve(fields[index].length, Position.init);
      records ~= index;
    }
    _pending = null;
  }

  private static void setIndexFormat(ref Field field) pure nothrow @nogc {
    field.kind = FieldKind.binary;
    field.digits = 9;
    field.sign = SignKind.trailing;
    field.length = .storageLength(field.kind, field.digits, field.sign);
    field.isIndex = true;
  }

  private void setFormat(ref Field field, const ref DataEntry entry, Usage usage) {
    // Avoids follow-up errors
    field.kind = FieldKind.alphanumeric;
    field.length = 1;
    if (usage == Usage.index) {
      setIndexFormat(field);
      if (entry.picture.length) {
        _diagnostics.error(entry.position, "An index cannot have a picture");
      }
      return;
    }
    if (entry.picture.length == 0) {
      _diagnostics.error(entry.position, "The item '" ~ entry.name ~ "' needs a picture");
      return;
    }
    const picture = parsePicture(entry.picture);
    if (picture.error.length) {
      _diagnostics.error(entry.position, picture.error);
      return;
    }
    field.kind = picture.kind;
    field.length = picture.length;
    field.digits = picture.digits;
    field.decimals = picture.decimals;
    field.mask = picture.mask;
    if (picture.kind == FieldKind.display) {
      field.sign = !picture.isSigned ? SignKind.none : entry.sign == SignKind.none ? SignKind.trailing : entry.sign;
      if (usage == Usage.binary) {
        field.kind = FieldKind.binary;
      } else if (usage == Usage.packed) {
        field.kind = FieldKind.packed;
      }
      field.length = .storageLength(field.kind, field.digits, field.sign);
    } else if (usage == Usage.binary || usage == Usage.packed) {
      _diagnostics.error(entry.position, "This usage needs a picture for a number");
    }
    if (field.isBlankWhenZero && field.kind != FieldKind.numericEdited && field.kind != FieldKind.display) {
      _diagnostics.error(entry.position, "BLANK WHEN ZERO needs a picture for a number");
    }
    if (field.isJustified && field.kind != FieldKind.alphanumeric && field.kind != FieldKind.alphabetic) {
      _diagnostics.error(entry.position, "JUSTIFIED needs a picture for a text");
    }
  }

  private void setValue(int index, DataEntry entry) {
    auto field = fields[index];
    if (entry.values.length == 0) {
      return;
    }
    auto literal = entry.values[0].first;
    if (field.argument >= 0) {
      _diagnostics.error(literal.position, "Items of the LINKAGE SECTION cannot have a VALUE");
      return;
    }
    if (field.isRedefinition) {
      _diagnostics.error(literal.position, "An item with REDEFINES cannot have a VALUE");
      return;
    }
    if (auto figurative = cast(Figurative) literal) {
      if (field.kind.isNumeric) {
        if (!figurative.isZero) {
          _diagnostics.error(literal.position, "The value of '" ~ entry.name ~ "' has to be a number");
        }
        field.valueKind = ValueKind.number;
      } else {
        field.valueKind = ValueKind.fill;
        field.text = figurative.text;
      }
    } else if (auto number = cast(NumberLiteral) literal) {
      if (field.kind.isNumeric) {
        Int128 ignored;
        if (!fitNumber(number.value, field.digits, field.decimals, false, ignored)
            || number.value.scale > field.decimals && !number.value.isInteger) {
          _diagnostics.warning(literal.position, "The value does not fit into '" ~ entry.name ~ "'");
        }
        if (number.value.isNegative && field.sign == SignKind.none) {
          _diagnostics.warning(literal.position, "'" ~ entry.name ~ "' has no sign");
        }
        field.valueKind = ValueKind.number;
        field.number = number.value;
      } else {
        _diagnostics.error(literal.position, "The value of '" ~ entry.name ~ "' has to be a text");
      }
    } else if (auto text = cast(TextLiteral) literal) {
      if (field.kind.isNumeric) {
        _diagnostics.error(literal.position, "The value of '" ~ entry.name ~ "' has to be a number");
      } else {
        field.valueKind = ValueKind.text;
        field.text = text.text.toUTF32;
        if (field.text.length > field.length) {
          _diagnostics.warning(literal.position, "The value is longer than '" ~ entry.name ~ "'");
        }
      }
    }
    fields[index] = field;
  }

  private void addCondition(int field) {
    auto entry = _entries[_next++];
    if (field < 0) {
      _diagnostics.error(entry.position, "A condition-name needs a data item in front of it");
      return;
    }
    _scope.conditions[entry.name] ~= ConditionName(field, entry.values, entry.falseValue);
  }
}
