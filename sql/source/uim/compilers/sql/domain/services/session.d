/// State of a running script.
module uim.compilers.sql.domain.services.session;

import std.datetime : SysTime;
import std.typecons : Nullable;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.calendar;
import uim.compilers.sql.domain.services.table;
import uim.compilers.sql.domain.types;

@safe:

/// Column of a result
struct ResultColumn {
  string name;
  DataKind kind;
}

/// Connection to the outside world. Every member except `now` is optional.
struct EngineHost {
  void delegate(const ResultColumn[] columns) @safe beginResult;
  void delegate(Nullable!string[] cells) @safe writeRow; /// NULL is a null cell
  void delegate() @safe endResult;
  void delegate(string text) @safe writeMessage;         /// Outcome of a statement without a result
  SysTime delegate() @safe now;
  void delegate() @safe checkpoint; /// Called regularly, may throw a LimitExceededException
}

/// Counts resources and keeps the data of one run.
final class Session {
  private enum checkInterval = 16_384;

  const ExecutionLimits limits;
  EngineHost host;
  Table[uint] tables;
  Value now; /// Timestamp at the start of the script

  /// Results of queries that are only calculated once per statement
  const(Value)[][][uint] buffers;
  bool[RowKey][uint] sets;
  Value[uint] scalars;

  private ulong _steps;
  private ulong _nextCheck = checkInterval;
  private size_t _cells;
  private size_t _bufferedCells;
  private size_t _outputBytes;

  this(ExecutionLimits limits, EngineHost host) {
    this.limits = limits;
    this.host = host;
    if (host.now !is null) {
      now = timestampOf(host.now());
    }
  }

  ulong steps() const {
    return _steps;
  }

  void step(ulong count = 1) {
    _steps += count;
    if (_steps > limits.maxSteps) {
      throw new LimitExceededException("The script needs too many steps");
    }
    if (_steps >= _nextCheck) {
      _nextCheck = _steps + checkInterval;
      if (host.checkpoint !is null) {
        host.checkpoint();
      }
    }
  }

  /// Reserve memory for a row that is kept. Returns its size for `release`.
  size_t hold(const(Value)[] row) {
    return hold(sizeOf(row));
  }

  static size_t sizeOf(const(Value)[] row) {
    size_t cells = row.length + 1;
    foreach (ref value; row) {
      cells += value.text.length / Value.sizeof;
    }
    return cells;
  }

  size_t hold(size_t cells) {
    _cells += cells;
    if (_cells > limits.maxCells) {
      throw new LimitExceededException("The script uses too much memory");
    }
    return cells;
  }

  void release(size_t cells) {
    _cells -= cells;
  }

  /// Reserve memory for a row that is kept until `clearBuffers`.
  void holdBuffered(const(Value)[] row) {
    _bufferedCells += hold(row);
  }

  size_t cells() const {
    return _cells;
  }

  /// Check the length of a text before it is created.
  void checkLength(ulong bytes) {
    if (bytes > limits.maxTextBytes) {
      throw new LimitExceededException("A text is too long");
    }
    step(bytes / 256);
  }

  void countOutput(size_t bytes) {
    _outputBytes += bytes;
    if (_outputBytes > limits.maxOutputBytes) {
      throw new LimitExceededException("The results are too large");
    }
  }

  /// Forget the buffered results of the last statement.
  void clearBuffers() {
    buffers = null;
    sets = null;
    scalars = null;
    release(_bufferedCells);
    _bufferedCells = 0;
  }
}

/// Current rows of a running query. Expressions read them by level, slot and column.
final class Frame {
  Session session;
  Frame outer;              /// Query around a subquery
  const(Value)[][] tuples;  /// One row for every table of the query
  size_t rowId;             /// Position of the last row that was read from a table

  this(Session session, Frame outer, size_t slots) {
    this.session = session;
    this.outer = outer;
    tuples = new const(Value)[][slots];
  }
}
