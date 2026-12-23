#pragma once

#include "generated/PleazyngPrivateNetworkSpec.h"

namespace PleazyngPrivateNetworkTurboModule {
class PleazyngPrivateNetwork final : public PleazyngPrivateNetworkSpec {
 public:
  PleazyngPrivateNetwork() = default;
  ~PleazyngPrivateNetwork() noexcept override = default;
  com::amazon::kepler::turbomodule::Promise request(std::string json) override;
};
}  // namespace PleazyngPrivateNetworkTurboModule
