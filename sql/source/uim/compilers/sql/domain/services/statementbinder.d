module uim.compilers.sql.domain.services.statementbinder;

import std.algorithm : canFind, equal, isPermutation, map;
import std.array : join;
import std.conv : to;
import std.uni : toLower;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.binder;
import uim.compilers.sql.domain.services.catalog;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.planner;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.services.statements;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

/**
 * Checks the statements of a script and translates them into plans.
 *
 * Scripts have no control flow, so all definitions are known before the script runs.
 */
final class StatementBinder : Binder {
  private enum maxIndexes = 64; // of one table
  private bool _isInTransaction;

  this(DiagnosticBag diagnostics) {
    super(new Catalog, diagnostics);
  }

  /// The result is only usable if no errors were reported.
  StatementPlan[] bindScript(Statement[] statements) {
    StatementPlan[] result;
    foreach (statement; statements) {
      if (_diagnostics.isFull) {
        break;
      }
      try {
        beginStatement();
        auto plan = bindStatement(statement);
        plan.line = statement.position.line;
        result ~= plan;
      } catch (BindError error) {
        _diagnostics.error(error.position, error.msg);
        markBroken(statement);
      } catch (SkippedStatement) {
        markBroken(statement);
      } catch (WorkLimitReached error) {
        _diagnostics.error(statement.position, error.msg);
        break;
      }
    }
    if (_isInTransaction && !_diagnostics.hasErrors) {
      _diagnostics.warning(statements[$ - 1].position, "The transaction has no COMMIT or ROLLBACK");
    }
    return result;
  }

  /// Statements that use an invalid definition would only report follow-up errors.
  private void markBroken(Statement statement) {
    string name;
    if (auto table = cast(CreateTableStatement) statement) {
      name = table.name;
    } else if (auto view = cast(CreateViewStatement) statement) {
      name = view.name;
    } else if (auto alter = cast(AlterTableStatement) statement) {
      name = alter.table;
      if (alter.action == AlterAction.renameTable) {
        _brokenNames[alter.newName.toLower] = true;
      }
    }
    if (name.length) {
      _brokenNames[name.toLower] = true;
    }
  }

  /// Definitions look at all tables and copy the changed one.
  private void chargeDefinition(size_t columns) {
    size_t units = columns;
    foreach (table; _catalog.tables) {
      units += 1 + table.schema.indexes.length + table.schema.foreignKeys.length;
    }
    charge(units / 4);
  }

  private StatementPlan bindStatement(Statement statement) {
    if (auto item = cast(QueryStatement) statement) {
      auto plan = bindQuery(item.query, new Scope(null));
      if (item.isExplained) {
        auto result = new ExplainPlan;
        result.plan = plan;
        return result;
      }
      auto result = new QueryStatementPlan;
      result.plan = plan;
      return result;
    }
    if (auto item = cast(InsertStatement) statement) {
      return bindInsert(item);
    }
    if (auto item = cast(UpdateStatement) statement) {
      return bindUpdate(item);
    }
    if (auto item = cast(DeleteStatement) statement) {
      auto result = new DeletePlan;
      auto table = findTable(item.table, item.position);
      result.schema = table.schema;
      bindRows(table, item.label.length ? item.label : item.table, item.where, item.position, result.source,
        result.conditions);
      return result;
    }
    if (auto item = cast(TransactionStatement) statement) {
      return bindTransaction(item);
    }

    if (_isInTransaction) {
      throw new BindError(statement.position, "Definitions cannot be changed inside of a transaction");
    }
    if (auto item = cast(CreateTableStatement) statement) {
      return bindCreateTable(item);
    }
    if (auto item = cast(CreateIndexStatement) statement) {
      return bindCreateIndex(item);
    }
    if (auto item = cast(CreateViewStatement) statement) {
      return bindCreateView(item);
    }
    if (auto item = cast(DropStatement) statement) {
      return bindDrop(item);
    }
    return bindAlter(cast(AlterTableStatement) statement);
  }

  private StatementPlan bindTransaction(TransactionStatement statement) {
    const isBegin = statement.action == TransactionAction.begin;
    if (isBegin == _isInTransaction) {
      throw new BindError(statement.position, isBegin ? "There is already a transaction" : "There is no transaction");
    }
    _isInTransaction = isBegin;
    auto result = new TransactionPlan;
    result.action = statement.action;
    return result;
  }

  // Rows

