// The IPv6 listener table needs winsock2.h, which has to come before the
// windows.h that WinInet.h pulls in.
#include <winsock2.h>
#include <ws2ipdef.h>

#include <windows.h>

#include <winerror.h>
#include <WinInet.h>
#include <Ras.h>
#include <raserror.h>
#include <iphlpapi.h>

#include <stdlib.h>

#include <functional>
#include <map>
#include <optional>
#include <string>
#include <vector>

#pragma comment(lib, "wininet")
#pragma comment(lib, "rasapi32")
#pragma comment(lib, "iphlpapi")

#include "stale_proxy.h"

namespace {

constexpr int kMinProxyPort = 1;
constexpr int kMaxProxyPort = 65535;
constexpr wchar_t kProxyServerPrefix[] = L"127.0.0.1:";

bool SetOptionsForConnection(
    INTERNET_PER_CONN_OPTION_LIST& list,
    LPTSTR connection) {
  list.pszConnection = connection;
  return InternetSetOption(
             nullptr,
             INTERNET_OPTION_PER_CONNECTION_OPTION,
             &list,
             sizeof(list)) != FALSE;
}

bool ForEachConnection(const std::function<bool(LPTSTR)>& visit) {
  bool success = visit(nullptr);

  DWORD size = 0;
  DWORD count = 0;
  auto ret = RasEnumEntries(nullptr, nullptr, nullptr, &size, &count);
  if (ret == ERROR_BUFFER_TOO_SMALL && count > 0) {
    std::vector<RASENTRYNAME> entries(count);
    for (auto& entry : entries) {
      entry.dwSize = sizeof(RASENTRYNAME);
    }
    ret = RasEnumEntries(nullptr, nullptr, entries.data(), &size, &count);
    if (ret == ERROR_SUCCESS) {
      for (DWORD i = 0; i < count; i++) {
        success = visit(entries[i].szEntryName) && success;
      }
    } else {
      success = false;
    }
  } else if (ret != ERROR_SUCCESS) {
    success = false;
  }

  return success;
}

bool NotifySettingsChanged() {
  const bool changed = InternetSetOption(
                           nullptr,
                           INTERNET_OPTION_SETTINGS_CHANGED,
                           nullptr,
                           0) != FALSE;
  const bool refreshed =
      InternetSetOption(nullptr, INTERNET_OPTION_REFRESH, nullptr, 0) != FALSE;
  return changed && refreshed;
}

std::optional<int> ProxyPort(const std::wstring& server) {
  const std::wstring prefix = kProxyServerPrefix;
  if (server.size() <= prefix.size() || server.size() > prefix.size() + 5 ||
      server.compare(0, prefix.size(), prefix) != 0) {
    return std::nullopt;
  }
  int port = 0;
  for (size_t i = prefix.size(); i < server.size(); i++) {
    if (server[i] < L'0' || server[i] > L'9') {
      return std::nullopt;
    }
    port = port * 10 + (server[i] - L'0');
  }
  if (port < kMinProxyPort || port > kMaxProxyPort) {
    return std::nullopt;
  }
  return port;
}

template <typename Table>
bool TableHasPort(const std::vector<BYTE>& buffer, int port) {
  const auto* table = reinterpret_cast<const Table*>(buffer.data());
  for (DWORD i = 0; i < table->dwNumEntries; i++) {
    // dwLocalPort is in network byte order in its low 16 bits.
    const DWORD raw = table->table[i].dwLocalPort;
    const auto localPort =
        static_cast<USHORT>(((raw & 0xFF) << 8) | ((raw >> 8) & 0xFF));
    if (localPort == port) {
      return true;
    }
  }
  return false;
}

std::optional<bool> HasTcpListener(ULONG family, int port) {
  std::vector<BYTE> buffer;
  DWORD size = 0;
  DWORD result = ERROR_INSUFFICIENT_BUFFER;
  for (int attempt = 0; attempt < 3 && result == ERROR_INSUFFICIENT_BUFFER;
       attempt++) {
    buffer.resize(size);
    result = GetExtendedTcpTable(
        buffer.empty() ? nullptr : buffer.data(),
        &size,
        FALSE,
        family,
        TCP_TABLE_OWNER_PID_LISTENER,
        0);
  }
  if (result != NO_ERROR) {
    return std::nullopt;
  }
  return family == AF_INET ? TableHasPort<MIB_TCPTABLE_OWNER_PID>(buffer, port)
                           : TableHasPort<MIB_TCP6TABLE_OWNER_PID>(buffer, port);
}

// A lookup that fails counts as listening, so a live proxy is never cleared.
bool IsPortListening(int port) {
  for (const ULONG family :
       {static_cast<ULONG>(AF_INET), static_cast<ULONG>(AF_INET6)}) {
    if (HasTcpListener(family, port).value_or(true)) {
      return true;
    }
  }
  return false;
}

// taskkill /f returns once TerminateProcess has been issued, which is before
// the killed Core has released its listening socket.
bool IsPortReleased(int port) {
  for (int attempt = 0; attempt < 20; attempt++) {
    if (!IsPortListening(port)) {
      return true;
    }
    Sleep(100);
  }
  return false;
}

bool ClearStaleProxyForConnection(
    LPTSTR connection,
    std::map<int, bool>& releasedPorts) {
  std::vector<INTERNET_PER_CONN_OPTION> options(2);
  options[0].dwOption = INTERNET_PER_CONN_FLAGS;
  options[1].dwOption = INTERNET_PER_CONN_PROXY_SERVER;

  INTERNET_PER_CONN_OPTION_LIST list = {};
  list.dwSize = sizeof(list);
  list.pszConnection = connection;
  list.dwOptionCount = static_cast<DWORD>(options.size());
  list.pOptions = options.data();

  DWORD size = sizeof(list);
  if (InternetQueryOption(
          nullptr, INTERNET_OPTION_PER_CONNECTION_OPTION, &list, &size) ==
      FALSE) {
    return false;
  }
  const DWORD flags = options[0].Value.dwValue;
  std::wstring server;
  if (options[1].Value.pszValue != nullptr) {
    server = options[1].Value.pszValue;
    GlobalFree(options[1].Value.pszValue);
  }

  const auto port = ProxyPort(server);
  if ((flags & PROXY_TYPE_PROXY) == 0 || !port) {
    return true;
  }
  auto [released, unchecked] = releasedPorts.try_emplace(*port, false);
  if (unchecked) {
    released->second = IsPortReleased(*port);
  }
  if (!released->second) {
    return true;
  }
  INTERNET_PER_CONN_OPTION option = {};
  option.dwOption = INTERNET_PER_CONN_FLAGS;
  option.Value.dwValue = (flags & ~PROXY_TYPE_PROXY) | PROXY_TYPE_DIRECT;
  list.dwOptionCount = 1;
  list.pOptions = &option;
  return SetOptionsForConnection(list, connection);
}

}  // namespace

bool ClearStaleProxy() {
  std::map<int, bool> releasedPorts;
  const bool cleared = ForEachConnection(
      [&releasedPorts](LPTSTR connection) {
        return ClearStaleProxyForConnection(connection, releasedPorts);
      });
  const bool settingsNotified = NotifySettingsChanged();
  return cleared && settingsNotified;
}
