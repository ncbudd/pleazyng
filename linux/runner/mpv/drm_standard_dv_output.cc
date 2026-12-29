#include "drm_standard_dv_output.h"

#include <drm.h>
#include <drm_fourcc.h>
#include <sys/ioctl.h>
#include <sys/mman.h>

#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <utility>

namespace mpv {
namespace {

int Ioctl(int fd, unsigned long request, void* argument) {
  int result;
  do {
    result = ioctl(fd, request, argument);
  } while (result < 0 && errno == EINTR);
  return result;
}

}  // namespace

std::shared_ptr<DrmStandardDvBuffer> DrmStandardDvBuffer::Create(int fd, uint32_t width, uint32_t height, bool rgb10) {
  if (!width || width > 4096 || !height || height > 2160) return nullptr;
  auto buffer = std::shared_ptr<DrmStandardDvBuffer>(new DrmStandardDvBuffer());
  drm_mode_create_dumb create{};
  create.width = width;
  create.height = height;
  create.bpp = 32;
  if (Ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &create) < 0) return nullptr;
  buffer->handle_ = create.handle;
  const auto fail = [&]() {
    buffer->DiscardUnsubmitted(fd);
    return nullptr;
  };
  // Only bounded linear, single-plane 32-bit XRGB mappings are admitted.
  if (create.pitch % 4 || create.pitch < 4u * width || create.size < static_cast<uint64_t>(create.pitch) * height ||
      create.size > (64u << 20) || create.size % 4)
    return fail();
  drm_mode_fb_cmd2 frame{};
  frame.width = width;
  frame.height = height;
  frame.pixel_format = rgb10 ? DRM_FORMAT_XRGB2101010 : DRM_FORMAT_XRGB8888;
  frame.handles[0] = create.handle;
  frame.pitches[0] = create.pitch;
  if (Ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &frame) < 0 || !frame.fb_id) return fail();
  buffer->framebuffer_ = frame.fb_id;

  drm_mode_map_dumb map{};
  map.handle = create.handle;
  if (Ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &map) < 0) return fail();
  auto* pixels = mmap(nullptr, create.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, map.offset);
  if (pixels == MAP_FAILED) return fail();
  buffer->pixels_ = static_cast<uint32_t*>(pixels);
  buffer->stride_ = create.pitch / sizeof(uint32_t);
  buffer->length_ = create.size / sizeof(uint32_t);
  return buffer;
}

// Only while the owning lease is known to be open, before any accepted
// commit. Never issue ioctls from a worker destructor on a recycled fd.
void DrmStandardDvBuffer::DiscardUnsubmitted(int fd) {
  if (framebuffer_) Ioctl(fd, DRM_IOCTL_MODE_RMFB, &framebuffer_);
  drm_mode_destroy_dumb destroy{};
  destroy.handle = handle_;
  if (handle_) Ioctl(fd, DRM_IOCTL_MODE_DESTROY_DUMB, &destroy);
  handle_ = framebuffer_ = 0;
}

DrmStandardDvBuffer::~DrmStandardDvBuffer() {
  if (pixels_) munmap(pixels_, length_ * sizeof(uint32_t));
}

bool DrmStandardDvOutput::Configure(
    DrmAtomicPresenter& presenter, uint32_t connector, uint32_t width, uint32_t height, double fps, bool pq_only) {
  if (width_ || !width || width > 4096 || !height || height > 2160 ||
      !presenter.ConfigureStandardDvOutput(connector, width, height, fps, pq_only))
    return false;
  return Allocate(presenter, width, height);
}

bool DrmStandardDvOutput::RetryRejectedMode(DrmAtomicPresenter& presenter) {
  if (!width_ || pending_ || adapter_.pictures() || !presenter.RetryRejectedDvMode()) return false;
  for (auto& buffer : buffers_) {
    buffer->DiscardUnsubmitted(presenter.fd());
    buffer.reset();
  }
  return Allocate(presenter, width_, height_);
}

bool DrmStandardDvOutput::Allocate(DrmAtomicPresenter& presenter, uint32_t width, uint32_t height) {
  width_ = height_ = 0;
  const bool rgb10 = presenter.static_hdr10() || presenter.hdr10plus_version() >= 0;
  for (auto& buffer : buffers_) {
    buffer = DrmStandardDvBuffer::Create(presenter.fd(), width, height, rgb10);
    if (!buffer) {
      for (auto& allocated : buffers_) {
        if (allocated) allocated->DiscardUnsubmitted(presenter.fd());
        allocated.reset();
      }
      return false;
    }
  }
  const char* standard = std::getenv("PLEAZYNG_STANDARD_DV_TRACE");
  if (!rgb10 && !presenter.low_latency_target().peak_pq && standard && !std::strcmp(standard, "1")) dv_trace_.emplace();
  const char* trace = std::getenv("PLEAZYNG_HDR10PLUS_TRACE");
  if (presenter.hdr10plus_version() >= 0 && trace && !std::strcmp(trace, "1")) trace_.emplace();
  adapter_.SetTarget(presenter.low_latency_target(), presenter.hdr10plus_version(), presenter.static_hdr10(),
                     presenter.allows_cm4());
  width_ = width;
  height_ = height;
  accepted_ = presenter.presented_frames();
  return true;
}

std::shared_ptr<DrmStandardDvBuffer> DrmStandardDvOutput::Acquire() const {
  if (!width_ || pending_) return nullptr;
  for (const auto& buffer : buffers_) {
    if (!buffer->in_scanout_) return buffer;
  }
  return nullptr;
}

bool DrmStandardDvOutput::Submit(
    DrmAtomicPresenter& presenter, const std::shared_ptr<DrmStandardDvBuffer>& buffer, PreparedStandardDvFrame frame,
    bool prefer_static) {
  if (!buffer || pending_ || buffer->in_scanout_ || (buffer != buffers_[0] && buffer != buffers_[1])) return false;
  auto submit = [&] {
    return presenter.Submit({
        buffer->framebuffer_,
        width_,
        height_,
        [buffer](bool reusable) { buffer->in_scanout_ = !reusable; },
        frame.hdr10plus,
    });
  };
  if (prefer_static || !submit()) {
    // The static fallback shares the exact reconstructed PQ pixels. Do
    // not turn a failed tunnel or invalid measurement into an HDR10 frame.
    const int version = presenter.hdr10plus_version();
    if (version < 0 || !frame.hdr10plus.Valid(version) || !presenter.UseStaticHdr10()) return false;
    frame.hdr10plus.payload = {};
    frame.hdr10plus.static_pq = true;
    if (!submit()) return false;
    adapter_.SetTarget({}, -1, true);
  }
  buffer->in_scanout_ = true;
  pending_ = std::move(frame);
  return true;
}

bool DrmStandardDvOutput::Acknowledge(DrmAtomicPresenter& presenter) {
  if (!pending_ || presenter.pending() ||
      (!presenter.standard_dv_signaled() && !presenter.hdr10plus_signaled() && !presenter.hdr10_signaled()) ||
      presenter.presented_frames() != accepted_ + 1)
    return false;
  ++accepted_;
  if (trace_) trace_->Record(pending_->sequence, pending_->hdr10plus, presenter.hdr10plus_version());
  adapter_.Presented(std::move(*pending_));
  if (presenter.static_hdr10() && adapter_.hdr10plus_version() >= 0) adapter_.SetTarget({}, -1, true);
  if (dv_trace_) dv_trace_->Record(adapter_);
  pending_.reset();
  return true;
}

}  // namespace mpv
