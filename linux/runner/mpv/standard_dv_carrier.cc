#include "standard_dv_carrier.h"

#include <algorithm>
#include <limits>
#include <set>
#include <utility>
#if defined(__SSE2__) || defined(_M_X64)
#include <emmintrin.h>
#endif
#if defined(__SSE2__) && defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__)) && !defined(_MSC_VER)
#include <immintrin.h>
#define PLEAZYNG_DV_AVX2_ROWS __attribute__((target("avx2")))
#elif defined(_MSC_VER) && defined(_M_X64) && !defined(_M_ARM64EC) && !defined(__clang__)
#include <windows.h>
#include <immintrin.h>
#ifdef PF_AVX2_INSTRUCTIONS_AVAILABLE
// Keep MSVC's default x64 target. The Windows feature check covers OS
// support for saving YMM registers as well as CPU support.
#define PLEAZYNG_DV_AVX2_ROWS __declspec(noinline)
#endif
#endif

namespace mpv {
namespace {

constexpr size_t kMetadataHeaderBytes = 71;
constexpr size_t kMetadataLimit = 512;
constexpr uint16_t kCodeMax = 4095;

void WriteWord(uint8_t* output, uint16_t word) {
  output[0] = static_cast<uint8_t>(word >> 8);
  output[1] = word & 0xff;
}

void WriteLong(uint8_t* output, uint32_t word) {
  WriteWord(output, static_cast<uint16_t>(word >> 16));
  WriteWord(output + 2, word & 0xffff);
}

unsigned Parity(unsigned word) {
  // At most twelve significant input bits. Portable to MSVC and ARM64.
  word ^= word >> 8;
  word ^= word >> 4;
  return (0x6996u >> (word & 15u)) & 1u;
}

uint32_t PacketCrc(const uint8_t* data, size_t size) {
  uint32_t crc = UINT32_MAX;
  for (size_t index = 0; index < size; ++index) {
    crc ^= uint32_t{data[index]} << 24;
    for (unsigned bit = 0; bit < 8; ++bit) {
      const bool carry = crc & 0x80000000;
      crc <<= 1;
      if (carry) crc ^= 0x04c11db7;
    }
  }
  return crc;
}

bool ValidRaster(int width, int height) {
  return width > 0 && width <= 4096 && (width % 2) == 0 && height > 0 && height <= 2160;
}

bool FitsRaster(size_t stride, size_t length, size_t width, size_t height) {
  return stride >= width && stride <= std::numeric_limits<size_t>::max() / height &&
         length >= stride * (height - 1) + width;
}

#if defined(__SSE2__) || defined(_M_X64)
// The GPU produces interleaved 16-bit Y, Cb, Cr and an unused channel.
// Only process the area after the triplicated metadata. The generic
// packer handles separate planes, parity and the end of a partial row.
bool PackFour(const uint16_t* samples, uint32_t* output) {
  const __m128i a = _mm_loadu_si128(reinterpret_cast<const __m128i*>(samples));
  const __m128i b = _mm_loadu_si128(reinterpret_cast<const __m128i*>(samples + 8));
  const __m128i unused = _mm_set1_epi64x(0x0000f000f000f000LL);
  const __m128i invalid = _mm_and_si128(_mm_or_si128(a, b), unused);
  if (_mm_movemask_epi8(_mm_cmpeq_epi8(invalid, _mm_setzero_si128())) != 0xffff) return false;
  const __m128i yu = _mm_castps_si128(_mm_shuffle_ps(_mm_castsi128_ps(a), _mm_castsi128_ps(b), 0x88));
  const __m128i va = _mm_castps_si128(_mm_shuffle_ps(_mm_castsi128_ps(a), _mm_castsi128_ps(b), 0xdd));
  const __m128i uv = _mm_or_si128(_mm_srli_epi32(yu, 16), _mm_slli_epi32(va, 16));
  const __m128i mean = _mm_avg_epu16(uv, _mm_shuffle_epi32(uv, 0xb1));
  // Alternating Cb and Cr in 32-bit lanes, averaged over adjacent pixels.
  const __m128i c = _mm_and_si128(_mm_shufflelo_epi16(_mm_shufflehi_epi16(mean, 0xd8), 0xd8), _mm_set1_epi32(4095));
  const __m128i y = _mm_and_si128(yu, _mm_set1_epi32(4095));
  const __m128i high_y = _mm_and_si128(_mm_slli_epi32(y, 4), _mm_set1_epi32(0xff00));
  const __m128i high_c = _mm_slli_epi32(_mm_srli_epi32(c, 4), 16);
  const __m128i low =
      _mm_or_si128(_mm_and_si128(y, _mm_set1_epi32(15)), _mm_slli_epi32(_mm_and_si128(c, _mm_set1_epi32(15)), 4));
  _mm_storeu_si128(reinterpret_cast<__m128i*>(output), _mm_or_si128(_mm_or_si128(high_y, high_c), low));
  return true;
}
#endif

#ifdef PLEAZYNG_DV_AVX2_ROWS
// Keep the target-specific instructions and the inner loop together. An
// AVX/SSE transition per group would cost more than the wider shuffle saves.
PLEAZYNG_DV_AVX2_ROWS bool PackRow8(const uint16_t* in, uint32_t* out, int width) {
  const __m256i mask = _mm256_set1_epi64x(0x0000f000f000f000LL);
  const __m128i pick = _mm_setr_epi8(0, 1, -1, -1, 2, 3, -1, -1, 8, 9, -1, -1, 10, 11, -1, -1);
  for (int col = 0; col < width; col += 8, in += 32, out += 8) {
    const auto a = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(in));
    const auto b = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(in + 16));
    if (!_mm256_testz_si256(_mm256_or_si256(a, b), mask)) return false;
    const auto y = _mm256_and_si256(
        _mm256_castps_si256(_mm256_shuffle_ps(_mm256_castsi256_ps(a), _mm256_castsi256_ps(b), 0x88)),
        _mm256_set1_epi32(4095));
    // Each 64-bit pixel contains Cb and Cr in the middle 32 bits. Average
    // each pair once, then interleave Cb for even and Cr for odd pixels.
    const auto uv = _mm256_castps_si256(_mm256_shuffle_ps(
        _mm256_castsi256_ps(_mm256_srli_epi64(a, 16)), _mm256_castsi256_ps(_mm256_srli_epi64(b, 16)), 0x88));
    const auto mean = _mm256_avg_epu16(uv, _mm256_shuffle_epi32(uv, 0xb1));
    const auto c = _mm256_shuffle_epi8(mean, _mm256_broadcastsi128_si256(pick));
    const auto high_y = _mm256_and_si256(_mm256_slli_epi32(y, 4), _mm256_set1_epi32(0xff00));
    const auto high_c = _mm256_slli_epi32(_mm256_srli_epi32(c, 4), 16);
    const auto low = _mm256_or_si256(_mm256_and_si256(y, _mm256_set1_epi32(15)),
                                     _mm256_slli_epi32(_mm256_and_si256(c, _mm256_set1_epi32(15)), 4));
    const auto packed = _mm256_or_si256(_mm256_or_si256(high_y, high_c), low);
    // Lane-local shuffles produced 01 45 23 67. Restore scanout order.
    _mm256_storeu_si256(reinterpret_cast<__m256i*>(out), _mm256_permute4x64_epi64(packed, 0xd8));
  }
  return true;
}
#endif

