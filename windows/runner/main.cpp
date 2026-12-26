#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <flutter_windows.h>
#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const bool login = wcscmp(command_line, DesktopBehavior::kLoginArg) == 0;
  DWORD previous = 0;
  const bool restarting =
      swscanf_s(command_line, L"--hoshie-restart %lu", &previous) == 1;
  if (restarting && previous && previous != ::GetCurrentProcessId()) {
    HANDLE parent = ::OpenProcess(SYNCHRONIZE, FALSE, previous);
    if (parent) {
      const auto wait = ::WaitForSingleObject(parent, 30000);
      ::CloseHandle(parent);
      if (wait != WAIT_OBJECT_0) return EXIT_FAILURE;
    }
  }
  // Two sync engines must never operate on the same local store.
  HANDLE singleton = ::CreateMutexW(nullptr, FALSE, L"Local\\com.hoshieapp.desktop");
  if (!singleton) return EXIT_FAILURE;
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Hoshie");
    if (existing && !login) {
      DWORD owner = 0;
      ::GetWindowThreadProcessId(existing, &owner);
      if (owner) ::AllowSetForegroundWindow(owner);
      ::PostMessageW(existing, DesktopBehavior::kRestore, 0, 0);
    }
    ::CloseHandle(singleton);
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

  if (login || restarting) command_line_arguments.clear();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  int saved[3]{};
  DWORD bytes = sizeof(saved);
  if (::RegGetValueW(HKEY_CURRENT_USER, L"Software\\Eirlys\\Hoshie",
                     L"WindowSize", RRF_RT_REG_BINARY, nullptr, saved, &bytes)
          != ERROR_SUCCESS || bytes != sizeof(saved)) {
    saved[0] = 1160;
    saved[1] = 720;
    saved[2] = 0;
  }
  const auto monitor = ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  const auto dpi = FlutterDesktopGetDpiForMonitor(monitor);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  ::GetMonitorInfoW(monitor, &info);
  const auto available = [dpi](int pixels) { return ::MulDiv(pixels, 96, dpi) - 20; };
  const auto& area = info.rcWork;
  FlutterWindow window(project, saved[2] == 1,
                       login && DesktopBehavior::Preference(L"LoginToTray"));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(
      std::clamp(saved[0], 400, std::max(400, available(area.right - area.left))),
      std::clamp(saved[1], 480, std::max(480, available(area.bottom - area.top))));
  if (!window.Create(L"Hoshie", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  ::CloseHandle(singleton);
  return EXIT_SUCCESS;
}
