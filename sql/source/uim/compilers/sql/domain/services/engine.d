module uim.compilers.sql.domain.services.engine;

import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services.compiler;
import uim.compilers.sql.domain.services.session;
import uim.compilers.sql.domain.services.storage;
import uim.compilers.sql.domain.types;

@safe:

/// Runs a compiled script in a new and empty database.
final class Engine {
  private Script _script;
  private Session _session;

  this(Script script, ExecutionLimits limits, EngineHost host) {
    _script = script;
    _session = new Session(limits, host);
  }

  /// Throws: SqlRuntimeException, which ends the script
  void run() {
    auto storage = new Storage(_session);
    foreach (statement; _script.statements) {
      try {
        _session.step();
        statement.execute(_session, storage);
        _session.clearBuffers();
      } catch (SqlRuntimeException error) {
        error.sourceLine = statement.line;
        throw error;
      }
    }
  }

  ulong steps() const {
    return _session.steps;
  }
}
