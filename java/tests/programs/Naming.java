/** Names of anonymous and local classes. */
public class Naming {
  interface I { default void p() { System.out.println(getClass().getName()); } }
  enum E implements I { A { }, B { public void p() { new I() {}.p(); System.out.println(getClass() + " " + getDeclaringClass()); } } }
  static class N { void f() { new I() { void q() { new I() {}.p(); } { q(); } }.p(); class L implements I {} new L().p(); new Object() { void z() { class L implements I {} new L().p(); } }.z(); } void g() { class L implements I {} new L().p(); } }
  public static void main(String[] a) { new I() {}.p(); new I() {}.p(); E.A.p(); E.B.p(); new N().f(); new N().g(); }
}
