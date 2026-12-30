// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "control.h"
#include <mbedtls/ctr_drbg.h>
#include <mbedtls/entropy.h>
#include <map>
#ifdef PLZ_CONSOLE_DIRECT
#include <atomic>
#endif

namespace plezy::moonlight::direct {
#ifdef PLZ_CONSOLE_DIRECT
// The console worker owns the request sequence. A cancelled PIN prompt
// must not delay user navigation for the entire host timeout.
struct RequestScope {
  inline static thread_local const std::atomic<bool>* stopped = nullptr;
  const std::atomic<bool>* saved;
  explicit RequestScope(const std::atomic<bool>& flag) : saved(stopped) { stopped=&flag; }
  ~RequestScope(){stopped=saved;}
};
#endif
class Random {
 public:
  Random();
  ~Random();
  Random(const Random&) = delete;
  std::string bytes(size_t size);
  mbedtls_ctr_drbg_context ctr;
 private:
  mbedtls_entropy_context entropy_;
};
std::string request(const Computer& pc, int port, const std::string& path,
                    const std::map<std::string, std::string>& args, Random& random,
                    const Trust* tls = nullptr, unsigned timeout = 8);
}
