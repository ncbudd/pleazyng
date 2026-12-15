package com.edde746.plezy.mpv;

import java.io.FilterInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.DigestInputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import org.tukaani.xz.XZInputStream;

/** Bounded streaming decoder for the lossless model packs generated during the build. */
public final class PackedMotionModel {
  private static final long MAX_PACK_BYTES = 128L * 1024 * 1024;
  private static final long MAX_MODEL_BYTES = 64L * 1024 * 1024;
  // The producer uses a 16 MiB dictionary. Allow the decoder's small fixed
  // overhead, but reject a corrupt/unsupported header before a large allocation.
  private static final int DECODER_MEMORY_LIMIT_KIB = 17 * 1024;

  private PackedMotionModel() {}

  /**
   * Write only the requested model, while validating the entire pack and footer.
   * The caller owns a unique temporary file and promotes it only after this
   * succeeds and the file descriptor is synced. No uncompressed pack is cached.
   */
  public static void extract(
      InputStream source,
      OutputStream destination,
      long packedBytes,
      String packedSha256,
      long unpackedBytes,
      long offset,
      long modelBytes,
      String modelSha256) throws IOException {
    if (packedBytes <= 0 || packedBytes > MAX_PACK_BYTES
        || unpackedBytes <= 0 || unpackedBytes > MAX_PACK_BYTES
        || modelBytes <= 0 || modelBytes > MAX_MODEL_BYTES
        || offset < 0 || offset > unpackedBytes - modelBytes
        || !isSha256(packedSha256) || !isSha256(modelSha256)) {
      throw new IOException("Invalid packed motion model metadata");
    }
    MessageDigest packedDigest = sha256();
    MessageDigest modelDigest = sha256();
    BoundedInputStream bounded = new BoundedInputStream(source, packedBytes);
    long total = 0;
    long written = 0;
    try (XZInputStream decoded = new XZInputStream(
        new DigestInputStream(bounded, packedDigest), DECODER_MEMORY_LIMIT_KIB)) {
      byte[] buffer = new byte[64 * 1024];
      int count;
      while ((count = decoded.read(buffer)) != -1) {
        if (Thread.currentThread().isInterrupted()) {
          throw new IOException("Motion model extraction cancelled");
        }
        if (count == 0) continue;
        if (total > unpackedBytes - count) {
          throw new IOException("Motion model pack exceeds its declared size");
        }
        long start = Math.max(total, offset);
        long end = Math.min(total + count, offset + modelBytes);
        if (end > start) {
          int position = (int) (start - total);
          int length = (int) (end - start);
          destination.write(buffer, position, length);
          modelDigest.update(buffer, position, length);
          written += length;
        }
        total += count;
      }
    }
    if (total != unpackedBytes || written != modelBytes || bounded.count != packedBytes
        || !hex(packedDigest.digest()).equalsIgnoreCase(packedSha256)
        || !hex(modelDigest.digest()).equalsIgnoreCase(modelSha256)) {
      throw new IOException("Motion model pack size or SHA-256 does not match its manifest");
    }
  }

  private static boolean isSha256(String value) {
    return value != null && value.matches("[a-fA-F0-9]{64}");
  }

  private static MessageDigest sha256() {
    try {
      return MessageDigest.getInstance("SHA-256");
    } catch (NoSuchAlgorithmException impossible) {
      throw new IllegalStateException("SHA-256 is unavailable", impossible);
    }
  }

  private static String hex(byte[] bytes) {
    char[] result = new char[bytes.length * 2];
    char[] digits = "0123456789abcdef".toCharArray();
    for (int index = 0; index < bytes.length; ++index) {
      result[index * 2] = digits[(bytes[index] & 0xff) >>> 4];
      result[index * 2 + 1] = digits[bytes[index] & 0xf];
    }
    return new String(result);
  }

  private static final class BoundedInputStream extends FilterInputStream {
    private final long limit;
    long count = 0;

    BoundedInputStream(InputStream input, long limit) {
      super(input);
      this.limit = limit;
    }

    @Override
    public int read() throws IOException {
      int value = in.read();
      if (value >= 0 && ++count > limit) {
        throw new IOException("Compressed motion model pack exceeds its declared size");
      }
      return value;
    }

    @Override
    public int read(byte[] bytes, int offset, int length) throws IOException {
      if (length == 0) return 0;
      int allowed = (int) Math.min((long) length, limit - count + 1);
      int read = in.read(bytes, offset, allowed);
      if (read > 0) {
        count += read;
        if (count > limit) {
          throw new IOException("Compressed motion model pack exceeds its declared size");
        }
      }
      return read;
    }
  }
}
