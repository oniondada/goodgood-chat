#pragma once
#include <libsecret/secret.h>
#include <string>
#include <vector>

namespace recovery {
using Bytes = std::vector<unsigned char>;

// Do not prompt for unlock, create a collection or use the session collection.
inline bool Access(const std::string& method, const std::string& slot,
                   Bytes& data) {
  if (slot.size() != 32 ||
      slot.find_first_not_of("0123456789abcdef") != std::string::npos)
    return false;
  g_autoptr(GError) error = nullptr;
  g_autoptr(SecretService) service = secret_service_get_sync(SECRET_SERVICE_OPEN_SESSION, nullptr, &error);
  if (!service || error) return false;
  g_autoptr(SecretCollection) collection = secret_collection_for_alias_sync(
      service, SECRET_COLLECTION_DEFAULT, SECRET_COLLECTION_NONE, nullptr, &error);
  if (!collection || error || secret_collection_get_locked(collection))
    return false;
  g_autoptr(GHashTable) attrs =
      g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
  g_hash_table_insert(attrs, g_strdup("application"), g_strdup("dev.goodgood.chat.v1"));
  g_hash_table_insert(attrs, g_strdup("slot"), g_strdup(slot.c_str()));
  if (method == "write") {
    if (data.empty() || data.size() > 65536) return false;
    g_autoptr(SecretValue) value = secret_value_new(
        reinterpret_cast<const char*>(data.data()), data.size(), "application/octet-stream");
    g_autoptr(SecretItem) item = secret_item_create_sync(
        collection, nullptr, attrs, "GoodGood Chat", value,
        SECRET_ITEM_CREATE_REPLACE, nullptr, &error);
    return item && !error;
  }
  GList* items = secret_collection_search_sync(
      collection, nullptr, attrs, SECRET_SEARCH_ALL, nullptr, &error);
  bool ok = !error && (method == "clear" || method == "read");
  data.clear();
  for (GList* it = items; ok && it; it = it->next) {
    auto item = SECRET_ITEM(it->data);
    if (method == "clear") {
      ok = secret_item_delete_sync(item, nullptr, &error);
    } else if (it->next || secret_item_get_locked(item) ||
               !secret_item_load_secret_sync(item, nullptr, &error)) {
      ok = false;
    } else {
      g_autoptr(SecretValue) value = secret_item_get_secret(item);
      gsize length = 0;
      auto bytes = value ? secret_value_get(value, &length) : nullptr;
      ok = bytes && length > 0 && length <= 65536;
      if (ok) data.assign(bytes, bytes + length);
    }
  }
  g_list_free_full(items, g_object_unref);
  return ok && !error;
}
}  // namespace recovery
