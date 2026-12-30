package dlang;

/** An exception that was thrown by D code. */
public class DException extends RuntimeException {
  public DException() {}
  public DException(String message) { super(message); }
}

/** Base of all classes that stand for a class or struct written in D. */
public abstract class DObject {
  DObject() {}
  public native String toString();
  public native boolean equals(Object other);
  public native int hashCode();
}

/** Only selects the hidden constructor of a class that receives an existing D object. */
final class DHandle {
  private DHandle() {}
}
