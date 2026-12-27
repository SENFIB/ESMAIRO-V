#include "wfp_policy.h"

#include <windows.h>

#include <iostream>
#include <string>

int wmain() {
  esmairo::WfpPolicy policy;
  std::wstring error;
  DWORD code = ERROR_SUCCESS;
  if (!policy.Cleanup(&error, &code)) {
    std::wcerr << L"ESMAIRO V WFP cleanup failed (" << code << L"): "
               << error << L'\n';
    return static_cast<int>(code == ERROR_SUCCESS ? 1 : code);
  }
  std::wcout << L"ESMAIRO V WFP protection is clean.\n";
  return 0;
}
