/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (FortranServer) {
  int main(string[] arguments) {
    import uim.compilers.fortran.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (FortranCli) {
  int main(string[] arguments) {
    import uim.compilers.fortran.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
