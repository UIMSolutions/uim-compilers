/// Changes the rows of tables, checks their constraints and can undo the changes.
module uim.compilers.sql.domain.services.storage;

import std.algorithm : map;
import std.array : join;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

/// Row that replaces another one
struct RowChange {
  size_t rowId;
  const(Value)[] row;
}

final class Storage {
  private static struct UndoEntry {
    Table table;
    size_t rowId;
    const(Value)[] before; /// null if the row was new
  }

  /// Rows of a deleted key that must not exist at the end of the statement
  private static struct PendingCheck {
    Table child;
    Index index;
    const(Value)[] parentRow;
    const(ForeignKeySchema)* key;
  }

  private Session _session;
  private UndoEntry[] _undo;
  private bool _isInTransaction;

  this(Session session) {
    _session = session;
  }

  // Definitions

  void create(TableSchema schema, CheckRule[] checks) {
    _session.tables[schema.id] = new Table(schema, checks);
  }

  void drop(uint id) {
    foreach (row; _session.tables[id].rows) {
      if (row !is null) {
        _session.release(Session.sizeOf(row));
      }
    }
    _session.tables.remove(id);
  }

  /// Change the definition of a table. New columns get the given values.
  void alter(TableSchema schema, CheckRule[] checks, scope Value[] delegate() @safe newValues) {
    auto old = _session.tables[schema.id];
    auto table = new Table(schema, checks);
    table.lastIdentity = old.lastIdentity;
    const oldWidth = old.schema.columns.length;
    foreach (row; old.rows) {
      _session.step();
      if (row !is null && schema.columns.length > oldWidth) {
        auto extended = row ~ newValues();
        foreach (i; oldWidth .. schema.columns.length) {
          if (schema.columns[i].isIdentity && extended[i].isNull) {
            extended = extended[0 .. i] ~ Value.ofInteger(++table.lastIdentity) ~ extended[i + 1 .. $];
          }
        }
        _session.release(Session.sizeOf(row));
        _session.hold(extended);
        row = extended;
      }
      table.rows ~= row;
      if (row !is null) {
        checkRow(table, row);
        addToIndexes(table, table.rows.length - 1);
      }
    }
    _session.tables[schema.id] = table;
  }

  // Rows

  void insert(Table table, const(Value)[][] rows) {
    foreach (row; rows) {
      _session.step();
      checkRow(table, row);
      _session.hold(row);
      table.rows ~= row;
      remember(table, table.rows.length - 1, null);
      addToIndexes(table, table.rows.length - 1);
    }
    foreach (ref key; table.schema.foreignKeys) {
      foreach (row; rows) {
        checkParent(table, key, row);
      }
    }
  }

  void update(Table table, RowChange[] changes) {
    PendingCheck[] checks;
    replace(table, changes, checks);
    finish(checks);
  }

  /// Delete rows, and those that refer to them if their foreign keys want it.
  void remove(Table table, size_t[] rowIds) {
    static struct Work {
      Table table;
      size_t[] rowIds;
    }

    // Cascades can be longer than the stack is deep
    Work[] queue = [Work(table, rowIds)];
    PendingCheck[] checks;
    for (size_t next = 0; next < queue.length; next++) {
      auto current = queue[next].table;
      const(Value)[][] removed;
      foreach (rowId; queue[next].rowIds) {
        _session.step();
        const row = current.rows[rowId];
        if (row is null) {
          continue;
        }
        removed ~= row;
        current.removeFromIndexes(rowId);
        remember(current, rowId, row);
        current.rows[rowId] = null;
      }
      _session.step(_session.tables.length);
      foreach (child; _session.tables) {
        foreach (ref key; child.schema.foreignKeys) {
          if (key.target != current.schema.id) {
            continue;
          }
          auto index = child.indexOn(key.columns);
          size_t[] found;
          foreach (row; removed) {
            _session.step();
            if (key.onDelete == ReferentialAction.restrict) {
              checks ~= pending(child, index, row, key);
              continue;
            }
            const value = Index.keyOf(row, key.targetColumns);
            if (value.hasNull) {
              continue;
            }
            for (size_t rowId = index.find(value); rowId != noRow; rowId = index.next(rowId)) {
              _session.step();
              found ~= rowId;
            }
          }
          if (found.length == 0) {
            continue;
          }
          if (key.onDelete == ReferentialAction.cascade) {
            queue ~= Work(child, found);
          } else {
            RowChange[] changes;
            foreach (rowId; found) {
              auto row = child.rows[rowId].dup;
              foreach (column; key.columns) {
                row[column] = Value.init;
              }
              changes ~= RowChange(rowId, row);
            }
            replace(child, changes, checks);
          }
        }
      }
    }
    finish(checks);
  }

  private void replace(Table table, RowChange[] changes, ref PendingCheck[] checks) {
    // All old keys disappear first, so that SET id = id + 1 works
    foreach (ref change; changes) {
      _session.step();
      checkRow(table, change.row);
      table.removeFromIndexes(change.rowId);
    }
    const(Value)[][] before;
    foreach (ref change; changes) {
      before ~= table.rows[change.rowId];
      _session.hold(change.row);
      remember(table, change.rowId, table.rows[change.rowId]);
      table.rows[change.rowId] = change.row;
    }
    foreach (ref change; changes) {
      _session.step();
      addToIndexes(table, change.rowId);
    }

    foreach (ref key; table.schema.foreignKeys) {
      foreach (i, ref change; changes) {
        if (isChanged(before[i], change.row, key.columns)) {
          checkParent(table, key, change.row);
        }
      }
    }
    _session.step(_session.tables.length);
    foreach (child; _session.tables) {
      foreach (ref key; child.schema.foreignKeys) {
        if (key.target != table.schema.id) {
          continue;
        }
        foreach (i, ref change; changes) {
          if (isChanged(before[i], change.row, key.targetColumns)) {
            checks ~= pending(child, child.indexOn(key.columns), before[i], key);
          }
        }
      }
    }
  }

