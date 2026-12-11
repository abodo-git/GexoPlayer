#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <dwmapi.h>
#include <windows.h>

#include "flutter_window.h"
#include "start_hidden_flag.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Single instance: if GexoPlayer is already running, bring its window to
  // the front and exit instead of opening a second player.
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, TRUE, L"Local\\GexoPlayerSingleInstance");
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing =
        ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GexoPlayer");
    if (existing != nullptr) {
      // Why this used to do nothing: the app hides to the tray rather than
      // minimising, and a hidden window is not "iconic" - so the old
      // IsIconic/SW_RESTORE pair never fired, and SetForegroundWindow on a
      // window nobody can see does nothing a person can see either. The app
      // looked like it was not responding, which is what the report said.
      //
      // The message is the fix: the running copy shows, restores and focuses
      // itself through its own window manager, so its own idea of whether it
      // is visible stays true and its tray menu keeps saying the right thing.
      // The two calls after it are the fallback for a copy that cannot take the
      // message, because a window that stays invisible is the bug itself.
      ::PostMessageW(existing, kGexoActivateMessage, 0, 0);
      if (!::IsWindowVisible(existing)) {
        ::ShowWindow(existing, ::IsIconic(existing) ? SW_RESTORE : SW_SHOW);
      }
      ::SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // --start-hidden opens in the tray: read here rather than in Dart, because
  // the window's first frame is what shows it and that decision is made before
  // any Dart runs.
  //
  // Read before the move below, and that is not tidiness: the setter takes the
  // vector by value, so the move empties it, and a loop over it afterwards is a
  // loop over nothing. That is what shipped first - the flag was never seen,
  // the window showed itself on its first frame, and the Windows driver called
  // it a pass because it had not yet been made to fail.
  const bool start_hidden = HasStartHiddenFlag(command_line_arguments);

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  if (start_hidden) {
    window.SetStartHidden(true);
  }
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"GexoPlayer", origin, size)) {
    return EXIT_FAILURE;
  }
  // Rounded corners, asked of Windows rather than faked by making the window
  // transparent and clipping it in Flutter: DWM rounds the frame itself, which
  // costs nothing in composition and survives being dragged between monitors
  // with different scaling.
  //
  // DWMWA_WINDOW_CORNER_PREFERENCE is Windows 11 only. On Windows 10 the call
  // fails and the corners stay square, which is the fallback we chose over the
  // transparent route. The values are written out rather than taken from the
  // SDK's enums so the file compiles against an older SDK too.
  {
    const DWORD kCornerPreference = 33;  // DWMWA_WINDOW_CORNER_PREFERENCE
    const int kRound = 2;                // DWMWCP_ROUND
    int preference = kRound;
    ::DwmSetWindowAttribute(window.GetHandle(), kCornerPreference, &preference,
                            sizeof(preference));
  }

  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
