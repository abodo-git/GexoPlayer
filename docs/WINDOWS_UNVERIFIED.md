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

## Known, not compiled: a second launch does nothing when the first is in the tray

`windows/runner/main.cpp` holds the single-instance guard: a named mutex, and if
it already exists, `FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GexoPlayer")`
then `IsIconic` / `SW_RESTORE` / `SetForegroundWindow`, then exit.

The window class is right (`kWindowClassName` in `windows/runner/win32_window.cpp`
is that exact string) and the title is the one `window.Create` is given, so the
lookup finds the first instance. The gap is what happens next: a window hidden to
the tray is neither iconic nor visible. `IsIconic` is false, so nothing restores
it, and `SetForegroundWindow` on a hidden window does not show it. The second
launch exits having done nothing anyone can see.

The fix is one branch, using only Win32 calls that file already uses:

```cpp
if (existing != nullptr) {
  if (!::IsWindowVisible(existing)) ::ShowWindow(existing, SW_SHOW);
  if (::IsIconic(existing)) ::ShowWindow(existing, SW_RESTORE);
  ::SetForegroundWindow(existing);
}
```

It is written out here rather than applied because nothing in CI would compile
it. An unverified edit to the runner is the one kind of change that can break his
build silently, which is worse than a second launch that looks like it did
nothing.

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