bool Invertible(const std::array<int16_t, 9>& matrix) {
  const auto [a, b, c, d, e, f, g, h, i] = matrix;
  return int64_t{a} * (e * i - f * h) - int64_t{b} * (d * i - f * g) + int64_t{c} * (d * h - e * g) != 0;
}

uint8_t* AppendBlock(std::vector<uint8_t>& payload, uint8_t level, size_t length) {
  if (payload[70] == PLEAZYNG_STANDARD_DV_MAX_BLOCKS || payload.size() + 5 + length > kMetadataLimit) return nullptr;
  const auto at = payload.size();
  payload.resize(at + 5 + length);
  WriteLong(payload.data() + at, static_cast<uint32_t>(length));
  payload[at + 4] = level;
  ++payload[70];
  return payload.data() + at + 5;
}

template <size_t N>
bool AppendWords(std::vector<uint8_t>& payload, uint8_t level, const std::array<uint16_t, N>& values) {
  auto* output = AppendBlock(payload, level, 2 * N);
  if (!output) return false;
  for (size_t index = 0; index < N; ++index) WriteWord(output + 2 * index, values[index]);
  return true;
}

bool ValidExtendedBlock(const pleazyng_standard_dv_block& block) {
  const auto n = block.length;
  switch (block.level) {
    case 3:
      return n == 6;
    case 4:
      return n == 4;
    case 8:
      return n == 13 || n == 15 || n == 17 || n == 23 || n == 29;
    case 9:
      return n == (block.data[0] == 255 ? 17 : 1);
    case 10:
      return n == (block.data[5] == 255 ? 22 : 6);
    case 11:
      return n == 4 && block.data[0] <= 15 && !(block.data[1] & 7) && !block.data[2] && !block.data[3];
    case 254:
      return n == 2;
    default:
      return false;
  }
}

