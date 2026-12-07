#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <dwmapi.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Single instance: if GexoPlayer is already running, bring its window to
  // the front and exit instead of opening a second player.
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, TRUE, L"Local\\GexoPlayerSingleInstance");
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GexoPlayer");
    if (existing != nullptr) {
      if (::IsIconic(existing)) ::ShowWindow(existing, SW_RESTORE);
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

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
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
