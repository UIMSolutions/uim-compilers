module uim.compilers.fortran.infrastructure.configuration.loader;

version (FortranApp):

import std.file : exists, readText;
import std.string : endsWith;
import uim.foundation.json : JSONType, JSONValue;
import uim.foundation.yaml : parseYaml;
import uim.compilers.fortran.domain.exceptions;
import uim.compilers.fortran.infrastructure.configuration.settings;

@safe:

enum defaultConfigurationFile = "config/default.yaml";

/**
 * Load the settings: built-in defaults, then the file, then the environment.
 *
 * Params:
 *   file = YAML or JSON file. If null, the default file is used when it exists.
 *   environment = environment variables
 */
Settings loadSettings(string file, const string[string] environment) {
  Settings settings;
  if (file.length == 0 && defaultConfigurationFile.exists) {
    file = defaultConfigurationFile;
  }
  if (file.length) {
    if (!file.exists) {
      throw new ValidationException("The configuration file " ~ file ~ " does not exist");
    }
    applyDocument(settings, readText(file), file.endsWith(".json"));
  }
  foreach (variable; environmentVariables) {
    if (auto value = variable[0] in environment) {
      settings.set(variable[1], *value);
    }
  }
  settings.validate();
  return settings;
}

private void applyDocument(ref Settings settings, string text, bool isJson) {
  import std.json : parseJSON;

  JSONValue document;
  try {
    document = isJson ? parseJSON(text) : (() @trusted => parseYaml(text))();
  } catch (Exception error) {
    throw new ValidationException("The configuration file is not valid: " ~ error.msg);
  }
  apply(settings, null, document);
}

private void apply(ref Settings settings, string key, JSONValue value) {
  if (value.type == JSONType.object) {
    foreach (name, child; (() @trusted => value.object)()) {
      apply(settings, key.length ? key ~ "." ~ name : name, child);
    }
  } else if (value.type == JSONType.string) {
    settings.set(key, value.str);
  } else {
    settings.set(key, value.toString);
  }
}
