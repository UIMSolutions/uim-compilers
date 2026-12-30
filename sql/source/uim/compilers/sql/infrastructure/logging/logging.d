module uim.compilers.sql.infrastructure.logging.logging;

version (SqlServer):

import vibe.core.log : LogLevel, setLogLevel;

@safe:

/// Apply the configured level to the vibe.d logger, which writes to the console.
void configureLogging(string level) {
  switch (level) {
    case "debug": setLogLevel(LogLevel.debugV); break;
    case "warn": setLogLevel(LogLevel.warn); break;
    case "error": setLogLevel(LogLevel.error); break;
    default: setLogLevel(LogLevel.info);
  }
}
