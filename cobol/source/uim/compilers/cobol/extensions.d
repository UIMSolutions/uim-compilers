/// The place for your own D code. See docs/dlang.md.
module uim.compilers.cobol.extensions;

import uim.compilers.cobol.infrastructure.libraries;

@safe:

/**
 * Functions of the command line and the server.
 *
 * Add your own D functions here, and dependencies of other D libraries to dub.sdl:
 *
 * ---
 * library.add(externalFunction!((string name) => "Hello " ~ name)("GREET"));
 * ---
 */
FunctionLibrary defaultLibrary() {
  auto library = new FunctionLibrary;
  library.addStandardFunctions();
  return library;
}
