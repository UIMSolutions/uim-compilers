import java.util.Comparator;
import java.util.List;

/** Sealed types, records and pattern matching. */
public class Shapes {
  sealed interface Shape permits Circle, Rectangle, Triangle {}

  record Circle(double radius) implements Shape {}

  record Rectangle(double width, double height) implements Shape {
    Rectangle {
      if (width <= 0 || height <= 0) {
        throw new IllegalArgumentException("Sides must be positive: " + width + " x " + height);
      }
    }
  }

  record Triangle(double base, double height) implements Shape {}

  static double area(Shape shape) {
    return switch (shape) {
      case Circle circle -> Math.PI * circle.radius() * circle.radius();
      case Rectangle rectangle -> rectangle.width() * rectangle.height();
      case Triangle triangle -> triangle.base() * triangle.height() / 2;
    };
  }

  static String describe(Shape shape) {
    return switch (shape) {
      case Rectangle r when r.width() == r.height() -> "Square of " + r.width();
      default -> shape.toString();
    };
  }

  public static void main(String[] args) {
    List<Shape> shapes = List.of(new Circle(1), new Rectangle(2, 3), new Rectangle(2, 2), new Triangle(3, 1));
    shapes.stream()
        .sorted(Comparator.comparingDouble(Shapes::area))
        .forEach(shape -> System.out.printf("%-35s %6.2f%n", describe(shape), area(shape)));
    try {
      System.out.println(new Rectangle(0, 1));
    } catch (IllegalArgumentException error) {
      System.out.println(error.getMessage());
    }
  }
}
