/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (BasicServer) {
  int main(string[] arguments) {
    import uim.compilers.basic.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (BasicCli) {
  int main(string[] arguments) {
    import uim.compilers.basic.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
