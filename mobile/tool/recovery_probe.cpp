// Compile against one platform header. Use only with a disposable OS account.
#include "recovery.h"
#include <iostream>
int main(int argc, char** argv) {
  if (argc != 2) return 2;
  std::string mode(argv[1]);
  const std::string a(32,'a'), b(32,'b');
  const recovery::Bytes payload{91, 48, 44, 49, 93};
  recovery::Bytes data;
  using recovery::Access;
  if (mode == "unavailable") {
    data = payload;
    return (!Access("write", a, data) && !Access("read", a, data)) ? 0 : 1;
  }
  if (mode == "write") {
    data = {49};
    if (!Access("write", a, data)) return 1;
    data = payload;
    return Access("write", a, data) ? 0 : 1;
  }
  if (mode == "read") {
    return Access("read", b, data) && data.empty() &&
           Access("read", a, data) && data == payload &&
           !Access("read", "../", data) ? 0 : 1;
  }
  if (mode == "clear") {
    return Access("clear", a, data) && Access("read", a, data) &&
           data.empty() ? 0 : 1;
  }
#ifdef __linux__
  if (mode == "lock") {
    auto service = secret_service_get_sync(SECRET_SERVICE_OPEN_SESSION, nullptr, nullptr);
    if (!service) return 1;
    auto c = secret_collection_for_alias_sync(service, SECRET_COLLECTION_DEFAULT,
                                              SECRET_COLLECTION_NONE, nullptr, nullptr);
    if (!c) return 1;
    auto items = g_list_append(nullptr, c);
    return secret_service_lock_sync(service, items, nullptr, nullptr, nullptr) == 1 ? 0 : 1;
  }
#endif
  return 2;
}