  private StatementPlan bindInsert(InsertStatement statement) {
    auto table = findTable(statement.table, statement.position);
    auto result = new InsertPlan;
    result.schema = table.schema;
    result.defaults = table.defaults;
    if (statement.source is null) {
      auto values = new ValuesPlan;
      values.rows = [[]];
      result.source = values;
      return result;
    }

    if (statement.columns.length) {
      result.targets = columnsOf(table, statement.columns, statement.position);
    } else {
      foreach (i, ref column; table.schema.columns) {
        if (!column.isDropped) {
          result.targets ~= i;
        }
      }
    }

    void checkCount(size_t count, Position position) {
      // Without a list, columns at the end can be left out
      if (count > result.targets.length || (statement.columns.length && count < result.targets.length)) {
        throw new BindError(position, "Expected " ~ result.targets.length.to!string ~ " values but found "
            ~ count.to!string);
      }
    }

    auto query = statement.source;
    auto values = cast(ValuesBody) query.content;
    if (values !is null && !query.commonTables.length && !query.order.length && query.limit is null
      && query.offset is null) {
      // Every value is converted on its own, and DEFAULT is allowed
      auto plan = new ValuesPlan;
      const width = values.rows[0].length;
      foreach (row; values.rows) {
        checkCount(row.length, row[0].position);
        if (row.length != width) {
          throw new BindError(row[0].position, "All rows of VALUES need the same number of columns");
        }
        BoundExpression[] items;
        foreach (i, item; row) {
          items ~= bindValue(item, table, result.targets[i], null);
        }
        plan.rows ~= items;
      }
      result.targets = result.targets[0 .. width];
      result.source = plan;
      return result;
    }

    result.source = bindQuery(query, new Scope(null));
    checkCount(result.source.columns.length, query.position);
    result.targets = result.targets[0 .. result.source.columns.length];
    foreach (i, target; result.targets) {
      // Only checks the types, the conversion is part of the plan
      assigned(new SlotExpression(0, 0, i, result.source.columns[i].kind, null), table.schema.columns[target],
        query.position);
    }
    return result;
  }

  private BoundExpression bindValue(Expression expression, CatalogTable table, size_t column, Scope scope_) {
    if (cast(DefaultExpression) expression) {
      auto value = table.defaults[column];
      return value is null ? new ConstantExpression(Value.init) : value;
    }
    return assigned(bind(expression, scope_), table.schema.columns[column], expression.position);
  }

  private StatementPlan bindUpdate(UpdateStatement statement) {
    auto table = findTable(statement.table, statement.position);
    auto result = new UpdatePlan;
    result.schema = table.schema;
    auto scope_ = bindRows(table, statement.label.length ? statement.label : statement.table, statement.where,
      statement.position, result.source, result.conditions);
    foreach (ref assignment; statement.assignments) {
      const target = columnsOf(table, [assignment.column], assignment.position)[0];
      if (result.targets.canFind(target)) {
        throw new BindError(assignment.position, "Column '" ~ assignment.column ~ "' is assigned twice");
      }
      result.targets ~= target;
      result.values ~= bindValue(assignment.value, table, target, scope_);
    }
    return result;
  }

  /// Bind the condition of UPDATE or DELETE.
  private Scope bindRows(CatalogTable table, string label, Expression where, Position position, out Step source,
    out BoundExpression[] conditions) {
    auto scope_ = new Scope(null);
    auto scan = new ScanStep;
    scan.schema = table.schema;
    addTable(scope_, scan, label, table.schema.columns, position);
    BoundExpression[] own;
    if (where is null) {
      _diagnostics.warning(position, "Without WHERE, this changes all rows of the table");
    } else {
      foreach (condition; conjunctsOf(bindCondition(where, scope_, "WHERE"))) {
        if (slotsOf(condition)) {
          own ~= condition;
        } else {
          conditions ~= condition;
        }
      }
    }
    source = planSources(new SourceNode(scan), own);
    return scope_;
  }

  private size_t[] columnsOf(CatalogTable table, const string[] names, Position position) {
    size_t[] result;
    foreach (name; names) {
      charge(1 + (table.schema.columns.length + result.length) / 8);
      const column = table.findColumn(name);
      if (column == noRow) {
        throw new BindError(position, "Column '" ~ name ~ "' does not exist in '" ~ table.schema.name ~ "'");
      }
      if (result.canFind(column)) {
        throw new BindError(position, "Column '" ~ name ~ "' is given twice");
      }
      result ~= column;
    }
    return result;
  }

