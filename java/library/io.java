package java.io;

public class PrintStream {
  private native void write(String text, boolean endsLine);

  public void println() { write("", true); }
  public void println(Object value) { write(value == null ? "null" : value.toString(), true); }
  public void println(String value) { write(value, true); }
  public void println(char[] value) { write(String.valueOf(value), true); }
  public void println(boolean value) { write("" + value, true); }
  public void println(char value) { write("" + value, true); }
  public void println(int value) { write("" + value, true); }
  public void println(long value) { write("" + value, true); }
  public void println(float value) { write("" + value, true); }
  public void println(double value) { write("" + value, true); }
  public void print(Object value) { write(value == null ? "null" : value.toString(), false); }
  public void print(String value) { write(value, false); }
  public void print(char[] value) { write(String.valueOf(value), false); }
  public void print(boolean value) { write("" + value, false); }
  public void print(char value) { write("" + value, false); }
  public void print(int value) { write("" + value, false); }
  public void print(long value) { write("" + value, false); }
  public void print(float value) { write("" + value, false); }
  public void print(double value) { write("" + value, false); }
  public PrintStream printf(String format, Object... arguments) {
    write(String.format(format, arguments), false);
    return this;
  }
  public PrintStream format(String format, Object... arguments) { return printf(format, arguments); }
  public void flush() {}
}

public class InputStream {
  // The next line, or null at the end of the input
  native String readText();
  public void close() {}
}

public class InputStreamReader {
  InputStream stream;
  public InputStreamReader(InputStream stream) { this.stream = stream; }
}

public class BufferedReader implements AutoCloseable {
  private InputStream stream;
  public BufferedReader(InputStreamReader reader) { stream = reader.stream; }
  public String readLine() throws IOException { return stream.readText(); }
  public void close() throws IOException {}
}

public interface Closeable extends AutoCloseable {
  void close() throws IOException;
}

public interface Serializable {}

public class IOException extends Exception {
  public IOException() {}
  public IOException(String message) { super(message); }
  public IOException(String message, Throwable cause) { super(message, cause); }
  public IOException(Throwable cause) { super(cause); }
}

public class FileNotFoundException extends IOException {
  public FileNotFoundException() {}
  public FileNotFoundException(String message) { super(message); }
}

public class UncheckedIOException extends RuntimeException {
  public UncheckedIOException(String message, IOException cause) { super(message, cause); }
  public UncheckedIOException(IOException cause) { super(cause); }
}
