/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (PythonServer) {
  int main(string[] arguments) {
    import uim.compilers.python.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (PythonCli) {
  int main(string[] arguments) {
    import uim.compilers.python.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
