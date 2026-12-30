/// Executable statements.
module uim.compilers.sql.domain.services.statements;

import std.conv : to;
import std.string : lineSplitter;
import std.typecons : Nullable;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.conversions;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.services.storage;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

abstract class StatementPlan {
  uint line; /// First line in the source text

  abstract void execute(Session session, Storage storage);
  abstract void describe(ref PlanWriter writer);

  protected static void report(Session session, string message) {
    session.countOutput(message.length + 1);
    if (session.host.writeMessage !is null) {
      session.host.writeMessage(message);
    }
  }

  protected static void reportRows(Session session, size_t count, string action) {
    report(session, count.to!string ~ (count == 1 ? " row " : " rows ") ~ action);
  }
}

final class QueryStatementPlan : StatementPlan {
  QueryPlan plan;

  override void execute(Session session, Storage storage) {
    beginResult(session, plan.columns);
    const width = plan.columns.length;
    plan.run(session, null, (const(Value)[] row) {
      // A new array, because the host may keep it
      auto cells = new Nullable!string[width];
      size_t bytes = width;
      foreach (i, ref cell; cells) {
        if (!row[i].isNull) {
          cell = toText(row[i]);
          bytes += cell.get.length;
        }
      }
      session.countOutput(bytes);
      if (session.host.writeRow !is null) {
        session.host.writeRow(cells);
      }
      return true;
    });
    if (session.host.endResult !is null) {
      session.host.endResult();
    }
  }

  static void beginResult(Session session, const ResultColumn[] columns) {
    foreach (ref column; columns) {
      session.countOutput(column.name.length + 1);
    }
    if (session.host.beginResult !is null) {
      session.host.beginResult(columns);
    }
  }

  override void describe(ref PlanWriter writer) {
    plan.describe(writer);
  }
}

/// EXPLAIN
final class ExplainPlan : StatementPlan {
  QueryPlan plan;

  override void execute(Session session, Storage storage) {
    QueryStatementPlan.beginResult(session, [ResultColumn("plan", DataKind.text)]);
    PlanWriter writer;
    plan.describe(writer);
    foreach (line; writer.text.lineSplitter) {
      session.countOutput(line.length + 1);
      if (session.host.writeRow !is null) {
        session.host.writeRow([Nullable!string(line)]);
      }
    }
    if (session.host.endResult !is null) {
      session.host.endResult();
    }
  }

  override void describe(ref PlanWriter writer) {
    writer.line("explain");
    writer.nested(() => plan.describe(writer));
  }
}

final class InsertPlan : StatementPlan {
  TableSchema schema;
  QueryPlan source;
  size_t[] targets;           /// Column of every value
  BoundExpression[] defaults; /// One for every column, null if there is none

  override void execute(Session session, Storage storage) {
    auto table = session.tables[schema.id];
    auto frame = new Frame(session, null, 0);
    auto isGiven = new bool[schema.columns.length];
    foreach (target; targets) {
      isGiven[target] = true;
    }
    // The source may read the same table, so the rows are collected first
    const(Value)[][] rows;
    size_t held;
    source.run(session, null, (const(Value)[] values) {
      auto row = new Value[schema.columns.length];
      foreach (i, target; targets) {
        row[target] = convert(values[i], schema.columns[target].type);
      }
      foreach (i, ref column; schema.columns) {
        if (!isGiven[i] && defaults[i] !is null) {
          row[i] = convert(defaults[i].evaluate(frame), column.type);
        }
        if (column.isIdentity) {
          if (row[i].isNull) {
            row[i] = convert(Value.ofInteger(table.lastIdentity + 1), column.type);
          }
          if (row[i].integer > table.lastIdentity) {
            table.lastIdentity = row[i].integer;
          }
        }
      }
      held += session.hold(row);
      rows ~= row;
      return true;
    });
    session.release(held);
    storage.insert(table, rows);
    reportRows(session, rows.length, "inserted");
  }

  override void describe(ref PlanWriter writer) {
    writer.line("insert into " ~ schema.name);
    writer.nested(() => source.describe(writer));
  }
}

