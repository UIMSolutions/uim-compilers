import java.util.Scanner;

/** Asks for a name and greets. */
public class Hello {
  public static void main(String[] args) {
    Scanner scanner = new Scanner(System.in);
    System.out.print("What is your name? ");
    String name = scanner.nextLine().trim();
    if (name.isEmpty()) {
      name = "world";
    }
    System.out.println("Hello, " + Character.toUpperCase(name.charAt(0)) + name.substring(1) + "!");
  }
}