  // Definitions

  private static DefinitionPlan definition(DefinitionChange change, CatalogTable table, string message) {
    auto result = new DefinitionPlan;
    result.change = change;
    result.message = message;
    if (table !is null) {
      result.schema = table.schema;
      result.checks = table.checks;
    }
    return result;
  }

  private void requireNew(string name, Position position) {
    if (name.toLower in _brokenNames) {
      throw new SkippedStatement;
    }
    if (_catalog.contains(name)) {
      throw new BindError(position, "'" ~ name ~ "' exists already");
    }
  }

  private void requireUnused(string name, Position position) {
    const user = _catalog.userOf(name);
    if (user.length) {
      throw new BindError(position, "'" ~ name ~ "' is used by the view '" ~ user ~ "'");
    }
  }

  private StatementPlan bindCreateTable(CreateTableStatement statement) {
    if (statement.ignoresExisting && _catalog.table(statement.name) !is null) {
      return definition(DefinitionChange.none, null, "Table " ~ statement.name ~ " exists already");
    }
    requireNew(statement.name, statement.position);
    auto table = new CatalogTable;
    table.schema = new TableSchema(nextId, statement.name);
    addColumns(table, statement.columns);
    addConstraints(table, statement);
    _catalog.put(table);
    return definition(DefinitionChange.create, table, "Table " ~ statement.name ~ " created");
  }

  private void addColumns(CatalogTable table, const ColumnClause[] columns) {
    foreach (clause; columns) {
      charge(1 + table.schema.columns.length / 8);
      if (table.findColumn(clause.name) != noRow) {
        throw new BindError(clause.position, "Column '" ~ clause.name ~ "' exists already");
      }
      if (table.schema.columns.length >= maxColumns) {
        throw new BindError(clause.position, "The table has too many columns");
      }
      ColumnSchema column;
      column.name = clause.name;
      column.type = bindType(clause.type);
      column.isRequired = clause.isRequired;
      column.isIdentity = clause.isIdentity;
      if (column.isIdentity && (column.type.kind != DataKind.integer || clause.defaultValue !is null)) {
        throw new BindError(clause.position, "An identity column has to be an integer without a default value");
      }
      BoundExpression defaultValue;
      if (clause.defaultValue !is null) {
        if (hasQuery(clause.defaultValue)) {
          throw new BindError(clause.defaultValue.position, "A default value cannot use a query");
        }
        auto source = (() @trusted => cast(Expression) clause.defaultValue)();
        defaultValue = assigned(bind(source, null), column, source.position);
      }
      table.schema.columns ~= column;
      table.defaults ~= defaultValue;
    }
  }

  private void addConstraints(CatalogTable table, CreateTableStatement statement) {
    foreach (ref clause; statement.keys) {
      if (clause.isPrimary && table.primaryColumns.length) {
        throw new BindError(clause.position, "The table has more than one primary key");
      }
      auto columns = columnsOf(table, clause.columns, clause.position);
      if (clause.isPrimary) {
        table.primaryColumns = columns;
        foreach (column; columns) {
          table.schema.columns[column].isRequired = true;
        }
      }
      const suffix = clause.isPrimary ? "_pkey" : "_" ~ clause.columns.join("_") ~ "_key";
      addIndex(table, clause.name.length ? clause.name : table.schema.name ~ suffix, columns, true, true, clause.position);
    }

    auto scope_ = new Scope(null);
    scope_.add(table.schema.name, table.schema.columns);
    foreach (ref clause; statement.checks) {
      if (hasQuery(clause.condition)) {
        throw new BindError(clause.position, "A check cannot use a query");
      }
      const name = clause.name.length ? clause.name
        : table.schema.name ~ "_check" ~ (table.checks.length + 1).to!string;
      table.checks ~= CheckRule(name, bindCondition(clause.condition, scope_, "CHECK"));
    }
    foreach (ref clause; statement.foreignKeys) {
      addForeignKey(table, clause);
    }
  }

  private void addIndex(CatalogTable table, string name, size_t[] columns, bool isUnique, bool isConstraint,
    Position position) {
    if (table.schema.indexes.length >= maxIndexes) {
      throw new BindError(position, "The table has too many indexes");
    }
    chargeDefinition(0);
    bool isTaken = _catalog.tableOfIndex(name) !is null;
    foreach (ref index; table.schema.indexes) {
      isTaken = isTaken || isSameName(index.name, name);
    }
    if (isTaken) {
      throw new BindError(position, "Index or constraint '" ~ name ~ "' exists already");
    }
    table.schema.indexes ~= IndexSchema(nextId, name, columns, isUnique, isConstraint);
  }