final class UpdatePlan : StatementPlan {
  TableSchema schema;
  Step source;                  /// Sets slot 0 and the row id
  BoundExpression[] conditions; /// Do not depend on the table
  size_t[] targets;
  BoundExpression[] values;

  override void execute(Session session, Storage storage) {
    auto table = session.tables[schema.id];
    RowChange[] changes;
    size_t held;
    visitRows(session, source, conditions, (frame) {
      auto row = frame.tuples[0].dup;
      const rowId = frame.rowId;
      foreach (i, target; targets) {
        row[target] = convert(values[i].evaluate(frame), schema.columns[target].type);
      }
      held += session.hold(row);
      changes ~= RowChange(rowId, row);
    });
    session.release(held);
    storage.update(table, changes);
    reportRows(session, changes.length, "updated");
  }

  override void describe(ref PlanWriter writer) {
    string text;
    foreach (i, target; targets) {
      text ~= (i ? ", " : "") ~ schema.columns[target].name ~ " = " ~ values[i].toString;
    }
    writer.line("update " ~ schema.name ~ " set " ~ text);
    writer.nested({
      writer.queriesOf(values);
      describeRows(writer, source, conditions);
    });
  }
}

final class DeletePlan : StatementPlan {
  TableSchema schema;
  Step source;                  /// Sets slot 0 and the row id
  BoundExpression[] conditions; /// Do not depend on the table

  override void execute(Session session, Storage storage) {
    auto table = session.tables[schema.id];
    size_t[] rowIds;
    visitRows(session, source, conditions, (frame) { rowIds ~= frame.rowId; });
    storage.remove(table, rowIds);
    reportRows(session, rowIds.length, "deleted");
  }

  override void describe(ref PlanWriter writer) {
    writer.line("delete from " ~ schema.name);
    writer.nested(() => describeRows(writer, source, conditions));
  }
}

private void visitRows(Session session, Step source, BoundExpression[] conditions,
  scope void delegate(Frame) @safe visit) {
  auto frame = new Frame(session, null, 1);
  foreach (condition; conditions) {
    if (!condition.evaluate(frame).isTrue) {
      return;
    }
  }
  source.run(frame, {
    visit(frame);
    return true;
  });
}

private void describeRows(ref PlanWriter writer, Step source, BoundExpression[] conditions) {
  foreach (condition; conditions) {
    writer.line("only if " ~ condition.toString);
    writer.queriesOf(condition);
  }
  source.describe(writer);
}

enum DefinitionChange {
  none, /// Only a message, such as for CREATE TABLE IF NOT EXISTS
  create,
  alter,
  drop
}

/// Change of a table, or a definition that only exists in the catalog.
final class DefinitionPlan : StatementPlan {
  DefinitionChange change;
  TableSchema schema;          /// null if no table changes
  CheckRule[] checks;
  BoundExpression[] newValues; /// Defaults of added columns, null if there is none
  string message;

  override void execute(Session session, Storage storage) {
    final switch (change) {
      case DefinitionChange.none:
        break;
      case DefinitionChange.create:
        storage.create(schema, checks);
        break;
      case DefinitionChange.alter:
        auto frame = new Frame(session, null, 0);
        storage.alter(schema, checks, {
          Value[] values;
          foreach (i, value; newValues) {
            const column = schema.columns[$ - newValues.length + i];
            values ~= value is null ? Value.init : convert(value.evaluate(frame), column.type);
          }
          return values;
        });
        break;
      case DefinitionChange.drop:
        storage.drop(schema.id);
    }
    report(session, message);
  }

  override void describe(ref PlanWriter writer) {
    writer.line("define: " ~ message);
  }
}

final class TransactionPlan : StatementPlan {
  TransactionAction action;

  override void execute(Session session, Storage storage) {
    final switch (action) {
      case TransactionAction.begin:
        storage.begin();
        report(session, "Transaction started");
        break;
      case TransactionAction.commit:
        storage.commit();
        report(session, "Transaction committed");
        break;
      case TransactionAction.rollback:
        storage.rollback();
        report(session, "Transaction rolled back");
    }
  }

  override void describe(ref PlanWriter writer) {
    writer.line(action.to!string);
  }
}
