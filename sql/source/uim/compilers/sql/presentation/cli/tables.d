module uim.compilers.sql.presentation.cli.tables;

import std.algorithm : canFind, count, max;
import std.array : appender, replace, replicate;
import std.stdio : stderr, stdout;
import uim.compilers.sql.ports.gateways;

/// Prints aligned tables. Messages go to standard error, so that the output only contains data.
final class TableWriter : IResultWriter {
  private string[] _names;
  private bool[] _isNumeric;
  private Cell[][] _rows;

  @trusted void beginTable(const string[] names, const string[] kinds) {
    _names = names.dup;
    _isNumeric = null;
    foreach (kind; kinds) {
      _isNumeric ~= ["integer", "decimal", "double"].canFind(kind);
    }
    _rows = null;
  }

  @safe void writeRow(Cell[] cells) {
    _rows ~= cells;
  }

  @trusted void endTable() {
    stdout.write(formatTable(_names, _isNumeric, _rows));
    stdout.flush();
    _rows = null;
  }

  @trusted void writeMessage(string text) {
    stderr.writeln(text);
  }
}

/// Prints tables as CSV according to RFC 4180, with an empty line between them. NULL is an empty field.
final class CsvWriter : IResultWriter {
  private bool _isFirst = true;

  @trusted void beginTable(const string[] names, const string[] kinds) {
    if (!_isFirst) {
      stdout.writeln();
    }
    _isFirst = false;
    Cell[] cells;
    foreach (name; names) {
      cells ~= Cell(name);
    }
    stdout.write(formatCsv(cells));
  }

  @trusted void writeRow(Cell[] cells) {
    stdout.write(formatCsv(cells));
  }

  @trusted void endTable() {
    stdout.flush();
  }

  @trusted void writeMessage(string text) {
    stderr.writeln(text);
  }
}

@safe:

private string formatCsv(Cell[] cells) {
  import std.string : indexOfAny;

  auto line = appender!string;
  foreach (i, cell; cells) {
    line ~= i ? "," : "";
    if (cell.isNull) {
      continue;
    }
    const text = cell.get;
    // An empty text has quotes to distinguish it from NULL
    line ~= text.length == 0 || text.indexOfAny(",\"\r\n") >= 0 ? `"` ~ text.replace(`"`, `""`) ~ `"` : text;
  }
  line ~= "\r\n";
  return line.data;
}

private string formatTable(const string[] names, const bool[] isNumeric, Cell[][] rows) {
  import std.conv : to;

  static string textOf(Cell cell) {
    return cell.isNull ? "NULL" : cell.get.replace("\r", " ").replace("\n", " ");
  }

  auto widths = new size_t[names.length];
  foreach (i, name; names) {
    widths[i] = name.count;
  }
  foreach (row; rows) {
    foreach (i, cell; row) {
      widths[i] = max(widths[i], textOf(cell).count);
    }
  }

  auto output = appender!string;
  void writeLine(scope string delegate(size_t) @safe text) {
    foreach (i, width; widths) {
      const content = text(i);
      const padding = " ".replicate(width - content.count);
      output ~= i ? " | " : "";
      if (isNumeric[i]) {
        output ~= padding;
        output ~= content;
      } else {
        output ~= content;
        output ~= i + 1 < widths.length ? padding : "";
      }
    }
    output ~= "\n";
  }

  writeLine(i => names[i]);
  foreach (i, width; widths) {
    output ~= i ? "-+-" : "";
    output ~= "-".replicate(width);
  }
  output ~= "\n";
  foreach (row; rows) {
    writeLine(i => textOf(row[i]));
  }
  output ~= "(" ~ rows.length.to!string ~ (rows.length == 1 ? " row)\n" : " rows)\n");
  return output.data;
}

unittest {
  assert(formatTable(["id", "name"], [true, false], [[Cell("1"), Cell("ä")], [Cell("20"), Cell.init]])
    == "id | name\n---+-----\n 1 | ä\n20 | NULL\n(2 rows)\n");
  assert(formatCsv([Cell("a"), Cell.init, Cell(""), Cell("x,\"y\"")]) == "a,,\"\",\"x,\"\"y\"\"\"\r\n");
}
