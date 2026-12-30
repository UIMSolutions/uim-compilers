module uim.compilers.cobol.ports.gateways.clock;

import std.datetime : SysTime;

@safe:

/// Driven port: current time.
interface IClock {
  SysTime now();
}
