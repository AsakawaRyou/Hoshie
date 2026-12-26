#include "desktop_behavior.h"

#include <shellapi.h>
#include <shlobj.h>
#include <winrt/base.h>

#include "resource.h"

namespace {
constexpr auto kSettings = L"Software\\Eirlys\\Hoshie";

std::wstring Executable() {
  std::wstring path(32768, L'\0');
  const DWORD count = ::GetModuleFileNameW(nullptr, path.data(),
                                           static_cast<DWORD>(path.size()));
  if (!count || count >= path.size()) return {};
  path.resize(count);
  return path;
}

std::wstring LoginShortcut() {
  PWSTR folder = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_Startup, 0, nullptr, &folder))) {
    return {};
  }
  std::wstring path = std::wstring(folder) + L"\\Hoshie (Eirlys).lnk";
  ::CoTaskMemFree(folder);
  return path;
}

NOTIFYICONDATAW TrayData(HWND window) {
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = 1;
  return icon;
}
}  // namespace

bool DesktopBehavior::Preference(const wchar_t* name) {
  DWORD value = 0;
  DWORD bytes = sizeof(value);
  return ::RegGetValueW(HKEY_CURRENT_USER, kSettings, name, RRF_RT_REG_DWORD,
                         nullptr, &value, &bytes) == ERROR_SUCCESS && value == 1;
}

bool DesktopBehavior::SetPreference(const wchar_t* name, bool enable) {
  const DWORD value = enable ? 1 : 0;
  return ::RegSetKeyValueW(HKEY_CURRENT_USER, kSettings, name, REG_DWORD,
                            &value, sizeof(value)) == ERROR_SUCCESS;
}

bool DesktopBehavior::LoginEnabled() {
  const auto path = LoginShortcut();
  if (path.empty()) return false;
  winrt::com_ptr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(link.put())))) return false;
  auto file = link.try_as<IPersistFile>();
  wchar_t target[MAX_PATH]{}, args[MAX_PATH]{};
  return file && SUCCEEDED(file->Load(path.c_str(), STGM_READ)) &&
         SUCCEEDED(link->GetArguments(args, MAX_PATH)) &&
         wcscmp(args, kLoginArg) == 0 &&
         SUCCEEDED(link->GetPath(target, MAX_PATH, nullptr, SLGP_RAWPATH)) &&
         _wcsicmp(target, Executable().c_str()) == 0;
}

bool DesktopBehavior::SetLogin(bool enable) {
  const auto path = LoginShortcut();
  const auto exe = Executable();
  if (path.empty() || exe.empty()) return false;
  if (!enable) {
    return LoginEnabled() && ::DeleteFileW(path.c_str());
  }
  winrt::com_ptr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(link.put())))) return false;
  auto file = link.try_as<IPersistFile>();
  const auto folder = exe.substr(0, exe.find_last_of(L'\\'));
  return file && SUCCEEDED(link->SetPath(exe.c_str())) &&
         SUCCEEDED(link->SetArguments(kLoginArg)) &&
         SUCCEEDED(link->SetWorkingDirectory(folder.c_str())) &&
         SUCCEEDED(link->SetIconLocation(exe.c_str(), 0)) &&
         SUCCEEDED(file->Save(path.c_str(), TRUE));
}

bool DesktopBehavior::Restart() {
  const auto exe = Executable();
  if (exe.empty()) return false;
  // The replacement waits for this process to release SQLite and the mutex.
  auto command = L"\"" + exe + L"\" --hoshie-restart " +
                 std::to_wstring(::GetCurrentProcessId());
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (!::CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE,
                        0, nullptr, nullptr, &startup, &process)) return false;
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return true;
}

void DesktopBehavior::Attach(HWND window) { window_ = window; }

void DesktopBehavior::Labels(std::wstring show, std::wstring exit) {
  show_ = std::move(show);
  exit_ = std::move(exit);
}

void DesktopBehavior::RefreshTray(bool explorer_restarted) {
  if (explorer_restarted) registered_ = false;
  if (hidden_ || Preference(L"CloseToTray") ||
      (Preference(L"LoginToTray") && LoginEnabled())) {
    if (!EnsureIcon() && hidden_) Restore();
  } else {
    Remove();
  }
}

bool DesktopBehavior::EnsureIcon() {
  if (registered_) return true;
  auto icon = TrayData(window_);
  icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  icon.uCallbackMessage = kTray;
  icon.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"Hoshie");
  if (!icon.hIcon || !::Shell_NotifyIconW(NIM_ADD, &icon)) return false;
  registered_ = true;
  return true;
}

bool DesktopBehavior::Hide(bool maximized) {
  if (!EnsureIcon()) return false;
  hidden_ = true;
  maximized_ = maximized;
  ::ShowWindow(window_, SW_HIDE);
  return true;
}

void DesktopBehavior::Remove() {
  if (!registered_) return;
  auto icon = TrayData(window_);
  ::Shell_NotifyIconW(NIM_DELETE, &icon);
  registered_ = false;
}

void DesktopBehavior::Restore() {
  const bool maximize = hidden_ && maximized_;
  hidden_ = false;
  RefreshTray();
  if (maximize) {
    ::ShowWindow(window_, SW_SHOWMAXIMIZED);
  } else if (::IsIconic(window_) || !::IsWindowVisible(window_)) {
    ::ShowWindow(window_, SW_RESTORE);
  }
  ::SetForegroundWindow(window_);
}

void DesktopBehavior::Menu() {
  POINT cursor{};
  if (!::GetCursorPos(&cursor)) return;
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, 1, show_.c_str());
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, 2, exit_.c_str());
  ::SetForegroundWindow(window_);
  const auto action = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
      cursor.x, cursor.y, 0, window_, nullptr);
  ::DestroyMenu(menu);
  ::PostMessageW(window_, WM_NULL, 0, 0);
  if (action == 1) Restore();
  if (action == 2) ::PostMessageW(window_, kQuit, 0, 0);
}
