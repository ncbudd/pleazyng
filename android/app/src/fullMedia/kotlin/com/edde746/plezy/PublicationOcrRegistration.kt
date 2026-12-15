package com.edde746.plezy

import io.flutter.embedding.engine.FlutterEngine

internal fun registerPublicationOcr(engine: FlutterEngine) {
  if (!engine.plugins.has(PublicationOcrPlugin::class.java)) engine.plugins.add(PublicationOcrPlugin())
}
