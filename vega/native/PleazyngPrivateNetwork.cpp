#include "PleazyngPrivateNetwork.h"

#include <algorithm>
#include <cstdlib>
#include <memory>
#include <thread>
#include <utility>

extern "C" char* PleazyngNetwork(char* input);
extern "C" void PleazyngFree(char* value);

namespace PleazyngPrivateNetworkTurboModule {
using com::amazon::kepler::turbomodule::Promise;

Promise PleazyngPrivateNetwork::request(std::string json) {
  const bool qr = json.rfind("{\"op\":\"qr\",", 0) == 0;
  const std::size_t limit = qr ? 17 * 1024 * 1024 : 256 * 1024;
  if (json.size() > limit) {
    return Promise([](std::shared_ptr<Promise> promise) {
      promise->reject("Private connection request is too large.");
    });
  }
  return Promise([json = std::move(json)](std::shared_ptr<Promise> promise) {
    std::thread([json, promise] {
      char* input = static_cast<char*>(std::malloc(json.size() + 1));
      if (!input) {
        promise->reject("Private connection memory unavailable.");
        return;
      }
      std::copy(json.begin(), json.end(), input);
      input[json.size()] = '\0';
      char* result = PleazyngNetwork(input);
      std::free(input);
      if (!result) {
        promise->reject("Private connection failed.");
        return;
      }
      std::string value(result);
      PleazyngFree(result);
      promise->resolve(std::move(value));
    }).detach();
  });
}
}  // namespace PleazyngPrivateNetworkTurboModule
