/// Entry points of the applications, see the configurations in dub.sdl.
module app;

version (SqlServer) {
  int main(string[] arguments) {
    import uim.compilers.sql.presentation.http.server : serve;

    return serve(arguments);
  }
} else version (SqlCli) {
  int main(string[] arguments) {
    import uim.compilers.sql.presentation.cli : runCommand;

    return runCommand(arguments);
  }
}
