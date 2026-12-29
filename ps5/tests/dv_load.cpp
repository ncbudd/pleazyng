// SPDX-License-Identifier: GPL-3.0-or-later
// Host emulator. Run the real PS5 queue, metadata and raster code on
// changing 12-bit reconstructed samples. No decoder, GPU or HDMI device.
#include <chrono>
#include <cstdio>
#include <string>
#include <thread>

#include "../native/dv_output.hpp"
#include "edid.hpp"

int main(int argc, char** argv) {
  using namespace plzdv;
  using Clock = std::chrono::steady_clock;
  constexpr int w = 3840, h = 2160, area = w * h, words = area * 3 / 2;
  const int seconds = argc > 1 ? std::atoi(argv[1]) : 120;
  const int fps = argc > 2 ? std::atoi(argv[2]) : 24;
  const int workers = argc > 3 ? std::atoi(argv[3]) : 2;
  if (seconds < 1 || seconds > 3600 || (fps != 24 && fps != 60) || workers < 0 || workers > 8) return 2;
  const bool trace = argc == 5 && std::string(argv[4]) == "--prefixes";
  if (trace && (seconds != 1 || fps != 24 || workers)) return 2;
  auto edid = fixture::standard();
  const auto sink = parseEdid(edid.data(), edid.size());
  auto source = std::shared_ptr<uint16_t>(new uint16_t[words], std::default_delete<uint16_t[]>());
  for (int i = 0; i < words; ++i) source.get()[i] = (i * 47 + i / 659 + 23) % 4096;
  StandardDvMetadata m;
  m.opponent_to_rgb_q13 = {9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0};
  m.rgb_to_lms_q14 = {7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962};
  m.source_min_pq = 16;
  m.source_max_pq = 3079;
  m.source_diagonal = 42;
  m.level1 = {50, 2999, 1200};
  m.level2 = {{3079, 2010, 2012, 2120, 2000, 2022, UINT16_MAX}, {2099, 2030, 2020, 2080, 2040, 1980, 5}};
  Stream stream;
  std::atomic<bool> done{false};
  std::atomic<uint64_t> checksum{0};
  std::vector<std::thread> stress;
  for (int i = 0; i < workers; i++)
    stress.emplace_back([&, i] {
      std::vector<uint32_t> pixels(1024 * 1024, i);
      while (!done.load(std::memory_order_relaxed)) {
        for (auto& x : pixels) x = x * 1664525u + 1013904223u;
        checksum.fetch_add(rgbCrc(pixels.data(), pixels.size()), std::memory_order_relaxed);
      }
    });
  const int frames = seconds * fps;
  std::vector<double> times;
  times.reserve(frames);
  int late = 0, over = 0, errors = 0;
  const auto start = Clock::now();
  for (int i = 0; i < frames; ++i) {
    const auto due = [&](int n) { return start + std::chrono::nanoseconds(n * 1000000000LL / fps); };
    std::this_thread::sleep_until(due(i));
    const auto begin = Clock::now();
    int sample = 16384 + (i * 7919LL) % (area - 16384);
    source.get()[sample] ^= 193;
    m.level1[2] = 1000 + i % 800;
    const auto epoch = stream.epoch();
    const auto pts = i * 1000000LL / fps;
    if (!stream.enqueue(epoch, m, source, words, w, h, pts)) {
      ++errors;
      break;
    }
    auto frame = stream.acquire(epoch, pts, sink, 97);
    if (!frame || frame->pts != pts || !frame->infoframes.intact() || frame->infoframes.avi[7] != 97 ||
        frame->infoframes.vendor[7] != 2 || !frame->packets) {
      ++errors;
      break;
    }
    const auto pixel = frame->raster.get()[sample];
    if ((((pixel >> 4) & 0xff0) | (pixel & 15)) != source.get()[sample] || !stream.complete(frame->ticket, true)) {
      ++errors;
      break;
    }
    if (trace) {
      for (int j = 0; j < 5 * 3072; ++j) {
        auto rgb = frame->raster.get()[j];
        for (auto shift : {16, 8, 0})
          if (std::putchar((rgb >> shift) & 255) == EOF) return 1;
      }
    }
    const auto end = Clock::now();
    times.push_back(std::chrono::duration<double, std::milli>(end - begin).count());
    over += times.back() > 1000. / fps;
    late += end > due(i + 1);
  }
  const auto elapsed = std::chrono::duration<double>(Clock::now() - start).count();
  done = true;
  for (auto& worker : stress) worker.join();
  if (errors || times.size() != size_t(frames)) return 1;
  if (trace) return 0;
  std::sort(times.begin(), times.end());
  std::printf(
      "EMULATION PS5 3840x2160 %d fps %d stress workers. %d frames in %.2f s. "
      "p50 %.3f p95 %.3f p99 %.3f max %.3f ms. %d over budget, %d late including scheduling.\n",
      fps, workers, frames, elapsed, times[frames / 2], times[frames * 95 / 100], times[frames * 99 / 100],
      times.back(), over, late);
  return late ? 3 : 0;
}
