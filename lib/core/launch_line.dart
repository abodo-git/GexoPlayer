/// The first line of every run.
///
/// It carries the three things a report needs before anyone can check it: which
/// platform and OS build, what the app was launched with, and where the log
/// itself is. The path is the part that was missing - a person who opens the log
/// by hand had no way to know which folder the rest of the app's files were in,
/// and a report that names the log is worth more than one that describes it.
///
/// What it does not carry, on purpose: the app's own version. There is no
/// build-time constant on the Dart side and this project has no package_info
/// plugin, so a number here would be the pubspec read at run time - which is not
/// possible - or a literal somebody has to remember to bump. A line that says
/// "0.41.0" and is wrong is worse than one that says nothing.
String gxLaunchLine({
  required String os,
  required String osVersion,
  required List<String> args,
  required String logPath,
}) =>
    'start $os $osVersion args=$args log=$logPath';
