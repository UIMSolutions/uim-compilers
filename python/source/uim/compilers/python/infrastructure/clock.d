module uim.compilers.python.infrastructure.clock;

import std.datetime : Clock, SysTime;
import uim.compilers.python.ports.gateways;

@safe:

/// Clock of the operating system.
final class SystemClock : IClock {
  SysTime now() {
    return Clock.currTime;
  }
}
