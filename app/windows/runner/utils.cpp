#include "utils.h"

#include <shlobj.h>

std::wstring GetExecutableDirectory() {
  wchar_t buffer[MAX_PATH];
  GetModuleFileName(nullptr, buffer, MAX_PATH);
  std::wstring path(buffer);
  size_t pos = path.find_last_of(L"\\/");
  return pos == std::wstring::npos ? L"" : path.substr(0, pos);
}

std::wstring GetApplicationDirectory() { return GetExecutableDirectory(); }
