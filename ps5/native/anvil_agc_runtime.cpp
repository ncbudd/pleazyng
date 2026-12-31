// SPDX-License-Identifier: GPL-3.0-or-later
#include <pleazyng/anvil_compute.h>

#if __has_include(<openagc/runtime.h>)
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <new>
#include <pleazyng/anvil_agc.hpp>
#include <pleazyng/anvil_graph.hpp>

#ifndef PLZ_ANVIL_ASSET_ROOT
#define PLZ_ANVIL_ASSET_ROOT "/app0/assets/pleazyng"
#endif

namespace {
bool readAsset(const char* name, size_t limit, void** bytes, size_t* size) {
  char path[512];
  int length = std::snprintf(path, sizeof(path), "%s/%s", PLZ_ANVIL_ASSET_ROOT, name);
  if (length < 0 || size_t(length) >= sizeof(path)) return false;
  FILE* file = std::fopen(path, "rb");
  if (!file) return false;
  bool ok = false;
  if (std::fseek(file, 0, SEEK_END) == 0) {
    long end = std::ftell(file);
    if (end > 0 && size_t(end) <= limit && std::fseek(file, 0, SEEK_SET) == 0) {
      void* data = std::malloc(size_t(end));
      if (data && std::fread(data, 1, size_t(end), file) == size_t(end)) {
        *bytes = data;
        *size = size_t(end);
        ok = true;
      } else
        std::free(data);
    }
  }
  std::fclose(file);
  return ok;
}

struct Session {
  int quality = 0, width = 0, height = 0;
  AgcBuffer arena = nullptr;
  AgcMemory backing = nullptr;
  void* mapped = nullptr;
  AgcCommandBuffer command = nullptr;
  AgcFence fence = nullptr;
  plzanvil::GraphQueue* graph = nullptr;
};

class Runtime {
  std::mutex mutex_;
  AgcDevice device_ = nullptr;
  AgcQueue queue_ = nullptr;
  plzanvil::Pipeline pipeline_;
  Session session_;
  // Protected by mutex_. Only one decoder may write the shared arena or
  // consume its output between prepare and end_frame.
  plz_compute* borrower_ = nullptr;
  // The model layout depends on the network alone. Keep its immutable
  // GPU buffer across arena resizes and release the host copy after upload.
  const plz_spec* cachedSpec_ = nullptr;
  AgcBuffer model_ = nullptr;
  bool modelReady_ = false;
  unsigned clients_ = 0;
  bool disabled_ = false;

  bool ensureDevice() {
    if (device_ && queue_ && pipeline_.get()) return true;
    if (disabled_) return false;
    AgcDeviceDesc deviceDesc = AGC_DEVICE_DESC_INIT;
    deviceDesc.required_capability_bits = AGC_RUNTIME_CAP_COMPUTE | AGC_RUNTIME_CAP_RESOURCE_OBJECTS |
                                          AGC_RUNTIME_CAP_SHADER_OBJECTS | AGC_RUNTIME_CAP_PIPELINE_OBJECTS |
                                          AGC_RUNTIME_CAP_COMMAND_BUFFERS | AGC_RUNTIME_CAP_BINARY_FENCES |
                                          AGC_RUNTIME_CAP_ASYNC_COMPUTE_QUEUE;
    int32_t result = agcCreateDevice(&deviceDesc, &device_);
    if (result != AGC_OK) {
      disabled_ = true;
      return false;
    }
    AgcQueueDesc queueDesc = AGC_QUEUE_DESC_INIT;
    queueDesc.type = kAgcQueueCompute;
    result = agcCreateQueue(device_, &queueDesc, &queue_);
    if (result != AGC_OK) {
      disabled_ = true;
      return false;
    }
    void *binary = nullptr, *reflectionBytes = nullptr;
    size_t binarySize = 0, reflectionSize = 0;
    bool loaded = readAsset("anvil.sb", 16u * 1024u * 1024u, &binary, &binarySize) &&
                  readAsset("anvil.reflection", sizeof(AgcShaderReflection), &reflectionBytes, &reflectionSize) &&
                  reflectionSize == sizeof(AgcShaderReflection);
    if (loaded) result = pipeline_.open(device_, binary, binarySize, reflectionBytes, reflectionSize);
    std::free(binary);
    std::free(reflectionBytes);
    if (!loaded || result != AGC_OK) {
      disabled_ = true;
      return false;
    }
    return true;
  }

