module uim.compilers.cobol.infrastructure.clock;

import std.datetime : Clock, SysTime;
import uim.compilers.cobol.ports.gateways;

@safe:

/// Clock of the operating system.
final class SystemClock : IClock {
  SysTime now() {
    return Clock.currTime;
  }
}
