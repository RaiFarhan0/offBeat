#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr int kHotkeyPlayPause = 9001;
constexpr int kHotkeyNextTrack = 9002;
constexpr int kHotkeyPrevTrack = 9003;
constexpr int kHotkeyStop = 9004;
constexpr DWORD kDwmUseImmersiveDarkMode = 20;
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
  SetupDesktopChannel();
  RegisterMediaHotkeys();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  UnregisterMediaHotkeys();
  desktop_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

std::wstring FlutterWindow::Utf8ToWide(const std::string& str) {
  if (str.empty()) return L"";
  const int size_needed = ::MultiByteToWideChar(
      CP_UTF8, 0, str.data(), static_cast<int>(str.size()), nullptr, 0);
  if (size_needed <= 0) return L"";
  std::wstring out(static_cast<size_t>(size_needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, str.data(), static_cast<int>(str.size()),
                        out.data(), size_needed);
  return out;
}

void FlutterWindow::SetupDesktopChannel() {
  desktop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.offbeat.offbeat/windows_desktop",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (call.method_name() == "setWindowTitle") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args && hwnd) {
            auto it = args->find(flutter::EncodableValue("title"));
            if (it != args->end()) {
              if (const auto* title = std::get_if<std::string>(&it->second)) {
                const std::wstring wide = Utf8ToWide(*title);
                if (!wide.empty()) {
                  ::SetWindowTextW(hwnd, wide.c_str());
                }
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "setDarkTitleBar") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args && hwnd) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* enabled = std::get_if<bool>(&it->second)) {
                BOOL dark = *enabled ? TRUE : FALSE;
                ::DwmSetWindowAttribute(hwnd, kDwmUseImmersiveDarkMode, &dark,
                                        sizeof(dark));
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::RegisterMediaHotkeys() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  ::RegisterHotKey(hwnd, kHotkeyPlayPause, MOD_NOREPEAT, VK_MEDIA_PLAY_PAUSE);
  ::RegisterHotKey(hwnd, kHotkeyNextTrack, MOD_NOREPEAT, VK_MEDIA_NEXT_TRACK);
  ::RegisterHotKey(hwnd, kHotkeyPrevTrack, MOD_NOREPEAT, VK_MEDIA_PREV_TRACK);
  ::RegisterHotKey(hwnd, kHotkeyStop, MOD_NOREPEAT, VK_MEDIA_STOP);
}

void FlutterWindow::UnregisterMediaHotkeys() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  ::UnregisterHotKey(hwnd, kHotkeyPlayPause);
  ::UnregisterHotKey(hwnd, kHotkeyNextTrack);
  ::UnregisterHotKey(hwnd, kHotkeyPrevTrack);
  ::UnregisterHotKey(hwnd, kHotkeyStop);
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
    case WM_HOTKEY: {
      if (desktop_channel_) {
        std::string action;
        switch (static_cast<int>(wparam)) {
          case kHotkeyPlayPause:
            action = "play_pause";
            break;
          case kHotkeyNextTrack:
            action = "next";
            break;
          case kHotkeyPrevTrack:
            action = "prev";
            break;
          case kHotkeyStop:
            action = "stop";
            break;
          default:
            break;
        }
        if (!action.empty()) {
          desktop_channel_->InvokeMethod(action, nullptr);
          return 0;
        }
      }
      break;
    }
    case WM_APPCOMMAND: {
      if (desktop_channel_) {
        const auto cmd = GET_APPCOMMAND_LPARAM(lparam);
        std::string action;
        switch (cmd) {
          case APPCOMMAND_MEDIA_PLAY_PAUSE:
            action = "play_pause";
            break;
          case APPCOMMAND_MEDIA_PLAY:
            action = "play";
            break;
          case APPCOMMAND_MEDIA_PAUSE:
            action = "pause";
            break;
          case APPCOMMAND_MEDIA_NEXTTRACK:
            action = "next";
            break;
          case APPCOMMAND_MEDIA_PREVIOUSTRACK:
            action = "prev";
            break;
          case APPCOMMAND_MEDIA_STOP:
            action = "stop";
            break;
          default:
            break;
        }
        if (!action.empty()) {
          desktop_channel_->InvokeMethod(action, nullptr);
          return TRUE;
        }
      }
      break;
    }
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
