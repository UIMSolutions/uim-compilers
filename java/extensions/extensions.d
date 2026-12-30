/**
 * Your own D code for Java programs.
 *
 * The command line and the server compile everything in this directory. Put D modules here, add
 * packages from code.dlang.org as `dependency` to the configurations `cli` and `server` in
 * dub.sdl, and make their functions and types available below. See docs/dlang.md.
 *
 * D code runs outside of the sandbox. The server offers it to everyone who can run programs.
 */
module extensions;

import uim.compilers.java.domain.services.dlibrary : DLibrary;

@safe:

/// Called once at the start.
void addExtensions(DLibrary library) {
  // library.addFunctions!(area, perimeter)("tools.Geometry");
  // library.addModule!(mymodule)("tools.MyModule");
  // library.addType!Account("bank.Account");
}
