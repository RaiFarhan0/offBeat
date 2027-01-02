import 'dart:async';

/// Web stub implementation when native filesystem access is unavailable.
class PlatformFileHelper {
  static bool get supportsLocalFilesystem => false;

  static Future<String> getDownloadsDirectoryPath() async => '';

  static Future<bool> fileExists(String path) async => false;

  static Future<int> fileSize(String path) async => 0;

  static Future<void> deleteFile(String path) async {}

  static Future<int> cleanupPartialDownloads() async => 0;

  static Future<int> writeStreamToFile({
    required Stream<List<int>> byteStream,
    required String targetPath,
    required int totalBytes,
    required void Function(double progress) onProgress,
    bool Function()? isCancelled,
  }) async {
    throw UnsupportedError('Offline file writing is not supported on Web.');
  }

  static Future<List<LocalAudioEntry>> scanDirectoryForAudio(
    String directoryPath,
  ) async =>
      const [];

  static String sanitizeExportFileName(String rawName, {String fallbackExt = 'ogg'}) =>
      rawName.replaceAll(RegExp(r'[\x00-\x1f\x7f\\/:*?"<>|]+'), '_').trim();

  static Future<String> exportAudioToMusic({
    required String sourcePath,
    required String fileName,
    String mimeType = 'audio/ogg',
  }) async {
    throw UnsupportedError('Export to Music folder is not supported on Web.');
  }
}

class LocalAudioEntry {
  const LocalAudioEntry({
    required this.path,
    required this.fileName,
    required this.extension,
    required this.sizeBytes,
  });

  final String path;
  final String fileName;
  final String extension;
  final int sizeBytes;
}
