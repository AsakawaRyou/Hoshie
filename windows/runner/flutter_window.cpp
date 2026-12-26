#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.UI.Notifications.h>
#include "flutter_window.h"

#include <map>
#include <optional>
#include <shlobj.h>
#include <commctrl.h>
#include <shellapi.h>
#include <winrt/base.h>
#include <dwmapi.h>
#include <wincrypt.h>
#include <flutter_windows.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
// Explorer targets the child Flutter view covering the whole client area.
LRESULT CALLBACK FileDropProc(HWND view, UINT message, WPARAM wparam,
                                LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
  if (message == WM_DROPFILES) {
    const auto drop = reinterpret_cast<HDROP>(wparam);
    std::wstring path;
    if (::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0) == 1) {
      const UINT length = ::DragQueryFileW(drop, 0, nullptr, 0);
      path.resize(length + 1);
      path.resize(::DragQueryFileW(drop, 0, path.data(), length + 1));
    }
    ::DragFinish(drop);
    using Value = flutter::EncodableValue;
    flutter::MethodChannel<Value> channel(
        reinterpret_cast<flutter::BinaryMessenger*>(data), "hoshie/files",
        &flutter::StandardMethodCodec::GetInstance());
    channel.InvokeMethod("drop", std::make_unique<Value>(winrt::to_string(path)));
    return 0;
  }
  if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(view, FileDropProc, id);
  }
  return ::DefSubclassProc(view, message, wparam, lparam);
}

constexpr UINT kToastTap = WM_APP + 83;

constexpr UINT kToastClosed = WM_APP + 84;
// Keep the WinRT objects alive for click callbacks. Only the window thread
// touches this collection, including cleanup after dismissal or failure.
std::map<WPARAM, winrt::Windows::UI::Notifications::ToastNotification> toasts;

// Windows reads the attribution icon separately from the toast body.
void RegisterNotificationIcon(const std::wstring& path) {
  constexpr auto key = L"Software\\Classes\\AppUserModelId\\Hoshie";
  const auto put = [key](LPCWSTR name, const std::wstring& value) {
    const auto size = static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t));
    return ::RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ, value.c_str(), size);
  };
  put(L"DisplayName", L"Hoshie");
  put(L"IconUri", path);
  put(L"IconBackgroundColor", L"transparent");

  // Refresh the existing shortcut even when a new build was unpacked elsewhere.
  PWSTR programs = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr, &programs))) return;
  const std::wstring shortcut = std::wstring(programs) + L"\\Hoshie.lnk";
  ::CoTaskMemFree(programs);
  winrt::com_ptr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(link.put())))) return;
  auto file = link.try_as<IPersistFile>();
  wchar_t exe[MAX_PATH]{};
  const auto count = ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (file && count && count < MAX_PATH &&
      SUCCEEDED(file->Load(shortcut.c_str(), STGM_READWRITE)) &&
      SUCCEEDED(link->SetPath(exe)) && SUCCEEDED(link->SetIconLocation(exe, 0))) {
    file->Save(shortcut.c_str(), TRUE);
  }
}

void ShowToast(HWND window, const flutter::EncodableList& args) {
  using namespace winrt::Windows::UI::Notifications;
  winrt::Windows::Data::Xml::Dom::XmlDocument xml;
  xml.LoadXml(LR"(<toast><visual><binding template="ToastGeneric"><text>Hoshie</text><text/></binding></visual></toast>)");
  xml.GetElementsByTagName(L"text").Item(1).InnerText(
      winrt::to_hstring(std::get<std::string>(args[0])));
  const auto day = static_cast<WPARAM>(args[1].LongValue());
  const auto order = static_cast<LPARAM>(args[2].LongValue());
  ToastNotification toast(xml);
  static WPARAM sequence = 0;
  const auto id = ++sequence;
  const auto release = [window, id](auto&&, auto&&) {
    ::PostMessage(window, kToastClosed, id, 0);
  };
  toast.Dismissed(release);
  toast.Failed(release);
  toast.Activated([window, id, day, order](auto&&, auto&&) {
    ::PostMessage(window, kToastTap, day, order);
    ::PostMessage(window, kToastClosed, id, 0);
  });
  ToastNotificationManager::CreateToastNotifier(L"Hoshie").Show(toast);
  toasts.emplace(id, toast);
}

// Use the PNG embedded in the runner's own icon group, so a regenerated
// Windows icon updates both the system caption and the Flutter sidebar.
std::vector<uint8_t> AppIcon() {
  HMODULE module = ::GetModuleHandle(nullptr);
  auto group = ::FindResource(module, MAKEINTRESOURCE(IDI_APP_ICON), RT_GROUP_ICON);
  if (!group) return {};
  auto data = static_cast<BYTE*>(::LockResource(::LoadResource(module, group)));
  if (!data) return {};
  const int id = ::LookupIconIdFromDirectoryEx(data, TRUE, 256, 256, LR_DEFAULTCOLOR);
  auto image = ::FindResource(module, MAKEINTRESOURCE(id), RT_ICON);
  if (!image) return {};
  auto bytes = static_cast<BYTE*>(::LockResource(::LoadResource(module, image)));
  if (!bytes) return {};
  return std::vector<uint8_t>(bytes, bytes + ::SizeofResource(module, image));
}

