// SPDX-License-Identifier: GPL-3.0-or-later
#include "windows_dv.h"

#include <d3d11.h>
#include <dxgi1_2.h>
#include <wrl/client.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <memory>
#include <mutex>
#include <thread>
#include <unordered_map>

#include "../../../linux/runner/mpv/standard_dv_frame.h"
#include "windows_dv_mode.h"
#include "windows_dv_queue.h"
#include "windows_dv_pq.h"

namespace mpv::windv {
namespace {
using Microsoft::WRL::ComPtr;
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

// Only the optional driver shipped with Windows/NVIDIA is loaded. Public
// interface IDs from https://github.com/NVIDIA/nvapi/blob/main/nvapi_interface.h
struct Driver {
  using Query = void*(__cdecl*)(uint32_t);
  using Init = int(__cdecl*)();
  using Resolve = int(__cdecl*)(const char*, uint32_t*);
  using GetCaps = int(__cdecl*)(uint32_t, Caps*);
  using Configure = int(__cdecl*)(uint32_t, Color*);
  HMODULE module = nullptr;
  Init unload = nullptr;
  Configure configure = nullptr;
  uint32_t id = 0;

  ~Driver() {
    if (unload) unload();
    if (module) FreeLibrary(module);
  }
  bool Open(const wchar_t* name, bool uhd60) {
    module = LoadLibraryExW(L"nvapi64.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) return false;
    FARPROC symbol = GetProcAddress(module, "nvapi_QueryInterface");
    if (!symbol) return false;
    Query query;
    std::memcpy(&query, &symbol, sizeof(query));
    auto init = reinterpret_cast<Init>(query(0x0150e828));
    auto release = reinterpret_cast<Init>(query(0xd22bdd7e));
    if (!init || !release || init()) return false;
    unload = release;
    auto resolve = reinterpret_cast<Resolve>(query(0xae457190));
    auto get = reinterpret_cast<GetCaps>(query(0x84f2a8df));
    configure = reinterpret_cast<Configure>(query(0x351da224));
    char device[64]{};
    Caps caps;
    return configure && resolve && get &&
           WideCharToMultiByte(CP_ACP, 0, name, -1, device, sizeof(device), nullptr, nullptr) &&
           !resolve(device, &id) && id && !get(id, &caps) && Standard(caps, uhd60);
  }
  bool Control(Color& color) const { return configure && !configure(id, &color); }
};

bool IdleFullscreen(HWND host, HMONITOR monitor) {
  LASTINPUTINFO input{sizeof(input), 0};
  RECT rect{};
  MONITORINFO info{sizeof(info), {}, {}, 0};
  return host && monitor && IsWindowVisible(host) && GetAncestor(host, GA_ROOT) == GetForegroundWindow() &&
         GetLastInputInfo(&input) && GetTickCount() - input.dwTime >= 5000 && GetMonitorInfoW(monitor, &info) &&
         GetWindowRect(host, &rect) && EqualRect(&rect, &info.rcMonitor);
}

// A cloned, rotated or scaled path can alter individual tunnel bytes.
bool DirectOutput(const wchar_t* device, DISPLAYCONFIG_PATH_TARGET_INFO& result) {
  UINT32 n = 0, m = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &n, &m) || !n || !m || n > 128 || m > 512) return false;
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(n);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(m);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &n, paths.data(), &m, modes.data(), nullptr)) return false;
  bool found = false;
  for (UINT32 i = 0; i < n; ++i) {
    const auto& path = paths[i];
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
    source.header = {
        DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof(source), path.sourceInfo.adapterId, path.sourceInfo.id};
    if (DisplayConfigGetDeviceInfo(&source.header)) return false;
    if (lstrcmpiW(source.viewGdiDeviceName, device)) continue;
    const auto& t = path.targetInfo;
    const auto connector = t.outputTechnology;
    if (connector != DISPLAYCONFIG_OUTPUT_TECHNOLOGY_HDMI &&
        connector != DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EXTERNAL &&
        connector != DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EMBEDDED) return false;
    if (found || !t.targetAvailable ||
        t.rotation != DISPLAYCONFIG_ROTATION_IDENTITY || t.scaling != DISPLAYCONFIG_SCALING_IDENTITY ||
        t.scanLineOrdering != DISPLAYCONFIG_SCANLINE_ORDERING_PROGRESSIVE)
      return false;
    result = t;
    found = true;
  }
  return found;
}

