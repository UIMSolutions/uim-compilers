module uim.compilers.python.application.usecases.runprogram;

import std.conv : to;
import std.datetime : MonoTime, SysTime;
import uim.compilers.python.application.dtos;
import uim.compilers.python.application.services;
import uim.compilers.python.domain.entities;
import uim.compilers.python.domain.enumerations;
import uim.compilers.python.domain.exceptions;
import uim.compilers.python.domain.services;
import uim.compilers.python.domain.types;
import uim.compilers.python.ports.gateways;
import uim.compilers.python.ports.usecases;

@safe:

/// Compiles a program and runs it in the sandbox.
final class RunProgram : IRunProgram {
  private IClock _clock;

  this(IClock clock) {
    _clock = clock;
  }

  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compilePython(source);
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
    auto machine = new VirtualMachine(compilation.bytecode, limits, host);
    const start = MonoTime.currTime;
    ExecutionStatus status;
    try {
      status = machine.run();
    } catch (PythonRuntimeException error) {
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
