module uim.compilers.sql.ports.gateways.clock;

import std.datetime : SysTime;

@safe:

/// Driven port: current time.
interface IClock {
  SysTime now();
}
