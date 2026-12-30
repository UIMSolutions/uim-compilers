module uim.compilers.sql.application.usecases.runprogram;

import std.algorithm : map;
import std.array : array;
import std.conv : to;
import std.datetime : MonoTime;
import uim.compilers.sql.application.dtos;
import uim.compilers.sql.application.services;
import uim.compilers.sql.domain.entities;
import uim.compilers.sql.domain.enumerations;
import uim.compilers.sql.domain.exceptions;
import uim.compilers.sql.domain.services;
import uim.compilers.sql.domain.types;
import uim.compilers.sql.ports.gateways;
import uim.compilers.sql.ports.usecases;

@safe:

/// Compiles a script and runs it in a new database.
final class RunProgram : IRunProgram {
  private IClock _clock;

  this(IClock clock) {
    _clock = clock;
  }

  RunResult run(string source, IResultWriter writer, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compileSql(source);
    RunResult result;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (!compilation.succeeded) {
      result.status = ExecutionStatus.compileError.to!string;
      return result;
    }

    EngineHost host;
    host.beginResult = (const ResultColumn[] columns) {
      writer.beginTable(columns.map!(c => c.name).array, columns.map!(c => c.kind.nameOf).array);
    };
    host.writeRow = &writer.writeRow;
    host.endResult = &writer.endTable;
    host.writeMessage = &writer.writeMessage;
    host.now = &_clock.now;
    host.checkpoint = checkpoint;
    auto engine = new Engine(compilation.script, limits, host);
    const start = MonoTime.currTime;
    auto status = ExecutionStatus.completed;
    try {
      engine.run();
    } catch (SqlRuntimeException error) {
      status = cast(LimitExceededException) error ? ExecutionStatus.limitExceeded : ExecutionStatus.runtimeError;
      result.error = error.msg;
      result.errorLine = error.sourceLine;
    }
    result.status = status.to!string;
    result.steps = engine.steps;
    result.milliseconds = (MonoTime.currTime - start).total!"usecs" / 1000.0;
    return result;
  }
}
