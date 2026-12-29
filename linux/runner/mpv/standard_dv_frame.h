#ifndef PLEAZY_LINUX_MPV_STANDARD_DV_FRAME_H_
#define PLEAZY_LINUX_MPV_STANDARD_DV_FRAME_H_

#include "dv_sink.h"
#include "dv_trim.h"
#include "hdr10plus_frame.h"
#include "standard_dv_carrier.h"

namespace mpv {

struct PreparedStandardDvFrame {
  uint64_t sequence;
  int64_t pts_ns;
  bool fel_composed;
  StandardDvPacketBatch packets;
  low_latency::Trim trim{};
  Hdr10PlusFrame hdr10plus{};
};

// Keep this state with the lease, not the renderer. Preparing (or rejecting)
// a frame never changes the metadata last observed by the sink.
class StandardDvFrameAdapter {
 public:
  std::optional<PreparedStandardDvFrame> Prepare(const pleazyng_standard_dv_frame& frame, bool require_fel) const;
  std::optional<PreparedStandardDvFrame> Prepare(const pleazyng_standard_dv_frame_v2& frame, bool require_fel) const;
  bool Pack(
      const pleazyng_standard_dv_frame& frame, PreparedStandardDvFrame& prepared, const uint16_t* rgba,
      size_t rgba_stride, size_t rgba_length, uint32_t* target, size_t target_stride, size_t target_length) const;
  void Presented(PreparedStandardDvFrame frame);
  void Reset();
  void SetTarget(DvTarget sink, int hdr10plus_version = -1, bool static_hdr10 = false) {
    target_ = sink;
    static_hdr10_ = static_hdr10;
    plus_version_ = hdr10plus_version;
  }

  const DvTarget& target() const { return target_; }
  bool pq_rgb() const { return !target_.peak_pq && (static_hdr10_ || plus_version_ >= 0); }
  int hdr10plus_version() const { return plus_version_; }
  // Unique pictures acknowledged by the presenter within this lease.
  // Redraws and uncommitted candidates never advance these counters.
  uint64_t pictures() const { return pictures_; }
  uint64_t fel_pictures() const { return fel_pictures_; }

  friend class StandardDvTrace;

 private:
  std::optional<PreparedStandardDvFrame> Prepare(
      const pleazyng_standard_dv_frame& frame, bool require_fel, const pleazyng_standard_dv_block* blocks,
      size_t block_count) const;
  uint64_t sequence_ = 0;
  int64_t pts_ns_ = 0;
  uint64_t pictures_ = 0;
  uint64_t fel_pictures_ = 0;
  bool last_fel_ = false;
  StandardDvPacketState metadata_;
  DvTarget target_;
  int plus_version_ = -1;
  bool static_hdr10_ = false;
};

// Owner-thread only. A trace covers one uninterrupted Standard output
// session. Hold it outside the adapter copied to the render worker.
class StandardDvTrace {
 public:
  void Record(const StandardDvFrameAdapter& adapter) {
    if (adapter.pq_rgb() || adapter.target_.peak_pq || adapter.sequence_ <= last_ || count_ >= 14400) return;
    const auto& state = adapter.metadata_;
    if (state.payload.empty() || state.payload.size() > 512) return;
    auto append = [&](uint8_t byte) {
      constexpr char hex[] = "0123456789abcdef";
      data_ += hex[byte >> 4];
      data_ += hex[byte & 15];
    };
    append(state.metadata_id);
    append(adapter.last_fel_ ? 1 : 0);
    for (auto byte : state.payload) append(byte);
    data_ += '\n';
    last_ = adapter.sequence_;
    ++count_;
  }
  const std::string& data() const { return data_; }

 private:
  uint64_t last_ = 0;
  unsigned count_ = 0;
  std::string data_;
};

}  // namespace mpv

#endif
