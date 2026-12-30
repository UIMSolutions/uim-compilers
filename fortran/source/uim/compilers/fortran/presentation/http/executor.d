module uim.compilers.fortran.presentation.http.executor;

version (FortranServer):

import core.time : MonoTime, seconds;
import vibe.core.core : yield;
import vibe.http.common : enforceHTTP;
import vibe.http.status : HTTPStatus;
import uim.compilers.fortran;

@safe:

/// Runs programs for the HTTP adapters without blocking other requests.
final class Executor {
  private Container _container;
  private uint _active;

  this(Container container) {
    _container = container;
  }

  /// Run a program and collect its output.
  RunResult run(string source, string input) {
    const settings = _container.settings;
    enforceHTTP(_active < settings.maxConcurrentRuns, HTTPStatus.serviceUnavailable,
      "Too many programs are running, please try again");
    _active++;
    scope (exit) _active--;

    const deadline = MonoTime.currTime + settings.maxSeconds.seconds;
    auto console = new BufferedConsole(input);
    auto result = _container.runner.run(source, console, settings.limits, {
      if (MonoTime.currTime >= deadline) {
        throw new LimitExceededException("The program ran for too long");
      }
      yield();
    });
    result.output = console.output;
    _container.metrics.countRun(_container.clock.now, result);
    return result;
  }
}
