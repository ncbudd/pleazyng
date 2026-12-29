// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <d3d11.h>
#include <d3dcompiler.h>
#include <dxgi1_6.h>
#include <wrl/client.h>

#include <cstdio>

#include "../../../linux/runner/mpv/dv_mapping.h"

namespace mpv::windv {

// Only target a display already running in HDR. The swapchain carries
// full-range PQ RGB with Rec.2020 primaries, never Dolby tunnel pixels.
inline const low_latency::Transfer& PqTable() {
  static const low_latency::Transfer table;
  return table;
}

inline std::optional<DvTarget> PqTarget(const DXGI_OUTPUT_DESC1& d) {
  if (!d.AttachedToDesktop || d.ColorSpace != DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020 || d.BitsPerColor < 10 ||
      !std::isfinite(d.MaxLuminance) || d.MaxLuminance < 100 || d.MaxLuminance > 10000 ||
      !std::isfinite(d.MinLuminance) || d.MinLuminance < 0 || d.MinLuminance >= d.MaxLuminance)
    return {};
  const float x[3] = {d.RedPrimary[0], d.GreenPrimary[0], d.BluePrimary[0]};
  const float y[3] = {d.RedPrimary[1], d.GreenPrimary[1], d.BluePrimary[1]};
  DvTarget target;
  if (!DvGamutFromPrimaries(x, y, target)) return {};
  const auto& nits = PqTable().nits;
  target.peak_pq = static_cast<int>(std::upper_bound(nits, nits + 4096, d.MaxLuminance) - nits) - 1;
  return target;
}

// The same tables and authored trims as the player-led mapping. Keep the
// RGB channels independent through quantization. No YUV subsampling or VSIF.
inline constexpr char kPqShader[] = R"hlsl(
cbuffer Picture : register(b0) {
  float4 limits, strength;
  float4 opponent[3], gamut[3], sink[3], positive[3], negative[3];
};
Texture2D<uint4> image : register(t0);
Buffer<float> light : register(t1);
Buffer<float> pq : register(t2);
float4 vs(uint id : SV_VertexID) : SV_POSITION {
  return float4(id == 1 ? 3 : -1, id == 2 ? -3 : 1, 0, 1);
}
float sum3(float3 a, float3 b) {
  precise float3 t = a * b;
  precise float s = (t.x + t.y) + t.z;
  return s;
}
float4 ps(float4 pos : SV_POSITION) : SV_TARGET {
  float3 raw = float3(image.Load(int3(pos.xy, 0)).rgb) - float3(limits.x, 2048, 2048);
  float3 source, color;
  [unroll] for (int c = 0; c < 3; ++c)
    source[c] = light[(uint)clamp(sum3(raw, opponent[c].xyz) + 0.5, 0.0, 4095.0)];
  [unroll] for (int j = 0; j < 3; ++j) color[j] = max(0.0, sum3(source, gamut[j].xyz));
  float3 hi = max(0.0, color - max(color.yzx, color.zxy));
  float3 lo = max(0.0, min(color.yzx, color.zxy) - color);
  [unroll] for (int i = 0; i < 3; ++i)
    color[i] = max(0.0, color[i] + (sum3(hi, positive[i].xyz) + sum3(lo, negative[i].xyz)));
  float peak = limits.y, knee = limits.z, roll = limits.w;
  float maximum = max(color.x, max(color.y, color.z));
  float gain = 1.0;
  if (maximum > knee) {
    float over = maximum - knee;
    gain = min(peak, knee + over / (1.0 + roll * over)) / maximum;
  }
  float neutral = sum3(float3(.2627, .678, .0593), color);
  float sat = strength.x * (1.0 + strength.y * (1.0 - gain));
  if (sat > 1.0) {
    float low = min(color.x, min(color.y, color.z));
    if (low < neutral) sat = min(sat, neutral / (neutral - low));
    if (maximum > neutral) sat = min(sat, max(0.0, (peak / gain - neutral) / (maximum - neutral)));
  }
  [unroll] for (int k = 0; k < 3; ++k) {
    float s = sum3(sink[k].xyz, color);
    if (s < 0.0 || (sat > 1.0 && s < neutral)) sat = min(sat, neutral / (neutral - s));
    if ((s * gain > peak || sat > 1.0) && s > neutral)
      sat = min(sat, max(0.0, (peak / gain - neutral) / (s - neutral)));
  }
  float3 code = sqrt(sqrt(saturate(gain * (neutral + sat * (color - neutral)) * .0001)));
  [unroll] for (int n = 0; n < 3; ++n) code[n] = pq[(uint)(code[n] * 16384.0 + 0.5)];
  return float4(code, 1);
}
)hlsl";

