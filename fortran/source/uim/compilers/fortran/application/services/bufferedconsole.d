module uim.compilers.fortran.application.services.bufferedconsole;

import std.array : Appender;
import std.string : lineSplitter;
import uim.compilers.fortran.ports.gateways;

@safe:

/// Console with prepared input that collects the output, used by the HTTP adapters.
final class BufferedConsole : IConsole {
  private Appender!string _output;
  private string[] _lines;

  this(string input) {
    foreach (line; input.lineSplitter) {
      _lines ~= line;
    }
  }

  void write(const(char)[] text) {
    _output ~= text;
  }

  /// Echoes the line, so that the output looks like a terminal session.
  bool readLine(out string line) {
    if (_lines.length == 0) {
      return false;
    }
    line = _lines[0];
    _lines = _lines[1 .. $];
    _output ~= line;
    _output ~= '\n';
    return true;
  }

  string output() const {
    return _output.data;
  }
}

unittest {
  auto console = new BufferedConsole("a\r\nb");
  string line;
  assert(console.readLine(line) && line == "a");
  console.write("x");
  assert(console.readLine(line) && line == "b");
  assert(!console.readLine(line));
  assert(console.output == "a\nxb\n");
}
