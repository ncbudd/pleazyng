package com.edde746.plezy.mpv;

import java.util.Arrays;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.Set;

/** Native discovery closure for the provider actually selected for a model. */
public final class LiteRtRuntimePolicy {
  private LiteRtRuntimePolicy() {}

  public static Set<String> requiredLibraries(
      String abi, Collection<String> providers, boolean gpuAvailable) {
    if (!Arrays.asList("arm64-v8a", "armeabi-v7a", "x86_64").contains(abi)) {
      throw new IllegalArgumentException("Unsupported LiteRT process ABI");
    }
    Set<String> libraries = new LinkedHashSet<>(Arrays.asList("libLiteRt.so", "libplezy_litert_motion.so"));
    if (gpuAvailable) libraries.add("libLiteRtClGlAccelerator.so");
    for (String provider : providers) {
      if ("intel-openvino".equals(provider)) {
        if (!"x86_64".equals(abi)) throw new IllegalArgumentException("OpenVINO requires x86_64");
        libraries.addAll(Arrays.asList(
            "libLiteRtCompilerPlugin_IntelOpenvino.so", "libLiteRtDispatch_IntelOpenvino.so",
            "libopenvino.so", "libopenvino_intel_npu_plugin.so", "libopenvino_ir_frontend.so",
            "libopenvino_tensorflow_lite_frontend.so", "libtbb.so"));
        continue;
      }
      if (!"arm64-v8a".equals(abi)) throw new IllegalArgumentException("Mobile NPU requires arm64-v8a");
      switch (provider) {
        case "qualcomm":
          libraries.addAll(Arrays.asList("libLiteRtCompilerPlugin_Qualcomm.so", "libLiteRtDispatch_Qualcomm.so"));
          break;
        case "mediatek":
          libraries.addAll(Arrays.asList("libLiteRtCompilerPlugin_MediaTek.so", "libLiteRtDispatch_MediaTek.so"));
          break;
        case "google-tensor":
          libraries.addAll(Arrays.asList("libLiteRtCompilerPlugin_google_tensor.so", "libLiteRtDispatch_GoogleTensor.so"));
          break;
        case "samsung":
          libraries.addAll(Arrays.asList("libLiteRtCompilerPlugin_Samsung.so", "libLiteRtDispatch_Samsung.so"));
          break;
        default:
          throw new IllegalArgumentException("Unknown LiteRT provider: " + provider);
      }
    }
    return libraries;
  }
}
