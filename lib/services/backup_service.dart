import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/files/export_file.dart';
import '../core/files/platform_file.dart';
import '../core/storage/storage_service.dart';
import 'backup_crypto.dart';

enum RestoreOutcome { ok, needsPin, wrongPinOrCorrupted, invalid }

class BackupService {
  BackupService(this._db);

  final StorageService _db;

  Map<String, dynamic> buildPayload() {
    return <String, dynamic>{
      'app': AppInfo.appName,
      'appVersion': AppInfo.version,
      'schemaVersion': StorageService.schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'data': _db.snapshot(),
    };
  }

  String _encodedBackup({String? pin}) {
    final bool protect = pin != null && pin.isNotEmpty;
    final Map<String, dynamic> payload =
        protect ? BackupCrypto.encrypt(buildPayload(), pin) : buildPayload();
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  String _stamp() {
    final DateTime now = DateTime.now();
    return '${now.year}${_two(now.month)}${_two(now.day)}_'
        '${_two(now.hour)}${_two(now.minute)}';
  }

  Future<void> shareBackup({
    String? email,
    String? pin,
    String? destination,
  }) async {
    final String encoded = _encodedBackup(pin: pin);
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
    if (pin != null && pin.isNotEmpty) {
      body.write(
        '\n\nEste arquivo está protegido pelo PIN do app. '
        'Para restaurar, informe o mesmo PIN.',
      );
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
    // No mobile/desktop, file_picker usa o caminho do arquivo via FFI.
    // A leitura é feita por platformReadFile para manter este arquivo livre de dart:io.
    final String? path = picked.path;
    if (path == null) return null;
    return readPlatformTextFile(path);
  }

  Future<RestoreOutcome> restoreFromRaw(String raw, {String? pin}) async {
    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return RestoreOutcome.invalid;
    }
    Map<String, dynamic> payload = decoded;
    if (BackupCrypto.isEncrypted(decoded)) {
      if (pin == null || pin.isEmpty) return RestoreOutcome.needsPin;
      final Map<String, dynamic>? plain = BackupCrypto.decrypt(decoded, pin);
      if (plain == null) return RestoreOutcome.wrongPinOrCorrupted;
      payload = plain;
    }
    final Object? data = payload['data'];
    if (data is! Map) return RestoreOutcome.invalid;
    try {
      _db.replaceAll(data.cast<String, dynamic>());
      await _db.flush();
    } catch (_) {
      return RestoreOutcome.invalid;
    }
    return RestoreOutcome.ok;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
