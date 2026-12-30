module uim.compilers.fortran.application.usecases.runprogram;

import std.conv : to;
import std.datetime : MonoTime, SysTime;
import uim.compilers.fortran.application.dtos;
import uim.compilers.fortran.application.services;
import uim.compilers.fortran.domain.entities;
import uim.compilers.fortran.domain.enumerations;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.domain.services;
import uim.compilers.fortran.domain.types;
import uim.compilers.fortran.ports.gateways;
import uim.compilers.fortran.ports.usecases;

@safe:

/// Compiles a program and runs it in the sandbox.
final class RunProgram : IRunProgram {
  private IClock _clock;

  this(IClock clock) {
    _clock = clock;
  }

  RunResult run(string source, IConsole console, ExecutionLimits limits, void delegate() @safe checkpoint = null) {
    Program.validateSource(source);
    auto compilation = compileFortran(source);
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
    } catch (FortranRuntimeException error) {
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
