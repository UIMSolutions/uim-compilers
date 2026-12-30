module uim.compilers.cobol.application.usecases.runprogram;

import std.conv : to;
import std.datetime : MonoTime, SysTime;
import uim.compilers.cobol.application.dtos;
import uim.compilers.cobol.application.services;
import uim.compilers.cobol.domain.entities;
import uim.compilers.cobol.domain.enumerations;
import uim.compilers.cobol.domain.exceptions;
import uim.compilers.cobol.domain.services;
import uim.compilers.cobol.domain.types;
import uim.compilers.cobol.ports.gateways;
import uim.compilers.cobol.ports.usecases;

@safe:

/// Compiles a program and runs it in the sandbox.
final class RunProgram : IRunProgram {
  private IClock _clock;
  private IFunctionLibrary _library;

  /// Params: library = D functions for the programs, may be null
  this(IClock clock, IFunctionLibrary library = null) {
    _library = library;
    _clock = clock;
  }

  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compileCobol(source, _library is null ? null : _library.functions);
    RunResult result;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (!compilation.succeeded) {
      result.status = ExecutionStatus.compileError.to!string;
      return result;
    }

    MachineHost host;
    host.write = &console.write;
    host.readLine = &console.readLine;
    host.now = &_clock.now;
    host.checkpoint = checkpoint;
    auto machine = VirtualMachine(compilation.bytecode, limits, host);
    const start = MonoTime.currTime;
    ExecutionStatus status;
    try {
      status = machine.run();
    } catch (CobolRuntimeException error) {
      status = cast(LimitExceededException) error ? ExecutionStatus.limitExceeded : ExecutionStatus.runtimeError;
      result.error = error.msg;
      result.errorLine = error.sourceLine;
    }
    result.status = status.to!string;
    result.steps = machine.steps;
    result.milliseconds = (MonoTime.currTime - start).total!"usecs" / 1000.0;
    return result;
  }
}
