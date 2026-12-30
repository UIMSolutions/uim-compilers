module uim.compilers.java.domain.enumerations.modifier;

/// Modifiers of declarations, combined as flags.
enum Modifier : uint {
  none = 0,
  public_ = 1,
  protected_ = 2,
  private_ = 4,
  static_ = 8,
  final_ = 16,
  abstract_ = 32,
  native_ = 64,
  default_ = 128,
  sealed_ = 256,
  nonSealed = 512,
  ignored = 1024,    /// synchronized, volatile, transient and strictfp have no effect here
  override_ = 2048,  /// Has the annotation @Override
  functional = 4096  /// Has the annotation @FunctionalInterface
}