  bool closeModel() {
    if (model_ && agcDestroyBuffer(model_) != AGC_OK) return false;
    model_ = nullptr;
    cachedSpec_ = nullptr;
    modelReady_ = false;
    return true;
  }

  bool closeSession(uint64_t timeoutNs) {
    if (session_.graph) {
      if (session_.graph->inFlight() && session_.graph->drain(timeoutNs) != AGC_OK) return false;
      modelReady_ = session_.graph->modelAcquired();
      if (!session_.graph->healthy()) cachedSpec_ = nullptr;
      delete session_.graph;
      session_.graph = nullptr;
    }
    if (session_.fence) {
      if (agcDestroyFence(session_.fence) != AGC_OK) return false;
      session_.fence = nullptr;
    }
    if (session_.command) {
      if (agcDestroyCommandBuffer(session_.command) != AGC_OK) return false;
      session_.command = nullptr;
    }
    if (session_.arena) {
      if (agcDestroyBuffer(session_.arena) != AGC_OK) return false;
      session_.arena = nullptr;
    }
    if (session_.mapped) {
      if (agcUnmapMemory(session_.backing) != AGC_OK) return false;
      session_.mapped = nullptr;
    }
    if (session_.backing) {
      if (agcDestroyMemory(session_.backing) != AGC_OK) return false;
      session_.backing = nullptr;
    }
    session_ = Session{};
    return true;
  }

  bool createSession(int quality, int width, int height) {
    const plz_spec* spec = quality == 1 ? &plz_s : quality == 2 ? &plz_m :
                          quality == PLZ_ANVIL_COMPACT_QUALITY ? &plz_l : nullptr;
    if (!spec) return false;
    const auto layout = plzanvil::Layout::plan(*spec, width, height, 256);
    if (!layout.bytes) return false;
    const size_t weightBytes = size_t(spec->floats) * sizeof(float);
    const size_t uploadBytes = layout.modelBytes;
    AgcBufferDesc desc = AGC_BUFFER_DESC_INIT;
    desc.usage = AGC_BUFFER_USAGE_STORAGE_BIT;
    if (cachedSpec_ != spec) {
      const char* modelName = quality == 1 ? "anvil-s.bin" : quality == 2 ? "anvil-m.bin" : "anvil-l.bin";
      void* weights = nullptr;
      size_t length = 0;
      if (!readAsset(modelName, weightBytes, &weights, &length) || length != weightBytes) {
        std::free(weights);
        return false;
      }
      float* packed = static_cast<float*>(std::malloc(uploadBytes));
      if (!packed) {
        std::free(weights);
        return false;
      }
      layout.packWeights(*spec, static_cast<const float*>(weights), packed);
      std::free(weights);
      // No command references the old buffer after closeSession. Only
      // publish the new model after every byte was uploaded successfully.
      if (!closeModel()) {
        std::free(packed);
        return false;
      }
      desc.flags = AGC_BUFFER_CREATE_UPLOAD_BIT;
      desc.size = uploadBytes;
      int32_t result = agcCreateBuffer(device_, &desc, &model_);
      if (result == AGC_OK) result = agcWriteBuffer(model_, 0, packed, uploadBytes);
      std::free(packed);
      if (result != AGC_OK) {
        closeModel();
        return false;
      }
      cachedSpec_ = spec;
    }
    desc.flags = AGC_BUFFER_CREATE_UPLOAD_BIT | AGC_BUFFER_CREATE_READBACK_BIT;
    desc.size = layout.bytes;
    // At UHD the two host mirrors would cost 284.77 MiB and two copies
    // per attempt. Keep the ordinary upload/readback path for tiny Fast
    // graphs and for backends that cannot place a mapped arena.
    AgcMemoryDesc memory = AGC_MEMORY_DESC_INIT;
    memory.size = layout.bytes;
    if (width * height >= 512 * 512 && agcCreateMemory(device_, &memory, &session_.backing) == AGC_OK) {
      if (agcMapMemory(session_.backing, 0, layout.bytes, &session_.mapped) == AGC_OK) {
        if (agcCreatePlacedBuffer(device_, &desc, session_.backing, 0, &session_.arena) != AGC_OK) {
          if (agcUnmapMemory(session_.backing) != AGC_OK) return false;
          session_.mapped = nullptr;
        }
      }
      if (!session_.arena) {
        if (agcDestroyMemory(session_.backing) != AGC_OK) return false;
        session_.backing = nullptr;
      }
    }
    if (!session_.arena && agcCreateBuffer(device_, &desc, &session_.arena) != AGC_OK) return false;
    AgcCommandBufferDesc commandDesc = AGC_COMMAND_BUFFER_DESC_INIT;
    commandDesc.queue_type = kAgcQueueCompute;
    commandDesc.capacity_dwords = 65536;
    int32_t result = agcCreateCommandBuffer(device_, &commandDesc, &session_.command);
    if (result != AGC_OK) return false;
    AgcFenceDesc fenceDesc = AGC_FENCE_DESC_INIT;
    result = agcCreateFence(device_, &fenceDesc, &session_.fence);
    if (result != AGC_OK) return false;
    session_.quality = quality;
    session_.width = width;
    session_.height = height;
    session_.graph = new (std::nothrow) plzanvil::GraphQueue(
        queue_, session_.command, pipeline_.get(), model_, session_.arena, session_.fence, *spec, quality, width,
        height, session_.backing, session_.mapped, modelReady_);
    return session_.graph != nullptr;
  }