struct Screen {
  HWND host;
  HMONITOR monitor;
  MONITORINFOEXW info{};
  DISPLAYCONFIG_PATH_TARGET_INFO path{};
  UINT width = 0, height = 0;
  Driver driver;
  Mode<Driver> mode{driver};
  HWND window = nullptr;
  ComPtr<IDXGIFactory2> factory;
  ComPtr<IDXGIOutput> output;
  ComPtr<IDXGIOutput6> hdr_output;
  std::optional<DvTarget> target;
  PqRenderer pq;
  ComPtr<IDXGISwapChain1> chain;
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  StandardDvFrameAdapter adapter;
  std::vector<uint32_t> pixels;
  Clock::time_point recheck{};

  // The player can cancel while packing or waiting for DXGI. Check again
  // before acquiring the output, changing driver state or queuing a flip.
  const std::atomic<uint64_t>& epoch;
  const uint64_t generation;
  Screen(HWND owner, const std::atomic<uint64_t>& source, uint64_t current)
      : host(owner), monitor(MonitorFromWindow(owner, MONITOR_DEFAULTTONULL)), epoch(source), generation(current) {}
  ~Screen() {
    if (chain) {
      // Remove the packed frame before returning the link to the desktop.
      ComPtr<ID3D11Texture2D> texture;
      ComPtr<ID3D11RenderTargetView> view;
      if (SUCCEEDED(chain->GetBuffer(0, IID_PPV_ARGS(&texture))) &&
          SUCCEEDED(device->CreateRenderTargetView(texture.Get(), nullptr, &view))) {
        const float black[4]{};
        context->ClearRenderTargetView(view.Get(), black);
        chain->Present(1, 0);
      }
      if (!target) {
        mode.Restore();
        chain->SetFullscreenState(FALSE, nullptr);
      }
      chain.Reset();
    }
    if (window) DestroyWindow(window);
  }

  std::optional<DvTarget> CurrentHdr() {
    DXGI_OUTPUT_DESC1 desc{};
    if (!hdr_output || FAILED(hdr_output->GetDesc1(&desc)) || desc.Monitor != monitor) return {};
    return PqTarget(desc);
  }

  bool Check() {
    if (epoch.load() != generation || !IdleFullscreen(host, monitor)) return false;
    if (factory && !factory->IsCurrent()) return false;
    if (Clock::now() >= recheck) {
      DISPLAYCONFIG_PATH_TARGET_INFO next{};
      MONITORINFOEXW display{};
      display.cbSize = sizeof(display);
      if (!GetMonitorInfoW(monitor, &display) || !EqualRect(&info.rcMonitor, &display.rcMonitor) ||
          lstrcmpiW(display.szDevice, info.szDevice) || !DirectOutput(info.szDevice, next) || next.id != path.id ||
          next.outputTechnology != path.outputTechnology ||
          next.adapterId.HighPart != path.adapterId.HighPart || next.adapterId.LowPart != path.adapterId.LowPart ||
          next.refreshRate.Numerator != path.refreshRate.Numerator ||
          next.refreshRate.Denominator != path.refreshRate.Denominator)
        return false;
      if (target) {
        auto current = CurrentHdr();
        if (!current || current->peak_pq != target->peak_pq || current->gamut != target->gamut) return false;
      }
      recheck = Clock::now() + 500ms;
    }
    return true;
  }

