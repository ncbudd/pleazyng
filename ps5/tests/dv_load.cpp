// SPDX-License-Identifier: GPL-3.0-or-later
// Host emulator. Run the real PS5 queue, metadata and raster code on
// changing 12-bit reconstructed samples. No decoder, GPU or HDMI device.
#include <chrono>
#include <cstdio>
#include <condition_variable>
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
  const bool pipeline = argc == 5 && std::string(argv[4]) == "--pipeline";
  if (argc > 4 && !pipeline && !trace) return 2;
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
  const auto epoch = stream.epoch();
  std::vector<uint16_t> expected(frames);
  auto offset = [](int i) { return 16384 + (i * 7919LL) % (area - 16384); };
  auto produce = [&](int i) {
    auto sample = offset(i);
    source.get()[sample] ^= 193;
    expected[i] = source.get()[sample];
    m.level1[2] = 1000 + i % 800;
    return stream.enqueue(epoch, m, source, words, w, h, i * 1000000LL / fps);
  };
  // Match the decoder's three-picture queue. Keep serial mode for measuring
  // the whole conversion and include any queue wait in the flip deadline.
  std::thread producer;
  std::mutex lock;
  std::condition_variable ready;
  int written = 0, retired = 0;
  bool failed = false;
  const auto cold = Clock::now();
  if (pipeline) {
    producer = std::thread([&] {
      std::unique_lock<std::mutex> guard(lock);
      while (written < frames) {
        ready.wait(guard, [&] { return done || written - retired < 3; });
        if (done) break;
        guard.unlock();
        const bool ok = produce(written);
        guard.lock();
        failed = !ok;
        if (ok) ++written;
        ready.notify_one();
        if (!ok) break;
      }
    });
    std::unique_lock<std::mutex> guard(lock);
    ready.wait(guard, [&] { return written == 3 || failed; });
  }
  const auto start = Clock::now();
  for (int i = 0; i < frames; ++i) {
    const auto due = [&](int n) { return start + std::chrono::nanoseconds(n * 1000000000LL / fps); };
    std::this_thread::sleep_until(due(i));
    const auto begin = Clock::now();
    if (pipeline) {
      std::unique_lock<std::mutex> guard(lock);
      ready.wait(guard, [&] { return written > i || failed; });
      if (failed) {
        ++errors;
        break;
      }
    } else if (!produce(i)) {
      ++errors;
      break;
    }
    const auto pts = i * 1000000LL / fps;
    auto frame = stream.acquire(epoch, pts, sink, 97);
    if (!frame || frame->pts != pts || !frame->infoframes.intact() || frame->infoframes.avi[7] != 97 ||
        frame->infoframes.vendor[7] != 2 || !frame->packets) {
      ++errors;
      break;
    }
    const auto pixel = frame->raster.get()[offset(i)];
    if ((((pixel >> 4) & 0xff0) | (pixel & 15)) != expected[i] || !stream.complete(frame->ticket, true)) {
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
    if (pipeline) {
      std::lock_guard<std::mutex> guard(lock);
      ++retired;
      ready.notify_one();
    }
    const auto end = Clock::now();
    times.push_back(std::chrono::duration<double, std::milli>(end - begin).count());
    over += times.back() > 1000. / fps;
    late += end > due(i + 1);
  }
  const auto elapsed = std::chrono::duration<double>(Clock::now() - start).count();
  {
    std::lock_guard<std::mutex> guard(lock);
    done = true;
    ready.notify_one();
  }
  if (producer.joinable()) producer.join();
  for (auto& worker : stress) worker.join();
  if (errors || times.size() != size_t(frames)) return 1;
  if (trace) return 0;
  if (pipeline) std::printf("Three-picture prebuffer %.3f ms. Flip timings include producer waits.\n",
                            std::chrono::duration<double, std::milli>(start - cold).count());
  std::sort(times.begin(), times.end());
  std::printf(
      "EMULATION PS5 3840x2160 %d fps %d stress workers. %d frames in %.2f s. "
      "p50 %.3f p95 %.3f p99 %.3f max %.3f ms. %d over budget, %d late including scheduling.\n",
      fps, workers, frames, elapsed, times[frames / 2], times[frames * 95 / 100], times[frames * 99 / 100],
      times.back(), over, late);
  return late ? 3 : 0;
}