  private static PendingCheck pending(Table child, Index index, const(Value)[] row, ref const ForeignKeySchema key) {
    return PendingCheck(child, index, row, (() @trusted => &key)());
  }

  private static bool isChanged(const(Value)[] before, const(Value)[] after, const size_t[] columns) {
    return Index.keyOf(before, columns) != Index.keyOf(after, columns);
  }

  /// Keys that disappeared must not be used anymore.
  private void finish(PendingCheck[] checks) {
    foreach (ref check; checks) {
      _session.step();
      const value = Index.keyOf(check.parentRow, check.key.targetColumns);
      if (value.hasNull || check.index.find(value) == noRow) {
        continue;
      }
      auto parent = _session.tables[check.key.target];
      if (parent.indexOn(check.key.targetColumns).find(value) == noRow) {
        throw new SqlRuntimeException("Rows of " ~ check.child.schema.name ~ " still refer to "
            ~ describe(check.parentRow, check.key.targetColumns) ~ " in " ~ parent.schema.name ~ " (" ~ check.key.name ~ ")");
      }
    }
  }

  // Constraints

  private void checkRow(Table table, const(Value)[] row) {
    foreach (i, ref column; table.schema.columns) {
      if (column.isRequired && !column.isDropped && row[i].isNull) {
        throw new SqlRuntimeException("Column " ~ column.name ~ " of " ~ table.schema.name ~ " must not be NULL");
      }
    }
    if (table.checks.length) {
      auto frame = new Frame(_session, null, 1);
      frame.tuples[0] = row;
      foreach (check; table.checks) {
        // Unknown is accepted, unlike in WHERE
        const result = check.condition.evaluate(frame);
        if (!result.isNull && !result.isTrue) {
          throw new SqlRuntimeException("The row violates the check " ~ check.name ~ " of " ~ table.schema.name ~ ": "
              ~ check.condition.toString);
        }
      }
    }
  }

  private void addToIndexes(Table table, size_t rowId) {
    auto violated = table.addToIndexes(rowId);
    if (violated !is null) {
      throw new SqlRuntimeException("Duplicate key " ~ describe(table.rows[rowId], violated.schema.columns) ~ " in "
          ~ table.schema.name ~ " (" ~ violated.schema.name ~ ")");
    }
  }

  private void checkParent(Table table, ref const ForeignKeySchema key, const(Value)[] row) {
    _session.step();
    const value = Index.keyOf(row, key.columns);
    auto parent = _session.tables[key.target];
    if (!value.hasNull && parent.indexOn(key.targetColumns).find(value) == noRow) {
      throw new SqlRuntimeException("There is no row with the key " ~ describe(row, key.columns) ~ " in "
          ~ parent.schema.name ~ " (" ~ key.name ~ ")");
    }
  }

  private static string describe(const(Value)[] row, const size_t[] columns) {
    return "(" ~ columns.map!(column => toText(row[column])).join(", ") ~ ")";
  }

  // Transactions

  bool isInTransaction() const {
    return _isInTransaction;
  }

  void begin() {
    _isInTransaction = true;
  }

  void commit() {
    foreach (ref entry; _undo) {
      if (entry.before !is null) {
        _session.release(Session.sizeOf(entry.before));
      }
    }
    _undo = null;
    _isInTransaction = false;
  }

  void rollback() {
    // Keys may have been exchanged between rows, so all rows are removed before any is restored
    foreach (ref entry; _undo) {
      if (entry.table.rows[entry.rowId] !is null) {
        entry.table.removeFromIndexes(entry.rowId);
        discard(entry);
      }
    }
    foreach_reverse (ref entry; _undo) {
      if (entry.table.rows[entry.rowId] !is null) {
        discard(entry);
      }
      entry.table.rows[entry.rowId] = entry.before;
    }
    static struct Key {
      uint table;
      size_t rowId;
    }

    bool[Key] restored;
    foreach (ref entry; _undo) {
      const key = Key(entry.table.schema.id, entry.rowId);
      if (entry.before !is null && entry.table.rows[entry.rowId] !is null && key !in restored) {
        entry.table.addToIndexes(entry.rowId);
        restored[key] = true;
      }
    }
    _undo = null;
    _isInTransaction = false;
  }

  private void discard(ref UndoEntry entry) {
    _session.release(Session.sizeOf(entry.table.rows[entry.rowId]));
    entry.table.rows[entry.rowId] = null;
  }

  /// Old rows are kept until the end of the transaction. Without one, a failure ends the whole script.
  private void remember(Table table, size_t rowId, const(Value)[] before) {
    if (_isInTransaction) {
      _undo ~= UndoEntry(table, rowId, before);
    } else if (before !is null) {
      _session.release(Session.sizeOf(before));
    }
  }
}
