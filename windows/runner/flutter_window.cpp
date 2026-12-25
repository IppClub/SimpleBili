#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <wincrypt.h>

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::optional<std::string> Base64Encode(const BYTE* data, DWORD len) {
  if (!data || len == 0) {
    return std::string();
  }
  DWORD out_len = 0;
  if (!CryptBinaryToStringA(data, len,
                            CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr,
                            &out_len)) {
    return std::nullopt;
  }
  std::string encoded(out_len, '\0');
  if (!CryptBinaryToStringA(data, len,
                            CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF,
                            encoded.data(), &out_len)) {
    return std::nullopt;
  }
  while (!encoded.empty() && encoded.back() == '\0') {
    encoded.pop_back();
  }
  return encoded;
}

std::optional<std::vector<BYTE>> Base64Decode(const std::string& encoded) {
  if (encoded.empty()) {
    return std::vector<BYTE>();
  }
  DWORD out_len = 0;
  if (!CryptStringToBinaryA(encoded.c_str(),
                            static_cast<DWORD>(encoded.size()),
                            CRYPT_STRING_BASE64, nullptr, &out_len, nullptr,
                            nullptr)) {
    return std::nullopt;
  }
  std::vector<BYTE> decoded(out_len);
  if (!CryptStringToBinaryA(encoded.c_str(),
                            static_cast<DWORD>(encoded.size()),
                            CRYPT_STRING_BASE64, decoded.data(), &out_len,
                            nullptr, nullptr)) {
    return std::nullopt;
  }
  return decoded;
}

std::optional<std::string> ProtectUtf8String(const std::string& plain) {
  DATA_BLOB input_blob{};
  input_blob.pbData =
      reinterpret_cast<BYTE*>(const_cast<char*>(plain.data()));
  input_blob.cbData = static_cast<DWORD>(plain.size());

  DATA_BLOB output_blob{};
  if (!CryptProtectData(&input_blob, L"SimpleBili", nullptr, nullptr, nullptr,
                        CRYPTPROTECT_UI_FORBIDDEN, &output_blob)) {
    return std::nullopt;
  }

  auto encoded = Base64Encode(output_blob.pbData, output_blob.cbData);
  LocalFree(output_blob.pbData);
  return encoded;
}

std::optional<std::string> UnprotectUtf8String(const std::string& cipher_b64) {
  auto decoded = Base64Decode(cipher_b64);
  if (!decoded.has_value()) {
    return std::nullopt;
  }

  DATA_BLOB input_blob{};
  input_blob.pbData = decoded->data();
  input_blob.cbData = static_cast<DWORD>(decoded->size());

  DATA_BLOB output_blob{};
  if (!CryptUnprotectData(&input_blob, nullptr, nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output_blob)) {
    return std::nullopt;
  }

  std::string plain(reinterpret_cast<const char*>(output_blob.pbData),
                    output_blob.cbData);
  SecureZeroMemory(output_blob.pbData, output_blob.cbData);
  LocalFree(output_blob.pbData);
  return plain;
}

int ReadIntArg(const flutter::EncodableMap& map, const char* key,
               int fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return fallback;
  }
  if (const auto* int_val = std::get_if<int32_t>(&it->second)) {
    return *int_val;
  }
  if (const auto* int64_val = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*int64_val);
  }
  if (const auto* double_val = std::get_if<double>(&it->second)) {
    return static_cast<int>(*double_val);
  }
  return fallback;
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
  SetupDesktopChannel();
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