class PqRenderer {
  template <class T>
  using Ptr = Microsoft::WRL::ComPtr<T>;
  struct Params {
    float limits[4], strength[4];
    float opponent[3][4], gamut[3][4], sink[3][4], positive[3][4], negative[3][4];
  };
  Ptr<ID3D11VertexShader> vertex_;
  Ptr<ID3D11PixelShader> pixel_;
  Ptr<ID3D11Buffer> constants_, nits_, codes_;
  Ptr<ID3D11Texture2D> input_;
  Ptr<ID3D11ShaderResourceView> image_, light_, pq_;
  UINT width_ = 0, height_ = 0;
  bool reset_ = false;

 public:
  bool Init(ID3D11Device* device, UINT width, UINT height) {
    if (input_ || !device || !width || !height || width > 3840 || height > 2160 ||
        device->GetFeatureLevel() < D3D_FEATURE_LEVEL_11_0)
      return false;
    Ptr<ID3DBlob> vs, ps;
    auto compile = [](const char* entry, const char* model, ID3DBlob** shader) {
      Ptr<ID3DBlob> errors;
      HRESULT hr = D3DCompile(
          kPqShader, sizeof(kPqShader) - 1, "Pleazyng-PQ", nullptr, nullptr, entry, model,
          D3DCOMPILE_ENABLE_STRICTNESS | D3DCOMPILE_IEEE_STRICTNESS, 0, shader, &errors);
      if (FAILED(hr) && errors) std::fputs(static_cast<const char*>(errors->GetBufferPointer()), stderr);
      return SUCCEEDED(hr);
    };
    if (!compile("vs", "vs_5_0", vs.GetAddressOf()) || !compile("ps", "ps_5_0", ps.GetAddressOf()) ||
        FAILED(device->CreateVertexShader(vs->GetBufferPointer(), vs->GetBufferSize(), nullptr, &vertex_)) ||
        FAILED(device->CreatePixelShader(ps->GetBufferPointer(), ps->GetBufferSize(), nullptr, &pixel_)))
      return false;

    D3D11_BUFFER_DESC params{};
    params.ByteWidth = sizeof(Params);
    params.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    if (FAILED(device->CreateBuffer(&params, nullptr, &constants_))) return false;
    auto table = [&](UINT bytes, const float* data, ID3D11Buffer** buffer, ID3D11ShaderResourceView** view) {
      D3D11_BUFFER_DESC desc{};
      desc.ByteWidth = bytes;
      desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
      D3D11_SUBRESOURCE_DATA initial{data, 0, 0};
      D3D11_SHADER_RESOURCE_VIEW_DESC srv{};
      srv.Format = DXGI_FORMAT_R32_FLOAT;
      srv.ViewDimension = D3D11_SRV_DIMENSION_BUFFER;
      srv.Buffer.NumElements = bytes / sizeof(float);
      return SUCCEEDED(device->CreateBuffer(&desc, &initial, buffer)) &&
             SUCCEEDED(device->CreateShaderResourceView(*buffer, &srv, view));
    };
    const auto& t = PqTable();
    if (!table(sizeof(t.nits), t.nits, nits_.GetAddressOf(), light_.GetAddressOf()) ||
        !table(sizeof(t.pq), t.pq, codes_.GetAddressOf(), pq_.GetAddressOf()))
      return false;
    D3D11_TEXTURE2D_DESC src{};
    src.Width = width_ = width;
    src.Height = height_ = height;
    src.MipLevels = src.ArraySize = src.SampleDesc.Count = 1;
    src.Format = DXGI_FORMAT_R16G16B16A16_UINT;
    src.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    return SUCCEEDED(device->CreateTexture2D(&src, nullptr, &input_)) &&
           SUCCEEDED(device->CreateShaderResourceView(input_.Get(), nullptr, &image_));
  }

