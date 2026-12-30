module uim.compilers.java.infrastructure.clock;

import std.datetime : Clock, SysTime;
import uim.compilers.java.ports.gateways;

@safe:

/// Clock of the operating system.
final class SystemClock : IClock {
  SysTime now() {
    return Clock.currTime;
  }
}