void FlutterWindow::SetupDesktopChannel() {
  desktop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "simple_bili/desktop",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "protectString") {
          const auto* plain = std::get_if<std::string>(call.arguments());
          if (!plain) {
            result->Error("INVALID_ARGS", "Expected string argument");
            return;
          }
          auto encrypted = ProtectUtf8String(*plain);
          if (!encrypted.has_value()) {
            result->Error("DPAPI_ERROR", "CryptProtectData failed");
            return;
          }
          result->Success(flutter::EncodableValue(*encrypted));
        } else if (method == "unprotectString") {
          const auto* cipher = std::get_if<std::string>(call.arguments());
          if (!cipher) {
            result->Error("INVALID_ARGS", "Expected string argument");
            return;
          }
          auto decrypted = UnprotectUtf8String(*cipher);
          if (!decrypted.has_value()) {
            result->Error("DPAPI_ERROR", "CryptUnprotectData failed");
            return;
          }
          result->Success(flutter::EncodableValue(*decrypted));
        } else if (method == "setFullscreen") {
          const auto* fullscreen = std::get_if<bool>(call.arguments());
          if (!fullscreen) {
            result->Error("INVALID_ARGS", "Expected bool argument");
            return;
          }
          SetFullscreen(*fullscreen);
          result->Success(flutter::EncodableValue(is_fullscreen_));
        } else if (method == "setAlwaysOnTop") {
          const auto* on_top = std::get_if<bool>(call.arguments());
          if (!on_top) {
            result->Error("INVALID_ARGS", "Expected bool argument");
            return;
          }
          SetAlwaysOnTop(*on_top);
          result->Success(flutter::EncodableValue(*on_top));
        } else if (method == "getWindowBounds") {
          result->Success(flutter::EncodableValue(GetWindowBounds()));
        } else if (method == "setWindowBounds") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("INVALID_ARGS", "Expected map argument");
            return;
          }
          int x = ReadIntArg(*args, "x", 100);
          int y = ReadIntArg(*args, "y", 100);
          int width = ReadIntArg(*args, "width", 1280);
          int height = ReadIntArg(*args, "height", 720);
          SetWindowBounds(x, y, width, height);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::SetFullscreen(bool fullscreen) {
  HWND hwnd = GetHandle();
  if (!hwnd || is_fullscreen_ == fullscreen) {
    return;
  }

  if (fullscreen) {
    saved_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(hwnd, &saved_placement_);
    saved_style_ = GetWindowLong(hwnd, GWL_STYLE);
    saved_ex_style_ = GetWindowLong(hwnd, GWL_EXSTYLE);

    MONITORINFO mi{};
    mi.cbSize = sizeof(MONITORINFO);
    HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    if (GetMonitorInfo(monitor, &mi)) {
      SetWindowLong(hwnd, GWL_STYLE,
                    saved_style_ & ~(WS_CAPTION | WS_THICKFRAME));
      SetWindowLong(hwnd, GWL_EXSTYLE,
                    saved_ex_style_ & ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE |
                                        WS_EX_CLIENTEDGE | WS_EX_STATICEDGE));
      SetWindowPos(hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                   mi.rcMonitor.right - mi.rcMonitor.left,
                   mi.rcMonitor.bottom - mi.rcMonitor.top,
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
      is_fullscreen_ = true;
    }
  } else {
    SetWindowLong(hwnd, GWL_STYLE, saved_style_);
    SetWindowLong(hwnd, GWL_EXSTYLE, saved_ex_style_);
    SetWindowPlacement(hwnd, &saved_placement_);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
    is_fullscreen_ = false;
  }
}

void FlutterWindow::SetAlwaysOnTop(bool always_on_top) {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  SetWindowPos(hwnd, always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

flutter::EncodableMap FlutterWindow::GetWindowBounds() {
  flutter::EncodableMap map;
  HWND hwnd = GetHandle();
  if (!hwnd || is_fullscreen_) {
    return map;
  }
  WINDOWPLACEMENT wp{};
  wp.length = sizeof(WINDOWPLACEMENT);
  if (GetWindowPlacement(hwnd, &wp)) {
    const RECT& r = wp.rcNormalPosition;
    map[flutter::EncodableValue("x")] = flutter::EncodableValue(int32_t(r.left));
    map[flutter::EncodableValue("y")] = flutter::EncodableValue(int32_t(r.top));
    map[flutter::EncodableValue("width")] =
        flutter::EncodableValue(int32_t(r.right - r.left));
    map[flutter::EncodableValue("height")] =
        flutter::EncodableValue(int32_t(r.bottom - r.top));
  }
  return map;
}

void FlutterWindow::SetWindowBounds(int x, int y, int width, int height) {
  HWND hwnd = GetHandle();
  if (!hwnd || is_fullscreen_) {
    return;
  }
  if (width < 480 || height < 360) {
    return;
  }
  POINT pt{x + width / 2, y + height / 2};
  HMONITOR monitor = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(MONITORINFO);
  if (GetMonitorInfo(monitor, &mi)) {
    int max_w = mi.rcWork.right - mi.rcWork.left;
    int max_h = mi.rcWork.bottom - mi.rcWork.top;
    if (width > max_w) width = max_w;
    if (height > max_h) height = max_h;
    if (x < mi.rcWork.left) x = mi.rcWork.left;
    if (y < mi.rcWork.top) y = mi.rcWork.top;
    if (x + width > mi.rcWork.right) x = mi.rcWork.right - width;
    if (y + height > mi.rcWork.bottom) y = mi.rcWork.bottom - height;
  }
  SetWindowPos(hwnd, nullptr, x, y, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE);
}

void FlutterWindow::OnDestroy() {
  desktop_channel_ = nullptr;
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
