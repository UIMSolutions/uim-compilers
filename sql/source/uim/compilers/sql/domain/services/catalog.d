/// Tables and views that exist at the current statement of the compilation.
module uim.compilers.sql.domain.services.catalog;

import std.uni : toLower;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.services.expressions;
import uim.compilers.sql.domain.services.plans;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

/// Names are compared without regard to their case.
bool isSameName(string a, string b) {
  import std.uni : icmp;

  return icmp(a, b) == 0;
}

final class CatalogTable {
  TableSchema schema;
  BoundExpression[] defaults; /// One for every column, null if there is none
  CheckRule[] checks;
  size_t[] primaryColumns;    /// Empty if there is no primary key

  /// Returns `noRow` if there is no such column.
  size_t findColumn(string name) const {
    foreach (i, ref column; schema.columns) {
      if (!column.isDropped && isSameName(column.name, name)) {
        return i;
      }
    }
    return noRow;
  }

  CatalogTable copy() {
    auto result = new CatalogTable;
    result.schema = schema.copy;
    result.defaults = defaults.dup;
    result.checks = checks.dup;
    result.primaryColumns = primaryColumns;
    return result;
  }
}

final class CatalogView {
  string name;
  string[] columns;
  Query query;
  bool[string] uses;  /// Lower case names of tables and views
  StoredQuery plan;   /// Bound query, valid for one version of the catalog
  uint planVersion;
  uint depth;         /// Levels of views below
}

final class Catalog {
  uint version_; /// Changes with every definition

  private CatalogTable[string] _tables;
  private CatalogView[string] _views;

  CatalogTable table(string name) {
    return _tables.get(name.toLower, null);
  }

  CatalogTable tableById(uint id) {
    foreach (table; _tables) {
      if (table.schema.id == id) {
        return table;
      }
    }
    return null;
  }

  CatalogTable[] tables() {
    return _tables.values;
  }

  CatalogView view(string name) {
    return _views.get(name.toLower, null);
  }

  bool contains(string name) {
    return table(name) !is null || view(name) !is null;
  }

  /// Add a table or replace its definition.
  void put(CatalogTable table) {
    _tables[table.schema.name.toLower] = table;
    version_++;
  }

  void put(CatalogView view) {
    _views[view.name.toLower] = view;
    version_++;
  }

  void remove(string name) {
    _tables.remove(name.toLower);
    _views.remove(name.toLower);
    version_++;
  }

  /// Name of a view that uses the table or view, or null.
  string userOf(string name) {
    foreach (view; _views) {
      if (name.toLower in view.uses) {
        return view.name;
      }
    }
    return null;
  }

  /// Find the table with an index.
  CatalogTable tableOfIndex(string name) {
    foreach (table; _tables) {
      foreach (ref index; table.schema.indexes) {
        if (isSameName(index.name, name)) {
          return table;
        }
      }
    }
    return null;
  }
}
