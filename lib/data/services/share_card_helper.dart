import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Captures a RepaintBoundary card to a PNG image and shares (Android) or saves PNG (Desktop), with clipboard fallback.
class ShareCardHelper {
  static const MethodChannel _channel = MethodChannel('com.offbeat.offbeat/share');

  static Future<void> shareWidgetCard({
    required BuildContext context,
    required GlobalKey boundaryKey,
    required String fallbackText,
    String fileName = 'offbeat_share_card.png',
  }) async {
    try {
      final renderObj = boundaryKey.currentContext?.findRenderObject();
      if (!kIsWeb && renderObj is RenderRepaintBoundary) {
        final img = await renderObj.toImage(pixelRatio: 2.8);
        try {
          final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null) {
            final bytes = byteData.buffer.asUint8List(
              byteData.offsetInBytes,
              byteData.lengthInBytes,
            );
            final safeName = fileName
                .replaceAll(RegExp(r'[\x00-\x1f\x7f\\/:*?"<>|]+'), '_')
                .trim();
            final finalName =
                safeName.isEmpty || safeName == '.' || safeName == '..'
                    ? 'offbeat_share_card.png'
                    : safeName;
            if (defaultTargetPlatform == TargetPlatform.android) {
              final dir = await getTemporaryDirectory();
              final file = File('${dir.path}/$finalName');
              await file.writeAsBytes(bytes);
              await _channel.invokeMethod('shareImage', {
                'path': file.path,
                'text': fallbackText,
              });
              return;
            }
            if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
              final savedPath = await FilePicker.platform.saveFile(
                dialogTitle: 'Save offBeat Share Card',
                fileName: finalName,
                type: FileType.custom,
                allowedExtensions: const ['png'],
                bytes: bytes,
              );
              if (savedPath != null && savedPath.isNotEmpty) {
                await File(savedPath).writeAsBytes(bytes);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Saved share card to $savedPath')),
                  );
                }
              }
              // Do not overwrite clipboard when the user cancels the Save dialog.
              return;
            }
          }
        } finally {
          img.dispose();
        }
      }
    } catch (_) {}

    await Clipboard.setData(ClipboardData(text: fallbackText));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Share card text copied to clipboard.')),
      );
    }
  }
}