  static int prepare(plz_compute* frame, int quality, int width, int height, int64_t deadline, int64_t (*now)(void)) {
    if (!frame || !frame->owner || !now) return PLZ_REFINE_UNAVAILABLE;
    return static_cast<Runtime*>(frame->owner)->configure(frame, quality, width, height, deadline, now);
  }

  static int run(plz_compute* frame, int64_t deadline, int64_t (*now)(void)) {
    if (!frame || !frame->owner || !now) return PLZ_REFINE_UNAVAILABLE;
    return static_cast<Runtime*>(frame->owner)->execute(frame, deadline, now);
  }

  bool matchesSession(int quality, int width, int height) const {
    return session_.quality == quality && session_.width == width && session_.height == height &&
           session_.graph && session_.graph->healthy();
  }

  int ensureSession(int quality, int width, int height, int64_t deadline, int64_t (*now)(void)) {
    if (matchesSession(quality, width, height))
      return PLZ_REFINE_APPLIED;
    if (!closeSession(0)) return PLZ_REFINE_DEADLINE;
    if (deadline && now() >= deadline) return PLZ_REFINE_DEADLINE;
    if (!createSession(quality, width, height)) {
      closeSession(0);
      return PLZ_REFINE_UNAVAILABLE;
    }
    return PLZ_REFINE_APPLIED;
  }

  // A different decoder may be waiting for its GPU fence under this lock.
  // Live playback must keep its motion midpoint instead of waiting behind it.
  bool acquire(std::unique_lock<std::mutex>& guard, int64_t deadline) {
    if (deadline) return guard.try_lock();
    guard.lock();
    return true;
  }

  int configure(plz_compute* frame, int quality, int width, int height, int64_t deadline, int64_t (*now)(void)) {
    if ((quality != 1 && quality != 2 && quality != PLZ_ANVIL_COMPACT_QUALITY) ||
        width < 16 || width > 4096 || height < 16 || height > 2160 ||
        ((width | height) & 15))
      return PLZ_REFINE_UNAVAILABLE;
    if (deadline && now() >= deadline) return PLZ_REFINE_DEADLINE;
    std::unique_lock<std::mutex> guard(mutex_, std::defer_lock);
    if (!acquire(guard, deadline)) return PLZ_REFINE_DEADLINE;
    if (deadline && now() >= deadline) return PLZ_REFINE_DEADLINE;
    if (borrower_) return PLZ_REFINE_DEADLINE;
    if (!ensureDevice()) return PLZ_REFINE_UNAVAILABLE;
    // Do not publish smaller buffers with the previous dimensions when
    // draining the old queue or preparing the new session fails.
    const bool cached = matchesSession(quality, width, height);
    int ready = ensureSession(quality, width, height, deadline, now);
    if (ready != PLZ_REFINE_APPLIED) return ready;
    if (deadline && now() >= deadline) return cached ? PLZ_REFINE_DEADLINE : PLZ_REFINE_SESSION_READY_LATE;
    // Check copied sessions before doing CPU alignment too. A late command
    // must release the shared arena before either path can use it again.
    if (session_.graph->inFlight() && session_.graph->drain(0) != AGC_OK) return PLZ_REFINE_DEADLINE;
    size_t inputBytes = size_t(width) * height * 6 * sizeof(float);
    size_t outputBytes = size_t(width) * height * 3 * sizeof(float);
    if (session_.mapped) {
      float *input = nullptr, *output = nullptr;
      int result = session_.graph->borrow(input, output);
      if (result != PLZ_REFINE_APPLIED) return result;
      std::free(frame->input);
      std::free(frame->output);
      frame->input = input;
      frame->output = output;
      frame->end_frame = endFrame;
      borrower_ = frame;
    } else if (frame->width != width || frame->height != height || !frame->input || !frame->output) {
      void *input = std::malloc(inputBytes), *output = std::malloc(outputBytes);
      if (!input || !output) {
        std::free(input);
        std::free(output);
        return PLZ_REFINE_UNAVAILABLE;
      }
      std::free(frame->input);
      std::free(frame->output);
      frame->input = static_cast<float*>(input);
      frame->output = static_cast<float*>(output);
    }
    frame->quality = quality;
    frame->width = width;
    frame->height = height;
    frame->delta_flags = 0;
    frame->pair_format = PLZ_PAIR_RGB;
    frame->input_bytes = inputBytes;
    frame->output_bytes = outputBytes;
    frame->context = this;
    frame->run = run;
    return PLZ_REFINE_APPLIED;
  }

