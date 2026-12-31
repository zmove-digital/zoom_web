import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/files/export_file.dart';
import '../core/files/platform_file.dart';
import '../data/sync/data_store_port.dart';

enum RestoreOutcome { ok, invalid }

class BackupService {
  BackupService(this._store);

  final DataStorePort _store;

  Map<String, dynamic> buildPayload() {
    return <String, dynamic>{
      'app': AppInfo.appName,
      'appVersion': AppInfo.version,
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'data': _store.snapshot(),
    };
  }

  String _encodedBackup() {
    final Map<String, dynamic> payload = buildPayload();
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  String _stamp() {
    final DateTime now = DateTime.now();
    return '${now.year}${_two(now.month)}${_two(now.day)}_'
        '${_two(now.hour)}${_two(now.minute)}';
  }

  Future<void> shareBackup({
    String? email,
    String? destination,
  }) async {
    final String encoded = _encodedBackup();
    final String filename = 'zoom_backup_${_stamp()}.json';
    final String subject =
        'Backup ZOOM - ${DateTime.now().toIso8601String().substring(0, 10)}';
    final StringBuffer body = StringBuffer(
      'Segue o backup dos meus dados do ZOOM. Guarde este arquivo em local seguro.',
    );
    if (destination != null && destination.isNotEmpty) {
      body.write('\n\nDestino escolhido: $destination.');
    }
    if (email != null && email.isNotEmpty) {
      body.write('\n\nDica: envie para $email.');
    }

    await exportFile(
      utf8.encode(encoded),
      filename,
      'application/json',
      subject: subject,
      text: body.toString(),
    );
  }

  Future<String?> pickBackupRaw() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['json'],
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return null;
    final PlatformFile picked = result.files.single;
    if (kIsWeb) {
      final Uint8List? bytes = picked.bytes;
      if (bytes == null) return null;
      return utf8.decode(bytes, allowMalformed: true);
    }
    final String? path = picked.path;
    if (path == null) return null;
    return readPlatformTextFile(path);
  }

  Future<RestoreOutcome> restoreFromRaw(String raw) async {
    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return RestoreOutcome.invalid;
    }
    final Object? data = decoded['data'];
    if (data is! Map) return RestoreOutcome.invalid;
    try {
      await _store.restoreSnapshot(data.cast<String, dynamic>());
    } catch (_) {
      return RestoreOutcome.invalid;
    }
    return RestoreOutcome.ok;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