  // This context and swapchain are private to the presenter thread.
  bool Draw(
      ID3D11Device* device, ID3D11DeviceContext* ctx, ID3D11Texture2D* output, const DvTarget& target,
      const pleazyng_standard_dv_frame& f, const low_latency::Trim& trim, const std::vector<uint16_t>& rgba) {
    if (!image_ || !output || f.width != width_ || f.height != height_ || rgba.size() != size_t(width_) * height_ * 4 ||
        f.level1[1] > 4095 || f.source_max_pq > 4095 || target.peak_pq < 2055 || target.peak_pq > 4095)
      return false;
    D3D11_TEXTURE2D_DESC desc{};
    output->GetDesc(&desc);
    if (desc.Format != DXGI_FORMAT_R10G10B10A2_UNORM || desc.Width != width_ || desc.Height != height_ ||
        desc.SampleDesc.Count != 1)
      return false;
    unsigned invalid = 0;
    for (size_t i = 0; i < rgba.size(); i += 4) invalid |= rgba[i] | rgba[i + 1] | rgba[i + 2];
    if (invalid > 4095) return false;
    Ptr<ID3D11RenderTargetView> view;
    if (FAILED(device->CreateRenderTargetView(output, nullptr, &view))) return false;
    const low_latency::Mapper m(PqTable(), target, f, trim);
    Params params{{m.black, m.peak, m.knee, m.roll}, {m.saturation_gain, m.chroma_weight}};
    for (int i = 0; i < 3; ++i) {
      std::copy_n(m.nonlinear + i * 3, 3, params.opponent[i]);
      std::copy_n(m.linear + i * 3, 3, params.gamut[i]);
      std::copy_n(target.gamut.data() + i * 3, 3, params.sink[i]);
      std::copy_n(m.add[i], 3, params.positive[i]);
      std::copy_n(m.subtract[i], 3, params.negative[i]);
    }
    ctx->UpdateSubresource(input_.Get(), 0, nullptr, rgba.data(), width_ * 8, 0);
    ctx->UpdateSubresource(constants_.Get(), 0, nullptr, &params, 0, 0);
    if (reset_ || m.tone) ctx->UpdateSubresource(codes_.Get(), 0, nullptr, m.Codes(), 0, 0);
    reset_ = m.tone;
    D3D11_VIEWPORT viewport{0, 0, float(width_), float(height_), 0, 1};
    ctx->RSSetViewports(1, &viewport);
    ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    ctx->VSSetShader(vertex_.Get(), nullptr, 0);
    ctx->PSSetShader(pixel_.Get(), nullptr, 0);
    ctx->PSSetConstantBuffers(0, 1, constants_.GetAddressOf());
    ID3D11ShaderResourceView* sources[] = {image_.Get(), light_.Get(), pq_.Get()};
    ctx->PSSetShaderResources(0, 3, sources);
    ctx->OMSetRenderTargets(1, view.GetAddressOf(), nullptr);
    ctx->Draw(3, 0);
    ctx->OMSetRenderTargets(0, nullptr, nullptr);
    ID3D11ShaderResourceView* none[3]{};
    ctx->PSSetShaderResources(0, 3, none);
    return SUCCEEDED(device->GetDeviceRemovedReason());
  }
};

}  // namespace mpv::windv
