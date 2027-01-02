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
    'mp4',
    'webm',
    'opus',
    'ogg',
    'flac',
    'wav',
    'aac',
  };

  static final Set<String> _activePartPaths = <String>{};

  static const Set<String> _windowsReservedNames = {
    'con',
    'prn',
    'aux',
    'nul',
    'com1',
    'com2',
    'com3',
    'com4',
    'com5',
    'com6',
    'com7',
    'com8',
    'com9',
    'lpt1',
    'lpt2',
    'lpt3',
    'lpt4',
    'lpt5',
    'lpt6',
    'lpt7',
    'lpt8',
    'lpt9',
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
        if (entity is File &&
            entity.path.toLowerCase().endsWith('.part') &&
            !_activePartPaths.contains(entity.path)) {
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

  static bool _looksLikeHtmlError(List<int> headerBytes) {
    final len = headerBytes.length < 128 ? headerBytes.length : 128;
    final prefix = String.fromCharCodes(headerBytes.sublist(0, len))
        .trimLeft()
        .toLowerCase();
    return prefix.startsWith('<!doctype html') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<?xml');
  }

  static Future<int> writeStreamToFile({
    required Stream<List<int>> byteStream,
    required String targetPath,
    required int totalBytes,
    required void Function(double progress) onProgress,
    bool Function()? isCancelled,
  }) async {
    final tempFile = File('$targetPath.part');
    await tempFile.parent.create(recursive: true);
    _activePartPaths.add(tempFile.path);
    final sink = tempFile.openWrite();
    var received = 0;
    final headSample = <int>[];

    try {
      await for (final chunk in byteStream) {
        if (isCancelled != null && isCancelled()) {
          throw StateError('Download cancelled.');
        }
        if (headSample.length < 128 && chunk.isNotEmpty) {
          final need = 128 - headSample.length;
          headSample.addAll(chunk.take(need));
        }
        if (totalBytes > 0 && received + chunk.length > totalBytes) {
          throw StateError(
            'Stream exceeded expected size (${received + chunk.length} / $totalBytes bytes).',
          );
        }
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
      if (_looksLikeHtmlError(headSample)) {
        throw StateError('Received HTML/error response instead of audio.');
      }
      if (totalBytes > 0 && received != totalBytes) {
        throw StateError(
          'Incomplete download ($received / $totalBytes bytes).',
        );
      }
      if (totalBytes <= 0 && received < 16 * 1024) {
        throw StateError('Incomplete download ($received bytes).');
      }

      // Atomic swap with backup so a failed rename never deletes a working file.
      final finalFile = File(targetPath);
      final backupFile = File('$targetPath.bak');
      var movedExistingToBackup = false;
      try {
        if (await backupFile.exists()) {
          await backupFile.delete();
        }
        if (await finalFile.exists()) {
          await finalFile.rename(backupFile.path);
          movedExistingToBackup = true;
        }
        await tempFile.rename(targetPath);
        if (movedExistingToBackup && await backupFile.exists()) {
          try {
            await backupFile.delete();
          } catch (_) {}
        }
      } catch (_) {
        if (movedExistingToBackup &&
            await backupFile.exists() &&
            !await finalFile.exists()) {
          try {
            await backupFile.rename(targetPath);
          } catch (_) {}
        }
        rethrow;
      }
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
    } finally {
      _activePartPaths.remove(tempFile.path);
    }
  }

  static Future<List<LocalAudioEntry>> scanDirectoryForAudio(
    String directoryPath,
  ) async {
    final root = Directory(directoryPath);
    if (!await root.exists()) return const [];

    final entries = <LocalAudioEntry>[];
    final stack = <Directory>[root];
    final seenDirs = <String>{};

    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (!seenDirs.add(current.path)) continue;
      try {
        await for (final entity in current.list(followLinks: false)) {
          if (entity is Directory) {
            stack.add(entity);
            continue;
          }
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : entity.path.split(RegExp(r'[\\/]')).last;
          final dot = name.lastIndexOf('.');
          if (dot <= 0 || dot == name.length - 1) continue;
          final ext = name.substring(dot + 1).toLowerCase();
          if (!_supportedAudioExts.contains(ext)) continue;

          try {
            final stat = await entity.stat();
            if (stat.size <= 0) continue;
            entries.add(
              LocalAudioEntry(
                path: entity.path,
                fileName: name.substring(0, dot),
                extension: ext.toUpperCase(),
                sizeBytes: stat.size,
              ),
            );
          } catch (_) {}
        }
      } catch (_) {
        // Skip restricted subdirectories without aborting the entire scan.
      }
    }
    return entries;
  }

  static String sanitizeExportFileName(String rawName, {String fallbackExt = 'ogg'}) {
    var cleaned = rawName
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'offbeat_track.$fallbackExt';
    }
    final dot = cleaned.lastIndexOf('.');
    var stem = dot > 0 ? cleaned.substring(0, dot) : cleaned;
    final ext = dot > 0 && dot < cleaned.length - 1
        ? cleaned.substring(dot + 1).toLowerCase()
        : fallbackExt;
    stem = stem.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (stem.isEmpty || _windowsReservedNames.contains(stem.toLowerCase())) {
      stem = 'offbeat_track_$stem'.replaceAll(RegExp(r'_$'), '');
    }
    if (stem.length > 100) {
      stem = stem.substring(0, 100).trimRight();
    }
    return '$stem.$ext';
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
    final fallbackExt = switch (mimeType.toLowerCase()) {
      'audio/mp4' || 'audio/m4a' || 'audio/aac' => 'm4a',
      'audio/webm' => 'webm',
      'audio/mpeg' => 'mp3',
      'audio/flac' => 'flac',
      _ => 'ogg',
    };
    final finalName = sanitizeExportFileName(fileName, fallbackExt: fallbackExt);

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
