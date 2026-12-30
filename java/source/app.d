/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (JavaServer) {
  int main(string[] arguments) {
    import uim.compilers.java.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (JavaCli) {
  int main(string[] arguments) {
    import uim.compilers.java.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