  int execute(plz_compute* frame, int64_t deadline, int64_t (*now)(void)) {
    std::unique_lock<std::mutex> guard(mutex_, std::defer_lock);
    if (!acquire(guard, deadline)) return PLZ_REFINE_DEADLINE;
    if (borrower_ && borrower_ != frame) return PLZ_REFINE_DEADLINE;
    int ready = ensureSession(frame->quality, frame->width, frame->height, deadline, now);
    if (ready != PLZ_REFINE_APPLIED) return ready;
    plz_compute dispatch = *frame;
    dispatch.context = session_.graph;
    return plzanvil::GraphQueue::execute(&dispatch, deadline, now);
  }

  static void endFrame(plz_compute* frame) {
    auto* self = static_cast<Runtime*>(frame->owner);
    std::lock_guard<std::mutex> guard(self->mutex_);
    if (self->borrower_ != frame) return;
    frame->input = frame->output = nullptr;
    frame->input_bytes = frame->output_bytes = 0;
    frame->end_frame = nullptr;
    frame->run = nullptr;
    self->borrower_ = nullptr;
  }

  static void release(plz_compute* frame) {
    if (!frame) return;
    if (frame->end_frame) frame->end_frame(frame);
    Runtime* self = static_cast<Runtime*>(frame->owner);
    if (self) {
      std::lock_guard<std::mutex> guard(self->mutex_);
      if (self->clients_) --self->clients_;
      if (!self->clients_ && self->closeSession(100000000) && self->closeModel()) {
        if (self->pipeline_.get()) self->pipeline_.close();
        if (self->queue_ && agcDestroyQueue(self->queue_) == AGC_OK) self->queue_ = nullptr;
        if (self->device_ && agcDestroyDevice(self->device_) == AGC_OK) self->device_ = nullptr;
      }
    }
    std::free(frame->input);
    std::free(frame->output);
    *frame = plz_compute{};
  }

 public:
  int attach(plz_compute* frame) {
    if (!frame) return 0;
    std::lock_guard<std::mutex> guard(mutex_);
    if (frame->owner == this) return 1;
    if (frame->owner) return 0;
    ++clients_;
    frame->owner = this;
    // Let the very first motion search defer blending to the packer.
    frame->accepts_yuv = frame->accepts_delta = 1;
    frame->prepare = prepare;
    frame->release = release;
    return 1;
  }
};

Runtime* runtime() {
  // Keep the process-owned driver alive until all decoder workers are gone.
  static Runtime* instance = new (std::nothrow) Runtime();
  return instance;
}
}  // namespace

extern "C" int plz_agc_compute_attach(plz_compute* compute) {
  Runtime* instance = runtime();
  return instance && instance->attach(compute);
}

extern "C" void plz_agc_compute_detach(plz_compute* compute) {
  if (compute && compute->release) compute->release(compute);
}

#else
extern "C" int plz_agc_compute_attach(plz_compute*) { return 0; }
extern "C" void plz_agc_compute_detach(plz_compute* compute) {
  if (compute) *compute = plz_compute{};
}
#endif
