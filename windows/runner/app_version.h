#ifndef RUNNER_APP_VERSION_H_
#define RUNNER_APP_VERSION_H_

#include <string>

// The app's own name, and the version the running build was made from.
//
// One source: pubspec.yaml's `version:` line. Flutter's Windows build reads it
// and hands it to the runner as the FLUTTER_VERSION compile definition
// (windows/flutter/ephemeral/generated_config.cmake, then
// windows/runner/CMakeLists.txt), which is the same value the exe's own version
// resource carries. So there is no number written here and no second string to
// forget when the version moves - the only way to change what this prints is to
// change pubspec.yaml.
//
// A build that never went through `flutter build windows` has no such
// definition. It says the name alone rather than a version it invented, because
// a made-up version is worse than none: it is a number someone would quote.
#ifndef FLUTTER_VERSION
#define FLUTTER_VERSION ""
#endif

inline std::string GxAppVersion() { return std::string(FLUTTER_VERSION); }

inline std::string GxAppNameAndVersion() {
  const std::string version = GxAppVersion();
  if (version.empty()) return std::string("GexoPlayer");
  return std::string("GexoPlayer ") + version;
}

// The same text as the wide string the menu is drawn in. The version is ASCII
// by construction (digits and dots), so widening it is a cast rather than a
// code-page conversion.
inline std::wstring GxAppNameAndVersionW() {
  const std::string narrow = GxAppNameAndVersion();
  std::wstring wide;
  wide.reserve(narrow.size());
  for (char c : narrow) {
    wide.push_back(static_cast<wchar_t>(static_cast<unsigned char>(c)));
  }
  return wide;
}

#endif  // RUNNER_APP_VERSION_H_