bool AppendExtendedBlock(std::vector<uint8_t>& payload, const pleazyng_standard_dv_block& block) {
  auto* output = AppendBlock(payload, block.level, block.length);
  if (!output) return false;
  std::copy_n(block.data, block.length, output);
  return true;
}

std::vector<uint8_t> BuildPayload(const StandardDvMetadata& meta, bool refresh, int width, int height) {
  if (meta.source_min_pq > meta.source_max_pq || meta.source_max_pq > kCodeMax ||
      !Invertible(meta.opponent_to_rgb_q13) || !Invertible(meta.rgb_to_lms_q14) || meta.level1[0] > meta.level1[2] ||
      meta.level1[2] > meta.level1[1] || meta.level1[1] > kCodeMax ||
      meta.level2.size() > (kMetadataLimit - kMetadataHeaderBytes) / 19 ||
      meta.extended_blocks.size() > PLEAZYNG_STANDARD_DV_MAX_BLOCKS)
    return {};
  if (meta.active_area) {
    const auto& [left, right, top, bottom] = *meta.active_area;
    if (left + right >= width || top + bottom >= height || left > kCodeMax || right > kCodeMax) return {};
  }
  const bool ipt = meta.space == StandardDvColorSpace::kIpt;
  std::vector<uint8_t> payload(kMetadataHeaderBytes, 0);
  payload[1] = refresh;
  for (size_t index = 0; index < 9; ++index) {
    WriteWord(payload.data() + 2 + 2 * index, meta.opponent_to_rgb_q13[index]);
    WriteWord(payload.data() + 32 + 2 * index, meta.rgb_to_lms_q14[index]);
  }
  WriteLong(payload.data() + 20, ipt ? 0 : (1u << 24));
  WriteLong(payload.data() + 24, 1u << 27);
  WriteLong(payload.data() + 28, 1u << 27);
  WriteWord(payload.data() + 50, UINT16_MAX);
  payload[60] = 12;
  payload[61] = ipt ? 2 : 0;
  payload[62] = 1;
  payload[63] = 1;
  WriteWord(payload.data() + 64, meta.source_min_pq);
  WriteWord(payload.data() + 66, meta.source_max_pq);
  WriteWord(payload.data() + 68, meta.source_diagonal);
  if (!AppendWords(payload, 1, meta.level1)) return {};
  std::set<uint16_t> trim_peaks;
  for (const auto& trim : meta.level2) {
    if (!trim_peaks.insert(trim.front()).second ||
        std::any_of(trim.begin(), trim.end() - 1, [](uint16_t word) { return word > kCodeMax; }) ||
        (trim.back() > kCodeMax && trim.back() != UINT16_MAX) || !AppendWords(payload, 2, trim))
      return {};
  }
  std::set<std::pair<uint8_t, uint8_t>> keys;
  std::vector<const pleazyng_standard_dv_block*> cm4;
  for (const auto& block : meta.extended_blocks) {
    const uint8_t index = block.level == 8 || block.level == 10 ? block.data[0] : 0;
    if (!ValidExtendedBlock(block) || !keys.emplace(block.level, index).second) return {};
    if (block.level == 4) {
      if (!AppendExtendedBlock(payload, block)) return {};
    } else {
      cm4.push_back(&block);
    }
  }
  if (meta.active_area && !AppendWords(payload, 5, *meta.active_area)) return {};
  std::stable_sort(cm4.begin(), cm4.end(), [](const auto* a, const auto* b) { return a->level < b->level; });
  for (const auto* block : cm4) {
    if (!AppendExtendedBlock(payload, *block)) return {};
  }
  return payload;
}

}  // namespace

std::optional<StandardDvPacketBatch> PrepareStandardDvPackets(
    const StandardDvMetadata& metadata, const StandardDvPacketState& presented, bool refresh, int width, int height) {
  if (!ValidRaster(width, height) || presented.metadata_id > 15) return std::nullopt;
  StandardDvPacketBatch batch;
  auto& next = batch.next_state;
  next.payload = BuildPayload(metadata, refresh || presented.payload.empty() || metadata.scene_refresh, width, height);
  if (next.payload.empty()) return std::nullopt;
  next.metadata_id = (presented.metadata_id + (!presented.payload.empty() && presented.payload != next.payload)) & 15;
  size_t remaining = next.payload.size();
  for (auto& packet : batch.packets) {
    const bool first = batch.count == 0;
    const size_t data_offset = first ? 5 : 3;
    const size_t crc_offset = packet.size() - sizeof(uint32_t);
    const size_t data_size = std::min(remaining, crc_offset - data_offset);
    const bool last = data_size == remaining;
    packet[0] = (first ? (last ? 0 : 1) : (last ? 3 : 2)) << 6;
    packet[1] = static_cast<uint8_t>((next.metadata_id << 4) | next.metadata_id);
    if (first) WriteWord(packet.data() + 3, static_cast<uint16_t>(next.payload.size()));
    std::copy_n(next.payload.end() - remaining, data_size, packet.begin() + data_offset);
    WriteLong(packet.data() + crc_offset, PacketCrc(packet.data(), crc_offset));
    ++batch.count;
    remaining -= data_size;
    if (last) break;
  }
  if (remaining || batch.count * StandardDvPacketBatch::kPixelsPerPacket > static_cast<size_t>(width) * height)
    return std::nullopt;
  return batch;
}

