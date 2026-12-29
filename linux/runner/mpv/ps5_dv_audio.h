// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <optional>
#include <string>

namespace mpv {

// Only the Pro bridge has a report of AC-3/E-AC-3 passthrough disrupting
// Standard DV. Keep the app's requested list separate from the live mpv
// option, including changes made while the lease is active.
class Ps5DvAudio {
 public:
  std::string Request(const std::string& value) {
    requested_ = value;
    if (!enabled_ && !restore_after_file_) return value;
    if (file_ && enabled_) restore_after_file_ = true;
    return Effective();
  }

  // Movie audio mixing uses a file-local empty list to force PCM. Keep
  // that override across lease churn, including an in-flight hotplug.
  std::string FileRequest(const std::string& value) {
    file_ = value;
    if (enabled_) restore_after_file_ = true;
    return Effective();
  }

  // mpv restores the option saved on the first file-local write. It may
  // have been saved while the bridge was filtering the global list.
  std::optional<std::string> EndFile() {
    file_.reset();
    if (!restore_after_file_) return {};
    restore_after_file_ = false;
    return Effective();
  }

  // Only rewrite the live property if the mode transition changes it.
  std::optional<std::string> SetBridge(bool enabled) {
    if (enabled == enabled_) return {};
    const auto before = Effective();
    enabled_ = enabled;
    const auto after = Effective();
    if (before == after) return {};
    return after;
  }

  bool filtering() const { return enabled_ && Current() != Effective(); }

 private:
  const std::string& Current() const { return file_ ? *file_ : requested_; }

  std::string Effective() const {
    const auto& value = Current();
    if (!enabled_) return value;
    std::string result;
    for (size_t start = 0; start < value.size();) {
      auto end = value.find(',', start);
      const auto codec = value.substr(start, end - start);
      if (codec != "ac3" && codec != "eac3" && !codec.empty()) {
        if (!result.empty()) result += ',';
        result += codec;
      }
      if (end == std::string::npos) break;
      start = end + 1;
    }
    return result;
  }

  std::string requested_;
  std::optional<std::string> file_;
  bool restore_after_file_ = false;
  bool enabled_ = false;
};

}  // namespace mpv
