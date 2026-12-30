module uim.compilers.fortran.ports.gateways.console;

@safe:

/// Driven port: the screen and keyboard of a running program.
interface IConsole {
  void write(const(char)[] text);

  /// Read one line without its line ending. Returns false at the end of the input.
  bool readLine(out string line);
}