bool PackStandardDvCarrier(
    const std::array<StandardDvPlane, 3>& planes, int width, int height, const StandardDvPacketBatch& packets,
    uint32_t* output, size_t output_stride, size_t output_length) {
  if (!ValidRaster(width, height) || !output || !FitsRaster(output_stride, output_length, width, height) ||
      packets.count == 0 || packets.count > packets.packets.size() ||
      packets.count * StandardDvPacketBatch::kPixelsPerPacket > static_cast<size_t>(width) * height)
    return false;
  for (const auto& plane : planes) {
    if (!plane.samples || !plane.step || plane.step > 4 ||
        !FitsRaster(plane.stride, plane.length, (width - 1) * plane.step + 1, height))
      return false;
  }
  const size_t metadata_pixels = packets.count * StandardDvPacketBatch::kPixelsPerPacket;
#if defined(__SSE2__) || defined(_M_X64)
  const bool rgba = planes[0].step == 4 && planes[1].step == 4 && planes[2].step == 4 &&
                    planes[0].stride == planes[1].stride && planes[0].stride == planes[2].stride &&
                    planes[0].samples + 1 == planes[1].samples && planes[0].samples + 2 == planes[2].samples &&
                    FitsRaster(planes[0].stride, planes[0].length, 4 * width, height);
#endif
#ifdef PLEAZYNG_DV_AVX2_ROWS
#ifdef _MSC_VER
  static const bool avx2 = IsProcessorFeaturePresent(PF_AVX2_INSTRUCTIONS_AVAILABLE) != FALSE;
  const bool wide = rgba && avx2;
#else
  const bool wide = rgba && __builtin_cpu_supports("avx2");
#endif
#endif
  size_t pixel = 0;
  for (int row = 0; row < height; ++row) {
    const auto* luma = planes[0].samples + row * planes[0].stride;
    const auto* cb = planes[1].samples + row * planes[1].stride;
    const auto* cr = planes[2].samples + row * planes[2].stride;
    auto* target = output + row * output_stride;
    int col = 0;
#if defined(__SSE2__) || defined(_M_X64)
    if (rgba && pixel >= metadata_pixels) {
#ifdef PLEAZYNG_DV_AVX2_ROWS
      if (wide) {
        col = width & ~7;
        if (!PackRow8(luma, target, col)) return false;
        pixel += col;
      }
#endif
      for (; col + 4 <= width; col += 4, pixel += 4)
        if (!PackFour(luma + col * 4, target + col)) return false;
    }
#endif
    for (; col < width; col += 2) {
      const uint16_t y0 = luma[col * planes[0].step], y1 = luma[(col + 1) * planes[0].step];
      const uint16_t cb0 = cb[col * planes[1].step], cb1 = cb[(col + 1) * planes[1].step];
      const uint16_t cr0 = cr[col * planes[2].step], cr1 = cr[(col + 1) * planes[2].step];
      if ((y0 | y1 | cb0 | cb1 | cr0 | cr1) > kCodeMax) return false;
      const uint32_t chroma[2] = {(cb0 + cb1 + 1u) / 2u, (cr0 + cr1 + 1u) / 2u};
      for (int component = 0; component < 2; ++component, ++pixel) {
        const uint32_t y = component ? y1 : y0;
        uint32_t c = chroma[component];
        if (pixel < metadata_pixels) {
          const auto& packet = packets.packets[pixel / StandardDvPacketBatch::kPixelsPerPacket];
          const unsigned bit = pixel % (8u * packet.size());
          const unsigned data = (packet[bit / 8] >> (7 - bit % 8)) & 1u;
          c = (c & ~1u) | (data ^ Parity((c >> 1) ^ y));
        }
        target[col + component] = ((c >> 4) << 16) | ((y >> 4) << 8) | ((c & 15) << 4) | (y & 15);
      }
    }
  }
  return true;
}

}  // namespace mpv
