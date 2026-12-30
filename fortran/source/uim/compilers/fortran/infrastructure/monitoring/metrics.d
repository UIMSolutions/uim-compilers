module uim.compilers.fortran.infrastructure.monitoring.metrics;

import std.array : appender;
import std.datetime : SysTime;
import std.format : formattedWrite;
import uim.compilers.fortran.application.dtos;

@safe:

/// Entry of the recent log.
struct RunRecord {
  SysTime time;
  string status;
  ulong steps;
  double milliseconds;
}

/// Counts requests and runs, and remembers the latest runs.
final class Metrics {
  enum recentCount = 20;

  private ulong[int] _responses;
  private ulong[string] _runs;
  private ulong _steps;
  private RunRecord[] _recent;

  void countResponse(int status) {
    _responses[status / 100]++;
  }

  void countRun(SysTime time, const RunResult result) {
    _runs[result.status]++;
    _steps += result.steps;
    _recent = RunRecord(time, result.status, result.steps, result.milliseconds) ~ _recent;
    if (_recent.length > recentCount) {
      _recent = _recent[0 .. recentCount];
    }
  }

  /// Latest runs, newest first.
  const(RunRecord)[] recent() const {
    return _recent;
  }

  ulong runs(string status) const {
    return _runs.get(status, 0);
  }

  ulong runs() const {
    ulong total;
    foreach (count; _runs) {
      total += count;
    }
    return total;
  }

  ulong steps() const {
    return _steps;
  }

  /// Prometheus text format
  string toPrometheus() const {
    auto output = appender!string;
    output ~= "# TYPE fortran_http_responses_total counter\n";
    foreach (status, count; _responses) {
      output.formattedWrite("fortran_http_responses_total{class=\"%sxx\"} %s\n", status, count);
    }
    output ~= "# TYPE fortran_runs_total counter\n";
    foreach (status, count; _runs) {
      output.formattedWrite("fortran_runs_total{status=\"%s\"} %s\n", status, count);
    }
    output.formattedWrite("# TYPE fortran_steps_total counter\nfortran_steps_total %s\n", _steps);
    return output.data;
  }
}
