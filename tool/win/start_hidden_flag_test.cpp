// The start-hidden parse, compiled and run by any C++ compiler.
//
// The rest of the Windows runner needs Windows headers and cannot be built here,
// but this is the piece that was wrong once already: the flag was searched for
// in a vector that a std::move had emptied. So it is a function in its own
// header, and this checks what it answers - including the emptied-vector case,
// which is the defect written down as a test.
#include <cstdio>
#include <string>
#include <utility>
#include <vector>

#include "start_hidden_flag.h"

int main() {
  int failures = 0;
  auto check = [&failures](const char* what, bool got, bool want) {
    if (got == want) {
      std::printf("ok %s: %s\n", what, got ? "true" : "false");
    } else {
      std::printf("FAIL %s: got %s, wanted %s\n", what, got ? "true" : "false",
                  want ? "true" : "false");
      ++failures;
    }
  };

  const std::vector<std::string> flag_alone = {"--start-hidden"};
  const std::vector<std::string> flag_after_a_file = {"song.mp3",
                                                      "--start-hidden"};
  const std::vector<std::string> no_flag = {"song.mp3"};
  const std::vector<std::string> no_arguments;

  check("the flag on its own", HasStartHiddenFlag(flag_alone), true);
  check("the flag after a file", HasStartHiddenFlag(flag_after_a_file), true);
  check("no flag", HasStartHiddenFlag(no_flag), false);
  check("no arguments at all", HasStartHiddenFlag(no_arguments), false);

  // The defect, as a test: a vector that has been moved from is empty, so the
  // parse has to happen before the move. If this ever starts answering true,
  // the language changed and the comment above is stale.
  std::vector<std::string> moved_from = {"--start-hidden"};
  std::vector<std::string> moved_to = std::move(moved_from);
  check("a moved-from vector", HasStartHiddenFlag(moved_from), false);
  check("the vector it moved to", HasStartHiddenFlag(moved_to), true);

  if (failures == 0) {
    std::printf("all start-hidden parse answers are right\n");
    return 0;
  }
  std::printf("%d answer(s) wrong\n", failures);
  return 1;
}