  bool Probe(bool try_dolby) {
    info.cbSize = sizeof(info);
    if (!IdleFullscreen(host, monitor) || !GetMonitorInfoW(monitor, &info) || !DirectOutput(info.szDevice, path) ||
        !path.refreshRate.Denominator)
      return false;
    width = static_cast<UINT>(info.rcMonitor.right - info.rcMonitor.left);
    height = static_cast<UINT>(info.rcMonitor.bottom - info.rcMonitor.top);
    if (!((width == 1920 && height == 1080) || (width == 3840 && height == 2160))) return false;
    const double hz = static_cast<double>(path.refreshRate.Numerator) / path.refreshRate.Denominator;
    if (hz < 23 || hz > 60.1) return false;
    // Resolve the exact output and prepare the GPU before asking mpv to
    // download a single picture. No desktop mode switch for the PQ route.
    bool dolby = false;
    ComPtr<IDXGIAdapter1> gpu;
    if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) return false;
    for (UINT i = 0; SUCCEEDED(factory->EnumAdapters1(i, gpu.ReleaseAndGetAddressOf())); ++i) {
      DXGI_ADAPTER_DESC1 desc{};
      if (FAILED(gpu->GetDesc1(&desc)) || (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) ||
          desc.AdapterLuid.HighPart != path.adapterId.HighPart || desc.AdapterLuid.LowPart != path.adapterId.LowPart)
        continue;
      for (UINT j = 0; SUCCEEDED(gpu->EnumOutputs(j, output.ReleaseAndGetAddressOf())); ++j) {
        DXGI_OUTPUT_DESC display{};
        if (SUCCEEDED(output->GetDesc(&display)) && display.Monitor == monitor && display.AttachedToDesktop) break;
        output.Reset();
      }
      if (output) {
        dolby = try_dolby && desc.VendorId == 0x10de &&
                path.outputTechnology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_HDMI &&
                driver.Open(info.szDevice, width == 3840 && hz > 30.1);
        break;
      }
    }
    if (!output) return false;
    if (!dolby) {
      if (FAILED(output.As(&hdr_output))) return false;
      target = CurrentHdr();
      if (!target) return false;
      adapter.SetTarget(*target);
    }
    if (FAILED(D3D11CreateDevice(
                       gpu.Get(), D3D_DRIVER_TYPE_UNKNOWN, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                       D3D11_SDK_VERSION, &device, nullptr, &context)))
      return false;
    if (target && !pq.Init(device.Get(), width, height)) return false;
    return Check();
  }

  bool Acquire() {
    // A private presentation surface. Never write the carrier to Flutter's
    // compositor or to the normal mpv swapchain. The player keeps its clock.
    window = CreateWindowExW(
        WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT, L"STATIC", L"", WS_POPUP | WS_DISABLED | SS_BLACKRECT,
        info.rcMonitor.left, info.rcMonitor.top, static_cast<int>(width), static_cast<int>(height), nullptr, nullptr,
        GetModuleHandleW(nullptr), nullptr);
    if (!window) return false;
    DXGI_SWAP_CHAIN_DESC1 desc{};
    desc.Width = width;
    desc.Height = height;
    desc.Format = target ? DXGI_FORMAT_R10G10B10A2_UNORM : DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = 2;
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    desc.Scaling = DXGI_SCALING_NONE;
    desc.AlphaMode = DXGI_ALPHA_MODE_IGNORE;
    if (FAILED(factory->CreateSwapChainForHwnd(device.Get(), window, &desc, nullptr, output.Get(), &chain)) ||
        FAILED(factory->MakeWindowAssociation(window, DXGI_MWA_NO_ALT_ENTER | DXGI_MWA_NO_WINDOW_CHANGES)))
      return false;
    if (target) {
      constexpr auto color = DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020;
      ComPtr<IDXGISwapChain3> hdr;
      UINT flags = 0;
      if (FAILED(chain.As(&hdr)) || FAILED(hdr->CheckColorSpaceSupport(color, &flags)) ||
          !(flags & DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT) || FAILED(hdr->SetColorSpace1(color)))
        return false;
      recheck = {};
      return Check();
    }
    ShowWindow(window, SW_SHOWNOACTIVATE);
    if (!Check() || chain->SetFullscreenState(TRUE, output.Get()) != S_OK ||
        FAILED(chain->ResizeBuffers(0, width, height, DXGI_FORMAT_UNKNOWN, 0)))
      return false;
    recheck = {};
    return Check() && mode.Enter();
  }

  bool Present(const pleazyng_standard_dv_frame_v2& f, const std::vector<uint16_t>& rgba) {
    if (width != f.frame.width || height != f.frame.height || !Check()) return false;
    auto prepared = adapter.Prepare(f, false);
    if (!prepared) return false;
    if (target) {
      ComPtr<ID3D11Texture2D> hdr;
      if ((!chain && !Acquire()) || FAILED(chain->GetBuffer(0, IID_PPV_ARGS(&hdr))) ||
          !pq.Draw(device.Get(), context.Get(), hdr.Get(), *target, f.frame, prepared->trim, rgba) ||
          !Check()) return false;
      if (!IsWindowVisible(window)) ShowWindow(window, SW_SHOWNOACTIVATE);
      if (epoch.load() != generation || chain->Present(1, 0) != S_OK) return false;
      adapter.Presented(std::move(*prepared));
      return true;
    }
    pixels.resize(static_cast<size_t>(width) * height);
    if (!adapter.Pack(f.frame, *prepared, rgba.data(), 4 * width, rgba.size(), pixels.data(), width, pixels.size()))
      return false;
    if (!Check() || (!chain && !Acquire())) return false;
    BOOL exclusive = FALSE;
    ComPtr<IDXGIOutput> active;
    DXGI_OUTPUT_DESC display{};
    ComPtr<ID3D11Texture2D> texture;
    if (!Check() || FAILED(chain->GetFullscreenState(&exclusive, &active)) || !exclusive || !active ||
        FAILED(active->GetDesc(&display)) || display.Monitor != monitor ||
        FAILED(chain->GetBuffer(0, IID_PPV_ARGS(&texture))) || !mode.Confirm())
      return false;
    D3D11_TEXTURE2D_DESC desc{};
    texture->GetDesc(&desc);
    if (desc.Width != width || desc.Height != height || desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM) return false;
    context->UpdateSubresource(texture.Get(), 0, nullptr, pixels.data(), width * 4, 0);
    if (epoch.load() != generation || chain->Present(1, 0) != S_OK || !mode.Confirm()) return false;
    adapter.Presented(std::move(*prepared));
    return true;
  }
};

