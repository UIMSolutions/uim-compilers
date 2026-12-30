/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (CobolServer) {
  int main(string[] arguments) {
    import uim.compilers.cobol.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (CobolCli) {
  int main(string[] arguments) {
    import uim.compilers.cobol.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
