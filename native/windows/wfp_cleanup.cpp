#include "ras_engine.h"
#include "wfp_policy.h"

#include <windows.h>

#include <iostream>
#include <string>

int wmain() {
  std::wstring error;
  DWORD code = ERROR_SUCCESS;

  // Keep persistent WFP fail-closed policy active while owned routes and stale
  // RAS sessions are removed. Only the final successful step restores normal
  // egress, which also makes MSI uninstall safe after a prior hard crash.
  esmairo::RasEngine ras;
  if (!ras.RecoverOwnedState(&error, &code)) {
    std::wcerr << L"ESMAIRO V RAS/route cleanup failed (" << code << L"): "
               << error << L'\n';
    return static_cast<int>(code == ERROR_SUCCESS ? 1 : code);
  }

  esmairo::WfpPolicy policy;
  if (!policy.Cleanup(&error, &code)) {
    std::wcerr << L"ESMAIRO V WFP cleanup failed (" << code << L"): "
               << error << L'\n';
    return static_cast<int>(code == ERROR_SUCCESS ? 1 : code);
  }
  std::wcout << L"ESMAIRO V RAS, routes, and WFP protection are clean.\n";
  return 0;
}
