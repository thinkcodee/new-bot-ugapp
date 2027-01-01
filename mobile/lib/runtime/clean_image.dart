import 'dart:math';
import 'dart:ui' as ui;

// Old drafts and shared files may carry GPS, timestamps or embedded thumbnails.
// Rebuild from decoded pixels at the one boundary shared by every model API.
Future<String> cleanImage(String source) async {
  if (source.length > 10666700 ||
      !(source.startsWith('data:image/jpeg;base64,') ||
          source.startsWith('data:image/png;base64,'))) {
    throw const FormatException();
  }
  final bytes = UriData.parse(source).contentAsBytes();
  final supported = switch (bytes) {
    [255, 216, 255, ...] || [137, 80, 78, 71, ...] => true,
    _ => false,
  };
  if (bytes.length > 8000000 || !supported) {
    throw const FormatException();
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    if (width <= 0 || height <= 0 || width * height > 50000000) {
      throw const FormatException();
    }
    // Bound the output even when a highly compressed JPEG becomes RGBA.
    final limit = min(
      1800 / max(width, height),
      sqrt(1900000 / (width * height)),
    );
    codec = await descriptor.instantiateCodec(
      targetWidth: (width * limit).round().clamp(1, width),
      targetHeight: (height * limit).round().clamp(1, height),
    );
    if (codec.frameCount != 1) throw const FormatException();
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null || png.lengthInBytes > 8000000) {
      throw const FormatException();
    }
    return UriData.fromBytes(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      mimeType: 'image/png',
    ).toString();
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
