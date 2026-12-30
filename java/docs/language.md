# Supported Java

A subset of Java 21. A program is a single file with a `public static void main(String[] args)`.
Programs behave like in OpenJDK 21, except for the differences below. The programs in
`data/examples` and `tests/programs` print exactly the same text in both.

## Language

| Topic | Supported |
|---|---|
| Types | all primitive types with their exact overflow and rounding, boxing, arrays, strings, text blocks, `var` |
| Classes | inheritance, abstract classes, interfaces with default, static and private methods, nested, inner, local and anonymous classes, initializer blocks |
| Special classes | enums with bodies, records with compact constructors, sealed types |
| Generics | generic classes and methods, bounds, wildcards, inference, `<>` |
| Functions | lambdas, method and constructor references, variable arguments |
| Statements | all loops, labels, `switch` in both forms, `try` with resources, multi-catch, `finally`, `synchronized` (without effect) |
| Expressions | all operators, `switch` expressions, `instanceof` patterns, type patterns with `when` and `case null` |
| Checks | types, checked exceptions, definite assignment, `final`, unreachable code, exhaustive `switch`, visibility |

## Library

The library is written in Java and part of the compiler, see `library/`.

| Package | Classes |
|---|---|
| `java.lang` | `Object`, `String`, `StringBuilder`, `Math`, the box classes, `System` (`in`, `out`, `err`, clocks, `arraycopy`, `exit`), `Iterable`, `Comparable`, `Runnable`, `Record`, `Enum`, exceptions |
| `java.util` | `ArrayList`, `LinkedList`, `ArrayDeque`, `PriorityQueue`, `Stack`, `HashMap`, `LinkedHashMap`, `TreeMap`, `EnumMap`, `HashSet`, `LinkedHashSet`, `TreeSet`, `Arrays`, `Collections`, `Objects`, `Optional`, `Random`, `Scanner`, `StringJoiner`, `Comparator`, `Iterator` and others |
| `java.util.function` | the common functional interfaces |
| `java.util.stream` | `Stream`, `IntStream`, `LongStream`, `DoubleStream`, `Collectors` |
| `java.io` | `BufferedReader` and `InputStreamReader` for `System.in`, `PrintStream`, `IOException` |

`HashMap` iterates in the same order as in OpenJDK, and `Random` produces the same numbers.

## Differences from OpenJDK

- Assertions are checked by the compiler, but never executed. This is also the default of `java`.
- `System.err` writes to the same output as `System.out`.
- The iteration order of `Set.of` and `Map.of` is the order of the arguments.
- Some messages of exceptions of the library have a different wording.
- Invalid regular expressions throw `IllegalArgumentException` instead of `PatternSyntaxException`,
  and format errors throw `IllegalFormatException` instead of one of its subclasses.
- Regular expressions have no possessive quantifiers, named groups or intersections of classes.
  They are only available in the methods of `String`.
- An exception in a static initializer is not wrapped in an `ExceptionInInitializerError`.
- Values of generic methods are cast at once, so wrong unchecked casts can fail earlier.
- Bounds are not checked for the type arguments of a variable, as in `A<String>` for `class A<T extends Number>`.
- A nested class can use private members that it inherits from another class in the same file without a cast.
- The compiler warns if strings are compared with `==`.

## Not supported

- threads, reflection, files and network
- `BigInteger`, `BigDecimal`, dates, `StringBuffer`, `BitSet`, `Pattern` and `Matcher`
- record patterns, static imports, declarations of annotations, records with variable arguments, `Throwable.addSuppressed`
