/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (JavaApp):

import extensions : addExtensions;
import uim.compilers.java;

private DLibrary createLibrary() {
  auto library = createPhobosLibrary();
  addExtensions(library);
  return library;
}

version (JavaServer) {
  int main(string[] arguments) {
    import uim.compilers.java.presentation.http.server : serve;

    return serve(arguments, createLibrary());
  }
} else version (JavaCli) {
  int main(string[] arguments) {
    import uim.compilers.java.presentation.cli : runCommand;

    return runCommand(arguments, createLibrary());
  }
}