std::mutex display_owner;

struct Session {
  explicit Session(HWND h, bool on) : host(h), enabled(on) {}
  HWND host;
  std::mutex mutex;
  std::condition_variable wake;
  bool enabled, requested = false, ready = false, stopped = false;
  bool started = false, native_refused = false;
  uint64_t cookie = 0, acknowledged = 0, composed = 0;
  std::atomic<uint64_t> epoch{0};
  PictureQueue queue;
  std::optional<StandardDvTrace> trace;
  const char* state = "waiting-for-renderer";
  Clock::time_point retry{}, last{};

  // Caller holds mutex. Invalidate even a picture being prepared on the
  // presenter thread. A released or replaced slot never inherits its history.
  void Cancel(const char* reason, bool backoff = false) {
    if (requested) ++epoch;
    requested = ready = false;
    queue.Reset();
    if (backoff) retry = Clock::now() + 15s;
    if (backoff || Clock::now() >= retry) state = reason;
    wake.notify_one();
  }

  // The only thread that touches the DXGI window, driver and swapchain.
  void Run() {
    std::unique_lock<std::mutex> guard(mutex);
    std::vector<uint16_t> data;
    while (!stopped) {
      wake.wait(guard, [&] { return requested || stopped; });
      if (stopped) break;
      const auto current = epoch.load();
      const bool try_dolby = !native_refused;
      guard.unlock();
      try {
        std::unique_lock<std::mutex> owner(display_owner, std::try_to_lock);
        Screen screen(host, epoch, current);
        bool ok = owner.owns_lock() && screen.Probe(try_dolby);
        guard.lock();
        if (current == epoch && requested) {
          if (ok) {
            wchar_t flag[2]{};
            trace.reset();
            if (!screen.target && GetEnvironmentVariableW(L"PLEAZYNG_STANDARD_DV_TRACE", flag, 2) == 1 && flag[0] == L'1')
              trace.emplace();
            acknowledged = composed = 0;
            ready = true;
            last = Clock::now();
            state = "waiting-for-raster";
          } else {
            Cancel("no-compatible-hdr-output", true);
          }
        }
        while (current == epoch && requested && !stopped) {
          wake.wait_for(guard, 10ms, [&] { return queue.pending() || !requested || current != epoch; });
          if (!requested || current != epoch) break;
          pleazyng_standard_dv_frame_v2 candidate{};
          const bool submit = queue.Take(candidate, data);
          guard.unlock();
          MSG msg;
          while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
          }
          ok = screen.Check();
          if (ok && submit) ok = screen.Present(candidate, data);
          guard.lock();
          if (current != epoch || !requested) break;
          if (!ok || Clock::now() - last > 350ms) {
            const bool fullscreen = IdleFullscreen(host, screen.monitor);
            // If mode 7 was advertised but refused, let the next attempt
            // use an already active HDR desktop until the source changes.
            if (!ok && submit && fullscreen && !screen.target) native_refused = true;
            Cancel("presentation-released", fullscreen);
          } else if (submit) {
            state = screen.target ? "dxgi-pq10-presented" : "nvapi-mode7-presented";
            acknowledged = screen.adapter.pictures();
            composed = screen.adapter.fel_pictures();
            if (trace) trace->Record(screen.adapter);
          }
        }
        guard.unlock();
      } catch (...) {
        if (!guard.owns_lock()) guard.lock();
        if (epoch == current) Cancel("presenter-error", true);
        guard.unlock();
      }
      guard.lock();
      if (!requested) {
        std::vector<uint16_t>().swap(data);
        queue.ReleaseStorage();
      }
    }
  }
};

