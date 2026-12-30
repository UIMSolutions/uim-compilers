module uim.compilers.fortran.presentation.cli.terminal;

import std.stdio : File, stdin, stdout;
import std.string : chomp;
import uim.compilers.fortran.ports.gateways;

/// Console connected to standard input and output.
final class TerminalConsole : IConsole {
  @trusted void write(const(char)[] text) {
    stdout.rawWrite(text);
    stdout.flush();
  }

  @trusted bool readLine(out string line) {
    line = stdin.readln();
    if (line is null) {
      return false;
    }
    line = line.chomp;
    return true;
  }
}
