#include "standard_dv_frame.h"
#ifndef _WIN32
#include "hdr10plus_rgb.h"
#endif

#include <algorithm>
#include <iterator>
#include <utility>

namespace mpv {

std::optional<PreparedStandardDvFrame> StandardDvFrameAdapter::Prepare(
    const pleazyng_standard_dv_frame& frame, bool require_fel) const {
  if (frame.version != PLEAZYNG_STANDARD_DV_FRAME_VERSION || frame.size != sizeof(frame)) return std::nullopt;
  return Prepare(frame, require_fel, nullptr, 0);
}

std::optional<PreparedStandardDvFrame> StandardDvFrameAdapter::Prepare(
    const pleazyng_standard_dv_frame_v2& frame, bool require_fel) const {
  if (frame.frame.version != PLEAZYNG_STANDARD_DV_FRAME_VERSION_2 || frame.frame.size != sizeof(frame) ||
      frame.block_count > PLEAZYNG_STANDARD_DV_MAX_BLOCKS)
    return std::nullopt;
  return Prepare(frame.frame, require_fel, frame.blocks, frame.block_count);
}

std::optional<PreparedStandardDvFrame> StandardDvFrameAdapter::Prepare(
    const pleazyng_standard_dv_frame& frame, bool require_fel, const pleazyng_standard_dv_block* blocks,
    size_t block_count) const {
  constexpr uint32_t kKnownFlags = PLEAZYNG_STANDARD_DV_IPT | PLEAZYNG_STANDARD_DV_SCENE_REFRESH |
                                   PLEAZYNG_STANDARD_DV_ACTIVE_AREA | PLEAZYNG_STANDARD_DV_FEL_COMPOSED;
  const bool fel = frame.flags & PLEAZYNG_STANDARD_DV_FEL_COMPOSED;
  if (frame.sequence == 0 || frame.sequence < sequence_ || frame.width > 4096 || frame.height > 2160 ||
      frame.trim_count > PLEAZYNG_STANDARD_DV_MAX_TRIMS || (frame.flags & ~kKnownFlags) || (require_fel && !fel))
    return std::nullopt;
  if (frame.sequence == sequence_ && !SameDvPicture(last_source_, frame)) return std::nullopt;
  StandardDvMetadata meta;
  meta.allow_cm4 = allow_cm4_;
  if (frame.flags & PLEAZYNG_STANDARD_DV_IPT) meta.space = StandardDvColorSpace::kIpt;
  meta.scene_refresh = frame.flags & PLEAZYNG_STANDARD_DV_SCENE_REFRESH;
  std::copy_n(frame.opponent_to_rgb_q13, meta.opponent_to_rgb_q13.size(), meta.opponent_to_rgb_q13.begin());
  std::copy_n(frame.rgb_to_lms_q14, meta.rgb_to_lms_q14.size(), meta.rgb_to_lms_q14.begin());
  meta.source_min_pq = frame.source_min_pq;
  meta.source_max_pq = frame.source_max_pq;
  meta.source_diagonal = frame.source_diagonal;
  std::copy_n(frame.level1, meta.level1.size(), meta.level1.begin());
  for (size_t index = 0; index < frame.trim_count; ++index) {
    auto& trim = meta.level2.emplace_back();
    std::copy_n(frame.trims[index], trim.size(), trim.begin());
  }
  if (frame.flags & PLEAZYNG_STANDARD_DV_ACTIVE_AREA) {
    auto& margins = meta.active_area.emplace();
    std::copy_n(frame.active_area, margins.size(), margins.begin());
  }
  if (block_count) meta.extended_blocks.assign(blocks, blocks + block_count);
  const bool repeat = frame.sequence == sequence_;
  if (repeat) meta.scene_refresh = metadata_.payload[1];
  // A missing picture can carry the only scene refresh. At 24 fps even
  // skipping a whole picture may leave less than 100 ms between flips.
  const bool discontinuity =
      !repeat && (frame.sequence - sequence_ > 1 || frame.pts_ns < pts_ns_ ||
                  static_cast<uint64_t>(frame.pts_ns) - static_cast<uint64_t>(pts_ns_) > 100000000);
  auto packets = PrepareStandardDvPackets(meta, metadata_, discontinuity, frame.width, frame.height);
  if (!packets || (repeat && packets->next_state.payload != metadata_.payload)) return std::nullopt;
  PreparedStandardDvFrame prepared{
      frame.sequence, frame.pts_ns, fel, std::move(*packets),
      target_.peak_pq ? low_latency::SelectTrim(meta, target_.peak_pq) : low_latency::Trim{}};
  prepared.source = frame;
  return prepared;
}

bool StandardDvFrameAdapter::Pack(
    const pleazyng_standard_dv_frame& frame, PreparedStandardDvFrame& prepared, const uint16_t* rgba,
    size_t rgba_stride, size_t rgba_length, uint32_t* target, size_t target_stride, size_t target_length) const {
  prepared.hdr10plus = {};
  if (!rgba || rgba_length < 4 || !prepared.Matches(frame)) return false;
#ifdef _WIN32
  if (target_.peak_pq || static_hdr10_ || plus_version_ >= 0) return false;
#else
  if (static_hdr10_ || plus_version_ >= 0)
    return !target_.peak_pq && hdr10plus::Pack(
                                   plus_version_, frame, rgba, rgba_stride, rgba_length, target, target_stride,
                                   target_length, prepared.hdr10plus);
  if (target_.peak_pq)
    return low_latency::Pack(
        target_, frame, rgba, rgba_stride, rgba_length, target, target_stride, target_length, prepared.trim);
#endif
  const std::array<StandardDvPlane, 3> planes = {
      {{rgba, rgba_stride, rgba_length, 4},
       {rgba + 1, rgba_stride, rgba_length - 1, 4},
       {rgba + 2, rgba_stride, rgba_length - 2, 4}}};
  return PackStandardDvCarrier(
      planes, frame.width, frame.height, prepared.packets, target, target_stride, target_length);
}

void StandardDvFrameAdapter::Presented(PreparedStandardDvFrame frame) {
  if (frame.sequence <= sequence_) return;
  ++pictures_;
  last_source_ = frame.source;
  last_fel_ = frame.fel_composed;
  if (last_fel_) ++fel_pictures_;
  sequence_ = frame.sequence;
  pts_ns_ = frame.pts_ns;
  metadata_ = std::move(frame.packets.next_state);
}

void StandardDvFrameAdapter::Reset() {
  sequence_ = 0;
  pts_ns_ = 0;
  pictures_ = 0;
  fel_pictures_ = 0;
  last_source_ = {};
  last_fel_ = false;
  metadata_ = {};
}

}  // namespace mpv
