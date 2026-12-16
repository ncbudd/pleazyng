#include "../../../shared/tv_mpv/hd_detail.h"
#include "../../../shared/tv_mpv/hd_detail_10.h"
#include <cassert>

int main() {
  using pleazyng_tv::supportsHdDecoder;
  assert(supportsHdDecoder("no", "yuv420p"));
  assert(supportsHdDecoder("no", "nv12"));
  assert(supportsHdDecoder("v4l2m2m-copy", "p010"));
  assert(!supportsHdDecoder("no", "yuv420p10"));
  assert(!supportsHdDecoder("", ""));
  assert(!supportsHdDecoder("unknown", "yuv420p"));
  std::vector<uint8_t> rows;
  for (int w : {3, 9, 1280, 1920}) {
    const int stride = 4 * w + 16;
    std::vector<uint8_t> image(stride * 5, 100);
    const int x = 2 * stride + (w / 2) * 4;
    auto run = [&](int value) {
      std::fill(image.begin(), image.end(), 100);
      image[x] = value;
      image[x + 3] = 255;
      pleazyng_tv::enhanceHd(image.data(), w, 5, stride, rows);
      assert(image[x + 3] == 255 && image[x + 1] == 100);
      for (int y = 0; y < 5; ++y)
        for (int i = 4 * w; i < stride; ++i) assert(image[y * stride + i] == 100);
      return image[x];
    };
    assert(run(100) == 100);
    assert(run(106) < 106 && run(94) > 94);
    assert(run(120) == 124 && run(80) == 76);
    assert(run(254) == 255 && run(1) == 0);
    assert(run(100) == 100);  // No previous frame retained.
  }
  // Include a scalar tail and padding on every plane.
  uint16_t y[3][36], u[2][20], v[2][20];
  uint8_t out[3][144];
  uint8_t* planes[] = {reinterpret_cast<uint8_t*>(y), reinterpret_cast<uint8_t*>(u), reinterpret_cast<uint8_t*>(v)};
  ptrdiff_t strides[] = {sizeof(y[0]), sizeof(u[0]), sizeof(v[0])};
  auto convert = [&](int level, int center, int cb = 512, int cr = 512) {
    for (auto& row : y) std::fill_n(row, 36, level);
    for (auto& row : u) std::fill_n(row, 20, cb);
    for (auto& row : v) std::fill_n(row, 20, cr);
    for (auto& row : out) std::fill_n(row, 144, 17);
    y[1][16] = center;
    pleazyng_tv::detail10(out[0], 144, 33, 3, planes, strides);
    for (auto& row : out) {
      for (int i = 3; i < 132; i += 4) assert(row[i] == 255);
      for (int i = 132; i < 144; ++i) assert(row[i] == 17);
    }
    return out[1][64];
  };
  assert(convert(64, 64) == 0 && out[2][128] == 0);
  assert(convert(940, 940) == 255 && out[2][128] == 255);
  assert(convert(250, 250, 409, 960) >= 254 && out[1][65] <= 1 && out[1][66] <= 1);
  assert(convert(400, 420) < 103);
  assert(convert(400, 500) >= 130 && out[1][64] <= 132);
  return 0;
}
