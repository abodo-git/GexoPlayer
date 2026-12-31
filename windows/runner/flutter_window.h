#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// The message a second launch posts to the copy that is already running.
// WM_APP is the range a program is allowed to put its own messages in; the
// number is shared with main.cpp, which is the only sender, and with
// FlutterWindow::MessageHandler, which is the only receiver.
constexpr UINT kGexoActivateMessage = WM_APP + 0x11;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Open straight to the tray: the window is never shown, rather than shown on
  // the first frame and hidden a moment later, which would flash.
  void SetStartHidden(bool start_hidden) { start_hidden_ = start_hidden; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // Whether this launch asked to open in the tray (--start-hidden).
  bool start_hidden_ = false;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // The channel a second launch arrives on. Dart listens on it and puts the
  // window back on screen through its own window manager, so the app's own
  // idea of whether it is visible stays true.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      activate_channel_;

  // The tray icon's menu, drawn by tray_menu.cpp. The other end is in
  // lib/core/tray_windows.dart, and a Dart test reads this file so the channel
  // name cannot drift from the one written there.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_menu_channel_;
  // The other end of gxAppChannel in lib/core/app_info.dart: the app's own
  // facts, answered by the runner so the About card and the menu's footer read
  // one version from one source.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> app_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