std::mutex registry_lock;
std::unordered_map<HWND, std::shared_ptr<Session>> registry;
std::atomic<uint64_t> sequence{0};
std::shared_ptr<Session> Find(HWND host) {
  std::lock_guard<std::mutex> lock(registry_lock);
  auto it = registry.find(host);
  return it == registry.end() ? nullptr : it->second;
}
}  // namespace

void Register(HWND host, bool enabled) {
  if (!host) return;
  std::lock_guard<std::mutex> lock(registry_lock);
  registry.emplace(host, std::make_shared<Session>(host, enabled));
}
void Unregister(HWND host) {
  std::shared_ptr<Session> s;
  {
    std::lock_guard<std::mutex> lock(registry_lock);
    auto it = registry.find(host);
    if (it == registry.end()) return;
    s = std::move(it->second);
    registry.erase(it);
  }
  // A DXGI teardown can require the platform message pump. Never block the
  // platform thread joining it. The worker has no player or Flutter reference.
  std::lock_guard<std::mutex> lock(s->mutex);
  s->stopped = true;
  s->Cancel("closed");
}
void Enable(HWND host, bool enabled) {
  auto s = Find(host);
  if (!s) return;
  std::lock_guard<std::mutex> lock(s->mutex);
  s->enabled = enabled;
  if (!enabled) s->Cancel("disabled");
}
void Reset(HWND host) {
  auto s = Find(host);
  if (!s) return;
  std::lock_guard<std::mutex> lock(s->mutex);
  s->Cancel("source-changed");
  s->trace.reset();
  s->queue.NewSource();
  s->native_refused = false;
  s->acknowledged = s->composed = 0;
  s->retry = {};
}
std::string Reference(HWND host) {
  auto s = Find(host);
  if (!s) return {};
  std::lock_guard<std::mutex> lock(s->mutex);
  return s->trace ? s->trace->data() : std::string{};
}
std::string Status(HWND host) {
  auto s = Find(host);
  if (!s) return "native-dv=unavailable";
  std::lock_guard<std::mutex> lock(s->mutex);
  const bool pq = s->enabled && !std::strcmp(s->state, "dxgi-pq10-presented");
  const char* route = pq ? "native-dv=unavailable;carrier=bt2020-pq-rgb10;hdr10plus=inactive;lease-state="
                         : "native-dv=unverified;lease-state=";
  return std::string(route) + (s->enabled ? s->state : "disabled") +
         ";acknowledged-pictures=" + std::to_string(s->acknowledged) +
         ";fel-composed-pictures=" + std::to_string(s->composed) +
         ";replaced-pictures=" + std::to_string(s->queue.replaced());
}

extern "C" __declspec(dllexport) uint64_t __cdecl PleazyngStandardDvV1(
    uintptr_t window, uint64_t token, unsigned op, const pleazyng_standard_dv_frame_v2* meta, const uint16_t* pixels,
    size_t length) noexcept {
  try {
    auto host = reinterpret_cast<HWND>(window);
    auto s = Find(host);
    if (!s) return 0;
    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->stopped) return 0;
    if (op == 0) {
      s->Cancel("connected");
      s->trace.reset();
      s->queue.NewSource();
      s->native_refused = false;
      s->acknowledged = s->composed = 0;
      return s->cookie = ++sequence;
    }
    if (!token || token != s->cookie) return 0;
    if (op == 3 || !s->enabled || !IdleFullscreen(host, MonitorFromWindow(host, MONITOR_DEFAULTTONULL))) {
      if (s->requested) {
        s->Cancel("composited");
        // Avoid mode changes between adjacent subtitle cues or OSD redraws.
        s->retry = Clock::now() + 5s;
      }
      return 0;
    }
    if (op == 1) {
      if (Clock::now() < s->retry) return 0;
      if (!s->started) {
        std::thread([s] { s->Run(); }).detach();
        s->started = true;
      }
      if (!s->requested) {
        s->requested = true;
        s->state = "probing";
        s->wake.notify_one();
      }
      return s->ready;
    }
    if (op != 2 || !s->ready || !meta) return 0;
    const auto result = s->queue.Offer(*meta, pixels, length);
    if (result == PictureQueue::Result::kInvalid || result == PictureQueue::Result::kOverloaded) {
      s->Cancel(result == PictureQueue::Result::kInvalid ? "invalid-picture" : "late-frames", true);
      return 0;
    }
    if (result == PictureQueue::Result::kRepeat) return 1;
    s->last = Clock::now();
    s->wake.notify_one();
    return 1;
  } catch (...) {
    return 0;
  }
}

}  // namespace mpv::windv