// Keep native caption hit testing, system menu and Snap Layouts. Older
// Windows builds ignore the unsupported DWM attributes.
void StyleCaption(HWND window, const flutter::EncodableList& args) {
  const BOOL dark = std::get<bool>(args[0]);
  const bool contrast = std::get<bool>(args[1]);
  auto color = [&](size_t index) -> COLORREF {
    if (contrast) return 0xFFFFFFFF;
    const int rgb = std::get<int32_t>(args[index]);
    return RGB((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
  };
  const COLORREF background = color(2);
  const COLORREF text = color(3);
  const COLORREF border = color(4);
  const DWORD corners = 2;  // DWMWCP_ROUND
  ::DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));
  ::DwmSetWindowAttribute(window, DWMWA_WINDOW_CORNER_PREFERENCE, &corners, sizeof(corners));
  ::DwmSetWindowAttribute(window, DWMWA_CAPTION_COLOR, &background, sizeof(background));
  ::DwmSetWindowAttribute(window, DWMWA_TEXT_COLOR, &text, sizeof(text));
  ::DwmSetWindowAttribute(window, DWMWA_BORDER_COLOR, &border, sizeof(border));
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool maximized,
                             bool start_hidden)
    : project_(project), maximized_(maximized), start_hidden_(start_hidden) {}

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
  desktop_.Attach(GetHandle());
  desktop_.RefreshTray();
  flutter::MethodChannel<flutter::EncodableValue> window_channel(
      flutter_controller_->engine()->messenger(), "hoshie/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "desktopOptions") {
      using Value = flutter::EncodableValue;
      result->Success(Value(flutter::EncodableList{
          Value(DesktopBehavior::LoginEnabled()),
          Value(DesktopBehavior::Preference(L"LoginToTray")),
          Value(DesktopBehavior::Preference(L"CloseToTray"))}));
      return;
    }
    if (call.method_name() == "setDesktopOption") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      bool ok = false;
      if (args && args->size() == 2) {
        const auto* index = std::get_if<int32_t>(&(*args)[0]);
        const auto* enabled = std::get_if<bool>(&(*args)[1]);
        if (index && enabled) {
          if (*index == 0) ok = DesktopBehavior::SetLogin(*enabled);
          if (*index == 1) ok = DesktopBehavior::SetPreference(L"LoginToTray", *enabled);
          if (*index == 2) ok = DesktopBehavior::SetPreference(L"CloseToTray", *enabled);
        }
      }
      if (ok) desktop_.RefreshTray();
      result->Success(flutter::EncodableValue(ok));
      return;
    }
    if (call.method_name() == "trayLabels") {
      const auto* labels = std::get_if<flutter::EncodableList>(call.arguments());
      if (labels && labels->size() == 2) {
        desktop_.Labels(winrt::to_hstring(std::get<std::string>((*labels)[0])).c_str(),
                        winrt::to_hstring(std::get<std::string>((*labels)[1])).c_str());
      }
      result->Success();
      return;
    }
    if (call.method_name() == "restart") {
      const bool ok = !quitting_ && DesktopBehavior::Restart();
      result->Success(flutter::EncodableValue(ok));
      if (ok) ::PostMessageW(GetHandle(), DesktopBehavior::kQuit, 0, 0);
      return;
    }
    if (call.method_name() == "protectCloud" ||
        call.method_name() == "unprotectCloud") {
      const auto* bytes = std::get_if<std::vector<uint8_t>>(call.arguments());
      if (!bytes || bytes->empty() || bytes->size() > MAXDWORD) {
        result->Error("arguments", "Invalid cloud data");
        return;
      }
      DATA_BLOB source{static_cast<DWORD>(bytes->size()),
                       const_cast<BYTE*>(bytes->data())};
      DATA_BLOB output{};
      const BOOL ok = call.method_name() == "protectCloud"
          ? ::CryptProtectData(&source, L"Hoshie cloud settings", nullptr,
                               nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)
          : ::CryptUnprotectData(&source, nullptr, nullptr, nullptr, nullptr,
                                 CRYPTPROTECT_UI_FORBIDDEN, &output);
      if (!ok) {
        result->Error("dpapi", "Windows could not access cloud settings");
        return;
      }
      result->Success(flutter::EncodableValue(std::vector<uint8_t>(
          output.pbData, output.pbData + output.cbData)));
      ::SecureZeroMemory(output.pbData, output.cbData);
      ::LocalFree(output.pbData);
      return;
    }
    if (call.method_name() == "notificationIcon") {
      const auto* path = std::get_if<std::string>(call.arguments());
      if (!path) {
        result->Error("arguments", "Missing notification icon");
        return;
      }
      RegisterNotificationIcon(winrt::to_hstring(*path).c_str());
      result->Success();
      return;
    }
    if (call.method_name() == "showToast") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      if (!args || args->size() != 3) {
        result->Error("arguments", "Invalid toast");
        return;
      }
      try {
        ShowToast(GetHandle(), *args);
        result->Success();
      } catch (...) {
        result->Error("toast", "Windows could not show the notification");
      }
      return;
    }
    if (call.method_name() == "appIcon") {
      result->Success(flutter::EncodableValue(AppIcon()));
      return;
    }
    if (call.method_name() == "styleCaption") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      if (!args || args->size() != 5) {
        result->Error("arguments", "Invalid caption style");
        return;
      }
      StyleCaption(GetHandle(), *args);
      result->Success();
      return;
    }
    if (call.method_name() != "activate") {
      result->NotImplemented();
      return;
    }
    desktop_.Restore();
    result->Success();
  });
  HWND view = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view);
  auto* messenger = flutter_controller_->engine()->messenger();
  flutter::MethodChannel<flutter::EncodableValue> drops(
      messenger, "hoshie/files", &flutter::StandardMethodCodec::GetInstance());
  drops.SetMethodCallHandler([view, messenger](const auto& call, auto result) {
    if (call.method_name() != "accept") {
      result->NotImplemented();
      return;
    }
    const auto* enabled = std::get_if<bool>(call.arguments());
    if (enabled && *enabled) {
      if (::SetWindowSubclass(view, FileDropProc, 1,
                              reinterpret_cast<DWORD_PTR>(messenger))) {
        ::DragAcceptFiles(view, TRUE);
      }
    } else {
      ::DragAcceptFiles(view, FALSE);
      ::RemoveWindowSubclass(view, FileDropProc, 1);
    }
    result->Success();
  });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (start_hidden_ && desktop_.Hide(maximized_)) return;
    if (maximized_) ::ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    else this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  desktop_.Remove();
  toasts.clear();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  static const UINT taskbar_created = ::RegisterWindowMessageW(L"TaskbarCreated");
  if (taskbar_created && message == taskbar_created) {
    desktop_.RefreshTray(true);
    return 0;
  }
  if (message == DesktopBehavior::kRestore) {
    start_hidden_ = false;
    desktop_.Restore();
    return 0;
  }
  if (message == DesktopBehavior::kTray) {
    if (lparam == WM_LBUTTONUP) desktop_.Restore();
    if (lparam == WM_RBUTTONUP) desktop_.Menu();
    return 0;
  }
  if (message == DesktopBehavior::kQuit) {
    quitting_ = true;
    ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
    return 0;
  }
  if (message == WM_CLOSE && !quitting_ &&
      DesktopBehavior::Preference(L"CloseToTray")) {
    if (desktop_.hidden() || desktop_.Hide(::IsZoomed(hwnd) != FALSE)) return 0;
    // If Explorer is unavailable, keep the app accessible in the taskbar.
    ::ShowWindow(hwnd, SW_MINIMIZE);
    return 0;
  }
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
    case WM_CLOSE: {
      WINDOWPLACEMENT placement{};
      placement.length = sizeof(placement);
      if (::GetWindowPlacement(hwnd, &placement)) {
        const RECT& rect = placement.rcNormalPosition;
        const auto dpi = FlutterDesktopGetDpiForMonitor(
            ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST));
        const int dimensions[] = {
            ::MulDiv(rect.right - rect.left, 96, dpi),
            ::MulDiv(rect.bottom - rect.top, 96, dpi),
            (desktop_.hidden() && desktop_.maximized()) ||
                placement.showCmd == SW_SHOWMAXIMIZED ||
                (::IsIconic(hwnd) && (placement.flags & WPF_RESTORETOMAXIMIZED))};
        ::RegSetKeyValueW(HKEY_CURRENT_USER, L"Software\\Eirlys\\Hoshie",
                          L"WindowSize", REG_BINARY, dimensions, sizeof(dimensions));
      }
      break;
    }
    case kToastClosed:
      toasts.erase(wparam);
      return 0;
    case kToastTap: {
      if (!flutter_controller_) return 0;
      desktop_.Restore();
      using Value = flutter::EncodableValue;
      flutter::MethodChannel<Value> channel(
          flutter_controller_->engine()->messenger(), "hoshie/window",
          &flutter::StandardMethodCodec::GetInstance());
      channel.InvokeMethod("toastTap", std::make_unique<Value>(
          flutter::EncodableList{Value(static_cast<int64_t>(wparam)),
                                 Value(static_cast<int64_t>(lparam))}));
      return 0;
    }
    case WM_GETMINMAXINFO: {
      auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
      const UINT dpi = FlutterDesktopGetDpiForMonitor(
          ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST));
      limits->ptMinTrackSize = {::MulDiv(400, dpi, 96), ::MulDiv(480, dpi, 96)};
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
