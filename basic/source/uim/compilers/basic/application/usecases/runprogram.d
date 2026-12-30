module uim.compilers.basic.application.usecases.runprogram;

import std.conv : to;
import std.datetime : MonoTime, SysTime;
import uim.compilers.basic.application.dtos;
import uim.compilers.basic.application.services;
import uim.compilers.basic.domain.entities;
import uim.compilers.basic.domain.enumerations;
import uim.compilers.basic.domain.exceptions;
import uim.compilers.basic.domain.services;
import uim.compilers.basic.domain.types;
import uim.compilers.basic.ports.gateways;
import uim.compilers.basic.ports.usecases;

@safe:

/// Compiles a program and runs it in the sandbox.
final class RunProgram : IRunProgram {
  private IClock _clock;

  this(IClock clock) {
    _clock = clock;
  }

  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compileBasic(source);
    RunResult result;
    result.diagnostics = compilation.diagnostics.toDtos;
    if (!compilation.succeeded) {
      result.status = ExecutionStatus.compileError.to!string;
      return result;
    }

    MachineHost host;
    host.write = &console.write;
    host.readLine = &console.readLine;
    host.secondsSinceMidnight = &secondsSinceMidnight;
    host.checkpoint = checkpoint;
    auto machine = VirtualMachine(compilation.bytecode, limits, host);
    const start = MonoTime.currTime;
    ExecutionStatus status;
    try {
      status = machine.run();
    } catch (BasicRuntimeException error) {
      status = cast(LimitExceededException) error ? ExecutionStatus.limitExceeded : ExecutionStatus.runtimeError;
      result.error = error.msg;
      result.errorLine = error.sourceLine;
    }
    result.status = status.to!string;
    result.steps = machine.steps;
    result.milliseconds = (MonoTime.currTime - start).total!"usecs" / 1000.0;
    return result;
  }

  private double secondsSinceMidnight() {
    const now = _clock.now;
    return now.hour * 3600 + now.minute * 60 + now.second + now.fracSecs.total!"msecs" / 1000.0;
  }
}
