module uim.compilers.cobol.ports.gateways.functionlibrary;

import uim.compilers.cobol.domain.types.external;

@safe:

/// Driven port: D functions that COBOL programs may call.
interface IFunctionLibrary {
  /// The names are unique. The result must not change while a program is compiled or running.
  ExternalFunction[] functions();
}
