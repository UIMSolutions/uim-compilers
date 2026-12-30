module uim.compilers.java.application.usecases.runprogram;

import std.conv : to;
import std.datetime : MonoTime, SysTime;
import uim.compilers.java.application.dtos;
import uim.compilers.java.application.services;
import uim.compilers.java.domain.entities;
import uim.compilers.java.domain.enumerations;
import uim.compilers.java.domain.exceptions;
import uim.compilers.java.domain.services;
import uim.compilers.java.domain.types;
import uim.compilers.java.ports.gateways;
import uim.compilers.java.ports.usecases;

@safe:

/// Compiles a program and runs it in the sandbox.
final class RunProgram : IRunProgram {
  private IClock _clock;
  private DLibrary _library;

  /// The library with D code is optional.
  this(IClock clock, DLibrary library = null) {
    _clock = clock;
    _library = library;
  }

  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compileJava(source, _library);
    RunResult result;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (!compilation.succeeded) {
      result.status = ExecutionStatus.compileError.to!string;
      return result;
    }

    MachineHost host;
    host.write = &console.write;
    host.readLine = &console.readLine;
    host.secondsSinceEpoch = &secondsSinceEpoch;
    host.checkpoint = checkpoint;
    host.library = _library;
    auto machine = new VirtualMachine(compilation.bytecode, limits, host);
    const start = MonoTime.currTime;
    ExecutionStatus status;
    try {
      status = machine.run();
    } catch (JavaRuntimeException error) {
      status = cast(LimitExceededException) error ? ExecutionStatus.limitExceeded : ExecutionStatus.runtimeError;
      result.error = error.msg;
      result.errorLine = error.sourceLine;
    }
    result.status = status.to!string;
    result.steps = machine.steps;
    result.milliseconds = (MonoTime.currTime - start).total!"usecs" / 1000.0;
    return result;
  }

  private double secondsSinceEpoch() {
    const now = _clock.now;
    return now.toUnixTime + now.fracSecs.total!"usecs" / 1_000_000.0;
  }
}