  private void addForeignKey(CatalogTable table, ref ForeignKeyClause clause) {
    auto target = isSameName(clause.table, table.schema.name) ? table : findTable(clause.table, clause.position);
    auto columns = columnsOf(table, clause.columns, clause.position);

    // The referenced columns need a unique index
    size_t[] targetColumns;
    if (clause.targetColumns.length) {
      targetColumns = columnsOf(target, clause.targetColumns, clause.position);
    } else if (target.primaryColumns.length) {
      targetColumns = target.primaryColumns;
    } else {
      throw new BindError(clause.position, "Table '" ~ clause.table ~ "' has no primary key");
    }
    if (targetColumns.length != columns.length) {
      throw new BindError(clause.position, "Both sides of a foreign key need the same number of columns");
    }

    ForeignKeySchema key;
    foreach (ref index; target.schema.indexes) {
      if (index.isUnique && isPermutation(index.columns, targetColumns)) {
        // Bring the pairs into the order of the index
        foreach (column; index.columns) {
          foreach (i, candidate; targetColumns) {
            if (candidate == column) {
              key.columns ~= columns[i];
              key.targetColumns ~= column;
            }
          }
        }
        break;
      }
    }
    if (key.columns.length == 0) {
      throw new BindError(clause.position, "The referenced columns have to be the primary key or UNIQUE");
    }
    foreach (i, column; key.columns) {
      const a = table.schema.columns[column].type, b = target.schema.columns[key.targetColumns[i]].type;
      if (a.kind != b.kind) {
        throw new BindError(clause.position, "Column " ~ table.schema.columns[column].name ~ " is of type " ~ a.name
            ~ " but it refers to " ~ b.name);
      }
    }
    key.name = clause.name.length ? clause.name
      : table.schema.name ~ "_" ~ clause.columns.join("_") ~ "_fkey";
    key.target = target.schema.id;
    key.onDelete = clause.onDelete;
    table.schema.foreignKeys ~= key;
    if (!table.schema.indexes.canFind!(index => index.columns == key.columns)) {
      addIndex(table, key.name, key.columns, false, true, clause.position);
    }
  }

  private StatementPlan bindCreateIndex(CreateIndexStatement statement) {
    if (_catalog.tableOfIndex(statement.name) !is null && statement.ignoresExisting) {
      return definition(DefinitionChange.none, null, "Index " ~ statement.name ~ " exists already");
    }
    auto table = findTable(statement.table, statement.position).copy;
    chargeDefinition(table.schema.columns.length);
    addIndex(table, statement.name, columnsOf(table, statement.columns, statement.position), statement.isUnique, false,
      statement.position);
    _catalog.put(table);
    return definition(DefinitionChange.alter, table, "Index " ~ statement.name ~ " created");
  }

  private StatementPlan bindCreateView(CreateViewStatement statement) {
    requireNew(statement.name, statement.position);
    auto plan = bindQuery(statement.query, new Scope(null));
    renamed(plan.columns, statement.columns, statement.position);
    auto view = new CatalogView;
    view.name = statement.name;
    view.columns = statement.columns;
    view.query = statement.query;
    view.uses = _usedNames;
    view.depth = _usedViewDepth;
    _catalog.put(view);
    return definition(DefinitionChange.none, null, "View " ~ statement.name ~ " created");
  }

  private StatementPlan bindDrop(DropStatement statement) {
    const name = statement.name;
    chargeDefinition(0);
    if (statement.target == DropTarget.index) {
      auto table = _catalog.tableOfIndex(name);
      if (table is null) {
        return missing(statement, "Index");
      }
      return dropIndex(table.copy, name, statement.position);
    }
    if (name.toLower in _brokenNames) {
      throw new SkippedStatement;
    }
    if (statement.target == DropTarget.view) {
      if (_catalog.view(name) is null) {
        return missing(statement, "View");
      }
      requireUnused(name, statement.position);
      _catalog.remove(name);
      return definition(DefinitionChange.none, null, "View " ~ name ~ " dropped");
    }

    auto table = _catalog.table(name);
    if (table is null) {
      return missing(statement, "Table");
    }
    requireUnused(name, statement.position);
    foreach (other; _catalog.tables) {
      foreach (ref key; other.schema.foreignKeys) {
        if (key.target == table.schema.id && other !is table) {
          throw new BindError(statement.position, "'" ~ name ~ "' is referenced by the table '" ~ other.schema.name ~ "'");
        }
      }
    }
    _catalog.remove(name);
    return definition(DefinitionChange.drop, table, "Table " ~ name ~ " dropped");
  }

