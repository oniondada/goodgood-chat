#pragma once
#include <windows.h>
#include <wincrypt.h>
#include <string>
#include <vector>

namespace recovery {
using Bytes = std::vector<unsigned char>;
inline bool Access(const std::string& method, const std::string& slot,
                   Bytes& data) {
  if (slot.size() != 32 ||
      slot.find_first_not_of("0123456789abcdef") != std::string::npos)
    return false;
  const wchar_t* path = L"Software\\GoodGoodChat\\Recovery1";
  const std::wstring name(slot.begin(), slot.end());
  if (method == "clear") {
    auto status = RegDeleteKeyValueW(HKEY_CURRENT_USER, path, name.c_str());
    return status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND ||
           status == ERROR_PATH_NOT_FOUND;
  }
  const bool write = method == "write";
  if (!write) {
    if (method != "read") return false;
    DWORD size = 0;
    auto status = RegGetValueW(HKEY_CURRENT_USER, path, name.c_str(),
                               RRF_RT_REG_BINARY, nullptr, nullptr, &size);
    if (status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND) {
      data.clear();
      return true;
    }
    if (status != ERROR_SUCCESS || !size || size > 131072) return false;
    data.resize(size);
    if (RegGetValueW(HKEY_CURRENT_USER, path, name.c_str(), RRF_RT_REG_BINARY,
                     nullptr, data.data(), &size) != ERROR_SUCCESS) return false;
    data.resize(size);
  } else if (data.empty() || data.size() > 65536) {
    return false;
  }
  DATA_BLOB context{static_cast<DWORD>(slot.size()),
                    reinterpret_cast<BYTE*>(const_cast<char*>(slot.data()))};
  DATA_BLOB in{static_cast<DWORD>(data.size()), data.data()}, out{};
  if (write) {
    if (!CryptProtectData(&in, nullptr, &context, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &out)) return false;
  } else if (!CryptUnprotectData(&in, nullptr, &context, nullptr, nullptr,
                                 CRYPTPROTECT_UI_FORBIDDEN, &out)) return false;
  bool ok = true;
  if (write) {
    ok = RegSetKeyValueW(HKEY_CURRENT_USER, path, name.c_str(), REG_BINARY,
                         out.pbData, out.cbData) == ERROR_SUCCESS;
  } else {
    data.assign(out.pbData, out.pbData + out.cbData);
  }
  SecureZeroMemory(out.pbData, out.cbData);
  LocalFree(out.pbData);
  return ok;
}
}  // namespace recovery
