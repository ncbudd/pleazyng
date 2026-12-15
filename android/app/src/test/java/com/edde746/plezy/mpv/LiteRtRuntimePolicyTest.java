package com.edde746.plezy.mpv;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.util.Collections;
import java.util.Set;
import org.junit.Test;

public class LiteRtRuntimePolicyTest {
  @Test
  public void genericDeviceStagesOnlyCoreAndAvailableFallback() {
    Set<String> libraries = LiteRtRuntimePolicy.requiredLibraries("armeabi-v7a", Collections.emptyList(), true);
    assertEquals(3, libraries.size());
    assertTrue(libraries.contains("libLiteRtClGlAccelerator.so"));
    assertEquals(2, LiteRtRuntimePolicy.requiredLibraries("arm64-v8a", Collections.emptyList(), false).size());
  }

  @Test
  public void qualcommDoesNotStageSamsungTensorOrMediatek() {
    Set<String> libraries = LiteRtRuntimePolicy.requiredLibraries("arm64-v8a", Collections.singleton("qualcomm"), true);
    assertEquals(5, libraries.size());
    assertTrue(libraries.contains("libLiteRtDispatch_Qualcomm.so"));
    assertFalse(libraries.contains("libLiteRtDispatch_Samsung.so"));
    assertFalse(libraries.contains("libLiteRtDispatch_GoogleTensor.so"));
    assertFalse(libraries.contains("libLiteRtDispatch_MediaTek.so"));
  }

  @Test
  public void intelRetainsItsRuntimeAndFrontendClosure() {
    Set<String> libraries = LiteRtRuntimePolicy.requiredLibraries("x86_64", Collections.singleton("intel-openvino"), true);
    assertEquals(10, libraries.size());
    assertTrue(libraries.contains("libtbb.so"));
    assertTrue(libraries.contains("libopenvino_intel_npu_plugin.so"));
    assertTrue(libraries.contains("libopenvino_tensorflow_lite_frontend.so"));
  }

  @Test
  public void rejectsUnsupportedProviderAbiPairs() {
    assertThrows(IllegalArgumentException.class,
        () -> LiteRtRuntimePolicy.requiredLibraries("armeabi-v7a", Collections.singleton("qualcomm"), true));
    assertThrows(IllegalArgumentException.class,
        () -> LiteRtRuntimePolicy.requiredLibraries("arm64-v8a", Collections.singleton("intel-openvino"), true));
    assertThrows(IllegalArgumentException.class,
        () -> LiteRtRuntimePolicy.requiredLibraries("arm64-v8a", Collections.singleton("unknown"), true));
    assertThrows(IllegalArgumentException.class,
        () -> LiteRtRuntimePolicy.requiredLibraries("x86", Collections.emptyList(), true));
  }
}