  private static StatementPlan missing(DropStatement statement, string what) {
    if (!statement.ignoresMissing) {
      throw new BindError(statement.position, what ~ " '" ~ statement.name ~ "' does not exist");
    }
    return definition(DefinitionChange.none, null, what ~ " " ~ statement.name ~ " does not exist");
  }

  private StatementPlan dropIndex(CatalogTable table, string name, Position position) {
    IndexSchema[] rest;
    foreach (ref index; table.schema.indexes) {
      if (!isSameName(index.name, name)) {
        rest ~= index;
        continue;
      }
      if (index.isConstraint) {
        throw new BindError(position, "Index '" ~ name ~ "' belongs to a constraint");
      }
      foreach (other; _catalog.tables) {
        foreach (ref key; other.schema.foreignKeys) {
          if ((other.schema.id == table.schema.id && key.columns == index.columns)
            || (key.target == table.schema.id && key.targetColumns == index.columns)) {
            throw new BindError(position, "Index '" ~ name ~ "' is used by the foreign key '" ~ key.name ~ "'");
          }
        }
      }
    }
    table.schema.indexes = rest;
    _catalog.put(table);
    return definition(DefinitionChange.alter, table, "Index " ~ name ~ " dropped");
  }

  private StatementPlan bindAlter(AlterTableStatement statement) {
    auto old = findTable(statement.table, statement.position);
    chargeDefinition(old.schema.columns.length);
    requireUnused(statement.table, statement.position);
    auto table = old.copy;
    BoundExpression[] newValues;
    final switch (statement.action) {
      case AlterAction.addColumn:
        if (statement.addition.foreignKeys.length) {
          throw new BindError(statement.position, "A new column cannot have a foreign key");
        }
        addColumns(table, statement.addition.columns);
        addConstraints(table, statement.addition);
        newValues = table.defaults[$ - 1 .. $];
        break;
      case AlterAction.dropColumn:
        dropColumn(table, statement);
        break;
      case AlterAction.renameColumn:
        const column = columnsOf(table, [statement.name], statement.position)[0];
        const existing = table.findColumn(statement.newName);
        if (existing != noRow && existing != column) {
          throw new BindError(statement.position, "Column '" ~ statement.newName ~ "' exists already");
        }
        table.schema.columns[column].name = statement.newName;
        break;
      case AlterAction.renameTable:
        if (!isSameName(statement.table, statement.newName)) {
          requireNew(statement.newName, statement.position);
        }
        _catalog.remove(statement.table);
        table.schema.name = statement.newName;
    }
    _catalog.put(table);
    auto result = definition(DefinitionChange.alter, table, "Table " ~ statement.table ~ " changed");
    result.newValues = newValues;
    return result;
  }

  private static bool uses(BoundExpression expression, size_t column) {
    auto slot = cast(SlotExpression) expression;
    if (slot !is null && slot.column == column) {
      return true;
    }
    foreach (child; expression.children) {
      if (uses(child, column)) {
        return true;
      }
    }
    return false;
  }

  private void dropColumn(CatalogTable table, AlterTableStatement statement) {
    const column = columnsOf(table, [statement.name], statement.position)[0];

    bool isUsed;
    foreach (ref index; table.schema.indexes) {
      isUsed = isUsed || index.columns.canFind(column);
    }
    foreach (check; table.checks) {
      isUsed = isUsed || uses(check.condition, column);
    }
    if (isUsed) {
      throw new BindError(statement.position, "Column '" ~ statement.name ~ "' is used by an index or a constraint");
    }
    size_t remaining;
    foreach (ref item; table.schema.columns) {
      remaining += !item.isDropped;
    }
    if (remaining == 1) {
      throw new BindError(statement.position, "The table needs at least one column");
    }
    table.schema.columns[column].isDropped = true;
    table.schema.columns[column].isIdentity = false;
    table.defaults[column] = null;
  }
}
