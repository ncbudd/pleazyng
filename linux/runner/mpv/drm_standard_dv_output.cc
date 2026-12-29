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
  drm_mode_create_dumb create{};
  create.width = width;
  create.height = height;
  create.bpp = 32;
  if (Ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &create) < 0) return nullptr;
  // Only bounded linear, single-plane 32-bit XRGB mappings are admitted.
  if (!width || !height || create.pitch % 4 || create.pitch < 4u * width ||
      create.size < static_cast<uint64_t>(create.pitch) * height || create.size > (64u << 20) || create.size % 4)
    return nullptr;
  drm_mode_fb_cmd2 frame{};
  frame.width = width;
  frame.height = height;
  frame.pixel_format = rgb10 ? DRM_FORMAT_XRGB2101010 : DRM_FORMAT_XRGB8888;
  frame.handles[0] = create.handle;
  frame.pitches[0] = create.pitch;
  if (Ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &frame) < 0 || !frame.fb_id) return nullptr;

  drm_mode_map_dumb map{};
  map.handle = create.handle;
  if (Ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &map) < 0) return nullptr;
  auto buffer = std::shared_ptr<DrmStandardDvBuffer>(new DrmStandardDvBuffer());
  auto* pixels = mmap(nullptr, create.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, map.offset);
  if (pixels == MAP_FAILED) return nullptr;
  buffer->framebuffer_ = frame.fb_id;
  buffer->pixels_ = static_cast<uint32_t*>(pixels);
  buffer->stride_ = create.pitch / sizeof(uint32_t);
  buffer->length_ = create.size / sizeof(uint32_t);
  return buffer;
}

DrmStandardDvBuffer::~DrmStandardDvBuffer() {
  if (pixels_) munmap(pixels_, length_ * sizeof(uint32_t));
}

bool DrmStandardDvOutput::Configure(
    DrmAtomicPresenter& presenter, uint32_t connector, uint32_t width, uint32_t height, double fps) {
  if (width_ || !width || width > 4096 || !height || height > 2160 ||
      !presenter.ConfigureStandardDvOutput(connector, width, height, fps))
    return false;
  for (auto& buffer : buffers_) {
    buffer = DrmStandardDvBuffer::Create(presenter.fd(), width, height, presenter.hdr10plus_version() >= 0);
    if (!buffer) return false;
  }
  const char* trace = std::getenv("PLEAZYNG_HDR10PLUS_TRACE");
  if (presenter.hdr10plus_version() >= 0 && trace && !std::strcmp(trace, "1")) trace_.emplace();
  adapter_.SetTarget(presenter.low_latency_target(), presenter.hdr10plus_version());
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
    DrmAtomicPresenter& presenter, const std::shared_ptr<DrmStandardDvBuffer>& buffer, PreparedStandardDvFrame frame) {
  if (!buffer || pending_ || buffer->in_scanout_ || (buffer != buffers_[0] && buffer != buffers_[1])) return false;
  if (!presenter.Submit({
          buffer->framebuffer_,
          width_,
          height_,
          [buffer](bool reusable) { buffer->in_scanout_ = !reusable; },
          frame.hdr10plus,
      }))
    return false;
  buffer->in_scanout_ = true;
  pending_ = std::move(frame);
  return true;
}

bool DrmStandardDvOutput::Acknowledge(DrmAtomicPresenter& presenter) {
  if (!pending_ || presenter.pending() || (!presenter.standard_dv_signaled() && !presenter.hdr10plus_signaled()) ||
      presenter.presented_frames() != accepted_ + 1)
    return false;
  ++accepted_;
  if (trace_) trace_->Record(pending_->sequence, pending_->hdr10plus, presenter.hdr10plus_version());
  adapter_.Presented(std::move(*pending_));
  pending_.reset();
  return true;
}

}  // namespace mpv
