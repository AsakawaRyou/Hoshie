#pragma once

#include <windows.h>
#include <string>

class DesktopBehavior {
 public:
  static constexpr UINT kRestore = WM_APP + 86;
  static constexpr UINT kTray = WM_APP + 87;
  static constexpr UINT kQuit = WM_APP + 88;
  static constexpr wchar_t kLoginArg[] = L"--hoshie-login";

  static bool LoginEnabled();
  static bool SetLogin(bool enable);
  static bool Preference(const wchar_t* name);
  static bool SetPreference(const wchar_t* name, bool enable);
  static bool Restart();

  void Attach(HWND window);
  void Labels(std::wstring show, std::wstring exit);
  bool Hide(bool maximized);
  void Restore();
  void RefreshTray(bool explorer_restarted = false);
  void Remove();
  void Menu();
  bool hidden() const { return hidden_; }
  bool maximized() const { return maximized_; }

 private:
  bool EnsureIcon();
  bool registered_ = false;
  HWND window_ = nullptr;
  bool hidden_ = false;
  bool maximized_ = false;
  std::wstring show_ = L"Show Hoshie";
  std::wstring exit_ = L"Exit";
};
