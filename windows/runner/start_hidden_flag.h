#ifndef RUNNER_START_HIDDEN_FLAG_H_
#define RUNNER_START_HIDDEN_FLAG_H_

#include <algorithm>
#include <string>
#include <vector>

// The launch flag that opens the player straight into the tray.
constexpr char kStartHiddenFlag[] = "--start-hidden";

// Whether this launch asked to start in the tray.
//
// A function rather than a loop at the call site, for a reason the first version
// earned: the loop lived below a std::move that emptied the vector it searched,
// so the flag was never seen, the window showed itself on its first frame, and
// nothing in the program said so. Taking the arguments by const reference means
// a moved-from vector cannot hide inside the parse, and the order the caller
// uses it in is checked by a test rather than remembered.
//
// It is also the one piece of the runner that can be compiled and run without
// Windows: tool/win/start_hidden_flag_test.cpp compiles this header with a
// plain C++ compiler and checks what it answers, including the emptied-vector
// case. That is what keeps the parse correct without a Windows runner.
inline bool HasStartHiddenFlag(const std::vector<std::string>& args) {
  return std::find(args.begin(), args.end(), kStartHiddenFlag) != args.end();
}

#endif  // RUNNER_START_HIDDEN_FLAG_H_
