module uim.compilers.cobol.domain.enumerations.systemvalue;

/// Sources of an ACCEPT statement.
enum SystemValue {
  none,      /// The console
  date,      /// YYMMDD
  longDate,  /// YYYYMMDD
  day,       /// YYDDD
  longDay,   /// YYYYDDD
  dayOfWeek, /// 1 for Monday
  time       /// HHMMSSCC
}
