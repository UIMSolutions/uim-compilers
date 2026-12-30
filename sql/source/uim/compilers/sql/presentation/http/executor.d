module uim.compilers.sql.presentation.http.executor;

version (SqlServer):

import core.time : MonoTime, seconds;
import vibe.core.core : yield;
import vibe.http.common : enforceHTTP;
import vibe.http.status : HTTPStatus;
import uim.compilers.sql;

@safe:

/// Runs programs for the HTTP adapters without blocking other requests.
final class Executor {
  private Container _container;
  private uint _active;

  this(Container container) {
    _container = container;
  }

  /// Run a program and collect its results.
  RunResult run(string source) {
    const settings = _container.settings;
    enforceHTTP(_active < settings.maxConcurrentRuns, HTTPStatus.serviceUnavailable,
      "Too many programs are running, please try again");
    _active++;
    scope (exit) _active--;

    const deadline = MonoTime.currTime + settings.maxSeconds.seconds;
    auto collector = new ResultCollector;
    auto result = _container.runner.run(source, collector, settings.limits, {
      if (MonoTime.currTime >= deadline) {
        throw new LimitExceededException("The script ran for too long");
      }
      yield();
    });
    result.results = collector.results;
    _container.metrics.countRun(_container.clock.now, result);
    return result;
  }
}
