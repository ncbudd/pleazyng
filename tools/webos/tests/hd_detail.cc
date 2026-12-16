#include "../../../shared/tv_mpv/hd_detail.h"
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
  return 0;
}
