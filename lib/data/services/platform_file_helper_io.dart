import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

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

/// Native Android / Windows filesystem operations for offline audio storage.
class PlatformFileHelper {
  static bool get supportsLocalFilesystem => true;

  static const Set<String> _supportedAudioExts = {
    'mp3',
    'm4a',
    'opus',
    'ogg',
    'flac',
    'wav',
    'aac',
  };

  static Future<String> getDownloadsDirectoryPath() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final offbeatDir = Directory('${baseDir.path}${Platform.pathSeparator}offbeat_downloads');
    if (!await offbeatDir.exists()) {
      await offbeatDir.create(recursive: true);
    }
    return offbeatDir.path;
  }

  static Future<bool> fileExists(String path) async {
    if (path.isEmpty) return false;
    return File(path).exists();
  }

  static Future<int> fileSize(String path) async {
    if (path.isEmpty) return 0;
    final file = File(path);
    if (!await file.exists()) return 0;
    return file.length();
  }

  static Future<void> deleteFile(String path) async {
    if (path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Removes abandoned `.part` download files left over after crashes or interrupted writes.
  static Future<int> cleanupPartialDownloads() async {
    try {
      final dirPath = await getDownloadsDirectoryPath();
      final dir = Directory(dirPath);
      if (!await dir.exists()) return 0;
      var removed = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.part')) {
          try {
            await entity.delete();
            removed++;
          } catch (_) {}
        }
      }
      return removed;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> writeStreamToFile({
    required Stream<List<int>> byteStream,
    required String targetPath,
    required int totalBytes,
    required void Function(double progress) onProgress,
  }) async {
    final tempFile = File('$targetPath.part');
    final sink = tempFile.openWrite();
    var received = 0;

    try {
      await for (final chunk in byteStream) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          onProgress((received / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      if (received <= 0) {
        throw StateError('Empty audio stream received.');
      }
      if (totalBytes > 0 && received < totalBytes) {
        throw StateError(
          'Incomplete download ($received / $totalBytes bytes).',
        );
      }
      if (totalBytes <= 0 && received < 16 * 1024) {
        throw StateError('Incomplete download ($received bytes).');
      }

      final finalFile = File(targetPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await tempFile.rename(targetPath);
      onProgress(1.0);
      return received;
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  static Future<List<LocalAudioEntry>> scanDirectoryForAudio(
    String directoryPath,
  ) async {
    final dir = Directory(directoryPath);
    if (!await dir.exists()) return const [];

    final entries = <LocalAudioEntry>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isNotEmpty
          ? entity.uri.pathSegments.last
          : entity.path;
      final dot = name.lastIndexOf('.');
      if (dot <= 0 || dot == name.length - 1) continue;
      final ext = name.substring(dot + 1).toLowerCase();
      if (!_supportedAudioExts.contains(ext)) continue;

      final stat = await entity.stat();
      entries.add(
        LocalAudioEntry(
          path: entity.path,
          fileName: name.substring(0, dot),
          extension: ext.toUpperCase(),
          sizeBytes: stat.size,
        ),
      );
    }
    return entries;
  }

  static const MethodChannel _mediaExportChannel =
      MethodChannel('com.offbeat.offbeat/media_export');

  /// Exports a downloaded audio file to device Music/Offbeat (MediaStore on Android, ~/Music on desktop).
  static Future<String> exportAudioToMusic({
    required String sourcePath,
    required String fileName,
    String mimeType = 'audio/ogg',
  }) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw StateError('Offline audio file not found.');
    }
    final sanitized = fileName
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final finalName = sanitized.isNotEmpty ? sanitized : 'offbeat_track.ogg';

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final exported = await _mediaExportChannel.invokeMethod<String>(
        'exportToMusic',
        {
          'sourcePath': sourcePath,
          'fileName': finalName,
          'mimeType': mimeType,
        },
      );
      if (exported != null && exported.isNotEmpty) return exported;
    }

    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        (await getApplicationDocumentsDirectory()).path;
    final outDir = Directory(
      '$home${Platform.pathSeparator}Music${Platform.pathSeparator}Offbeat',
    );
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }
    final target = File('${outDir.path}${Platform.pathSeparator}$finalName');
    await src.copy(target.path);
    return target.path;
  }
}
