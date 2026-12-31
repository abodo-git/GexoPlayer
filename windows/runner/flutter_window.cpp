#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <shellapi.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "app_version.h"
#include "tray_menu.h"

namespace {

// The tray menu's labels arrive as UTF-8 from Dart and are drawn with the wide
// Windows API. Arabic is the language this app is written for, so a label is
// not something to pass through a narrow-character call and hope.
std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int length = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                         static_cast<int>(utf8.size()),
                                         nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      &wide[0], length);
  return wide;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // The other end of GxSecondLaunch in lib/core/second_launch.dart. The name
  // and the method are written there too, and a Dart test reads this file and
  // fails if the two drift apart: a channel whose ends disagree is silent, and
  // silence is the defect this feature fixes.
  activate_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "gexo/activate",
          &flutter::StandardMethodCodec::GetInstance());

  // The other end of the tray menu in lib/core/tray_windows.dart: the icon's
  // right click asks for this window instead of the system's grey menu, and a
  // chosen row comes back as an id. The name and both method names are written
  // in that file too, and a Dart test reads this file so the two cannot drift.
  // The other end of gxAppChannel in lib/core/app_info.dart: the version this
  // build was made from, and a URL handed to the shell. The version is
  // FLUTTER_VERSION, the same definition the menu's footer reads, so the About
  // card cannot disagree with the menu it was opened from.
  app_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "gexo/app",
      &flutter::StandardMethodCodec::GetInstance());
  app_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "version") {
          result->Success(flutter::EncodableValue(GxAppVersion()));
          return;
        }
        if (call.method_name() == "open") {
          const auto* arguments =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!arguments) {
            result->Error("bad_args", "open needs a map");
            return;
          }
          auto url_it = arguments->find(flutter::EncodableValue("url"));
          if (url_it == arguments->end()) {
            result->Error("bad_args", "open needs a url");
            return;
          }
          const auto* url = std::get_if<std::string>(&url_it->second);
          if (!url) {
            result->Error("bad_args", "the url is not a string");
            return;
          }
          const std::wstring wide = Utf16FromUtf8(*url);
          const HINSTANCE opened =
              wide.empty() ? nullptr
                           : ShellExecuteW(nullptr, L"open", wide.c_str(),
                                           nullptr, nullptr, SW_SHOWNORMAL);
          result->Success(flutter::EncodableValue(
              reinterpret_cast<INT_PTR>(opened) > 32));
          return;
        }
        result->NotImplemented();
      });

  tray_menu_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "gexo/tray_menu",
          &flutter::StandardMethodCodec::GetInstance());
  tray_menu_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "hide") {
          TrayMenu::Hide();
          result->Success();
          return;
        }
        if (call.method_name() != "show") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (!arguments) {
          result->Error("bad_args", "the tray menu needs a map");
          return;
        }
        std::vector<GxTrayMenuRow> rows;
        auto rows_it = arguments->find(flutter::EncodableValue("rows"));
        if (rows_it != arguments->end()) {
          if (const auto* list =
                  std::get_if<flutter::EncodableList>(&rows_it->second)) {
            for (const auto& entry : *list) {
              const auto* row = std::get_if<flutter::EncodableMap>(&entry);
              if (!row) continue;
              GxTrayMenuRow parsed;
              auto id = row->find(flutter::EncodableValue("id"));
              if (id != row->end()) {
                if (const auto* value = std::get_if<int32_t>(&id->second)) {
                  parsed.id = *value;
                } else if (const auto* wide =
                               std::get_if<int64_t>(&id->second)) {
                  parsed.id = static_cast<int>(*wide);
                }
              }
              auto label = row->find(flutter::EncodableValue("label"));
              if (label != row->end()) {
                if (const auto* value =
                        std::get_if<std::string>(&label->second)) {
                  parsed.label = Utf16FromUtf8(*value);
                }
              }
              auto glyph = row->find(flutter::EncodableValue("glyph"));
              if (glyph != row->end()) {
                if (const auto* value =
                        std::get_if<std::string>(&glyph->second)) {
                  parsed.glyph = Utf16FromUtf8(*value);
                }
              }
              auto divider = row->find(flutter::EncodableValue("divider"));
              if (divider != row->end()) {
                if (const auto* value = std::get_if<bool>(&divider->second)) {
                  parsed.divider_before = *value;
                }
              }
              rows.push_back(std::move(parsed));
            }
          }
        }
        GxTrayMenuStyle style;
        auto read_colour = [arguments](const char* key,
                                       COLORREF fallback) -> COLORREF {
          auto it = arguments->find(flutter::EncodableValue(key));
          if (it == arguments->end()) return fallback;
          const auto* value = std::get_if<int64_t>(&it->second);
          if (!value) return fallback;
          const uint32_t argb = static_cast<uint32_t>(*value);
          return RGB((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF);
        };
        style.background = read_colour("background", style.background);
        style.text = read_colour("text", style.text);
        style.hover = read_colour("hover", style.hover);
        style.divider = read_colour("divider", style.divider);
        style.quiet = read_colour("quiet", style.quiet);
        auto rtl_it = arguments->find(flutter::EncodableValue("rtl"));
        if (rtl_it != arguments->end()) {
          if (const auto* value = std::get_if<bool>(&rtl_it->second)) {
            style.rtl = *value;
          }
        }
        auto scale_it = arguments->find(flutter::EncodableValue("textScale"));
        if (scale_it != arguments->end()) {
          if (const auto* value = std::get_if<double>(&scale_it->second)) {
            style.text_scale_percent =
                static_cast<int>(*value * 100.0 + 0.5);
          }
        }
        auto channel = tray_menu_channel_.get();
        const bool shown = TrayMenu::Show(
            GetHandle(), std::move(rows), style, [channel](int id) {
              if (channel) {
                channel->InvokeMethod(
                    "selected",
                    std::make_unique<flutter::EncodableValue>(id));
              }
            });
        result->Success(flutter::EncodableValue(shown));
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // A launch that asked for the tray never shows the window at all: showing
    // it and hiding it again would be a flash of a window the person did not
    // ask for.
    if (!start_hidden_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // A menu left open over a window that is going away is a stray window.
  TrayMenu::Hide();
  tray_menu_channel_ = nullptr;
  activate_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case kGexoActivateMessage:
      // A second launch found this window. Dart answers by showing, restoring
      // and focusing it - one message, so the app that is already running is
      // the app that comes up.
      if (activate_channel_) {
        activate_channel_->InvokeMethod("activate", nullptr);
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
