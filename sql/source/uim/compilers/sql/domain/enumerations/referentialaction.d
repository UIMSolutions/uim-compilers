module uim.compilers.sql.domain.enumerations.referentialaction;

/// What happens to the referencing rows when a referenced row is deleted.
enum ReferentialAction {
  restrict,
  cascade,
  setNull
}
