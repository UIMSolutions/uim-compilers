# Using D code and libraries

COBOL programs can call functions written in D. The functions are compiled into
the application, so any D library that dub can build is usable.

## Calling

```cobol
01 MESSAGE-TEXT PIC X(80).
01 CHECKSUM     PIC X(64).
01 DISTANCE     PIC 9(5)V99.

CALL "SHA256" USING MESSAGE-TEXT RETURNING CHECKSUM
    ON EXCEPTION DISPLAY "failed"
END-CALL
COMPUTE DISTANCE = FUNCTION HYPOT(3 4)
```

- `FUNCTION` works for functions with a result that do not change their arguments.
- `CALL` works for all functions. `GIVING` means the same as `RETURNING`.
- `ref` and `out` parameters change the data item, unless it is passed `BY CONTENT`.
- An exception in D runs `ON EXCEPTION`. Without it, the program stops with the message.
- The number and the types of the arguments are checked when compiling.

`uim-cobol functions` lists what is available. The default functions come from
Phobos: `BASE64-DECODE BASE64-ENCODE CBRT CRC32 GCD HYPOT SHA256 URL-ENCODE`.

## Adding your own functions

Edit `source/uim/compilers/cobol/extensions.d` and build the application again:

```d
library.add(externalFunction!((string name) => "Hello " ~ name)("GREET"));
```

To use another D library, add it to `dub.sdl` (`dependency "..." version="..."`)
and import it in `extensions.d`.

An application that uses this package as a library does not need to change it:

```d
import uim.compilers.cobol;

int taxOf(int cents) @safe { return cents * 19 / 100; }

auto library = defaultLibrary.add(externalFunction!taxOf("TAX-OF"));
auto runner = new RunProgram(new SystemClock, library);
```

`Container`, `runCommand` and `serve` accept a library as well.

## Types

| D type | COBOL argument | COBOL result |
|---|---|---|
| Integers, `bool` | Number without decimals in the range of the type | Number |
| `float`, `double`, `real` | Number, about 15 digits | Number, 15 digits |
| `Decimal` | Number, exact | Number, exact |
| `string`, `const(char)[]`, `dstring`, `const(dchar)[]` | Text, trailing blanks of data items are removed. Numbers in the usual notation, such as `-1.5` | Text |

Other types such as arrays and structures need a small wrapper function. Use a
lambda to select an overload or an instance of a template.

## Security

- Programs can only call registered functions. They cannot load or compile D code.
- Functions have to be `@safe` or `@trusted`. Check `@trusted` code carefully.
- Everyone who can run programs can call every function. Do not register access
  to files, processes or secrets in a public service.
- Only exceptions are handled. An `Error`, such as a failed `assert` or an invalid array
  index, ends the whole application. Check the arguments and throw an exception instead.
- The limits for time and memory cannot interrupt a D function. Calls are only
  counted as steps according to the length of their texts.
