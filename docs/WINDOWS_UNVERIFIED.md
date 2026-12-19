# The Windows half is never compiled

The C++ under `windows/runner`, `windows/CMakeLists.txt`, and the Windows port
files `lib/core/tray_windows.dart` and `lib/core/window_windows.dart` are only
built when someone dispatches the workflow by hand with the `package` flag. A push never compiles them. So a mistake in the
runner is not caught by any check: it lands on `main`, stays green, and reaches
his machine as a build that will not build.

That is a property of the build rule, not an oversight. The user's order is
«من دلوقت مفيش بيلد لأي مشروع بدون أمر مباشر مني» - no build of any project
without his direct instruction - and `build.yml` gates every Windows step on
`workflow_dispatch` with `inputs.package` for exactly that reason. The cost of
honouring it is this file: Windows-only breakage has to be found by reading.

## Fixed and driven on a real desktop: a second launch while the first is in the tray

This was the one known Windows defect, and it is closed. The record stays here
because the way it was closed is the pattern for the next one.

`windows/runner/main.cpp` holds the single-instance guard: a named mutex, and if
it already exists, `FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GexoPlayer")`
and then exit. The window class and the title were right, so the lookup found the
first instance. What it did next did nothing: a window hidden to the tray is
neither iconic nor visible, so `IsIconic` was false, no restore happened, and
`SetForegroundWindow` on a hidden window shows nobody anything. The second launch
exited having done nothing a person could see.

The fix, applied in 131843f and 2f2d0e3 (2026-12-11): the running copy is told to
come back rather than moved around from outside. `main.cpp` posts
`kGexoActivateMessage` (`WM_APP + 0x11`, declared in `flutter_window.h`) to the
existing window; `flutter_window.cpp` handles it and invokes `activate` on the
`gexo/activate` channel; the Dart side listens on that channel
(`lib/core/second_launch.dart`) and brings the window back with the app's own
logic, so the tray state and the tray menu stay true. The two Win32 calls after
the post are a fallback for a copy that cannot take the message.

It is not a read-only claim. `windows-verify.yml` builds the runner on
`windows-latest` and `tool/win/verify-second-launch.ps1` drives a real second
launch on a real desktop, settling ten seconds first so the app's startup cannot
be credited to the second launch. That job ran green on 2026-12-11 (runs
48900965912 and 48901827979, branch `win-verify`), which is the same day the fix
landed. `windows-verify.yml` is triggered only by pushes to that branch, so a
push to `main` still compiles nothing - which is the rest of this file's point.

## What a compile-only job would be, and what it would cost

Not enabled. Recorded so the decision is a decision and not a rediscovery.

- **Where.** A separate workflow, `windows-compile.yml`, on `push` to `main` and
  on `pull_request`. Separate on purpose: `build.yml` is the one that packages,
  and nothing about packaging should become reachable by a push.
- **What it runs.** `actions/checkout`, `subosito/flutter-action` pinned to
  3.50.2 (the same pin the test job uses, so the compiler does not float under
  the code), `flutter pub get`, `flutter build windows --release`. Then it stops.
  No `Compress-Archive`, no Inno Setup, no `upload-artifact`, no release, and
  `permissions: contents: read` so it cannot write anything even by mistake.
- **What it would catch.** Anything that stops `windows/runner` or the Windows
  port files compiling or linking: the class of breakage this file exists
  because of.
- **What it would not catch.** Anything that only fails at run time - the tray
  icon, SMTC delivery, the single-instance behaviour above. Those stay on the
  device pass whatever the job says.
- **What it costs.** The `windows` job that does the whole thing - build, zip,
  Inno Setup, engine report - ran 4m35s on run 48025206096 (started 09:05:06Z,
  completed 09:09:41Z, read from the jobs API). A compile-only job is a strict
  subset of that, so it is minutes, not tens of minutes. GitHub bills Windows
  runners at twice the Linux rate, so each push costs roughly double the wall
  time in billed minutes.
- **Why it is not on.** It still builds the app, and his order is no build
  without his instruction. The question was put to him and has not been
  answered. Do not enable it on the strength of this document; if he says yes,
  the shape above is the one to use, and the answer belongs in this file next to
  the job.
