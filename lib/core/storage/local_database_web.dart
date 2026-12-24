import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'storage_service.dart';

@JS('globalThis.indexedDB')
external web.IDBFactory get _indexedDB;

/// IndexedDB-backed JSON document store for the web.
///
/// Uses the exact same JSON document layout as [LocalDatabase] on mobile, so
/// encrypted backups are 100% interchangeable between web and mobile.
class LocalDatabaseWeb implements StorageService {
  LocalDatabaseWeb._(this._db, this._data);

  final web.IDBDatabase _db;
  Map<String, dynamic> _data;
  Future<void> _writeQueue = Future<void>.value();

  static const String _dbName = 'zoom_local_db';
  static const String _storeName = 'documents';
  static const String _recordKey = 'zoom_db';

  static Future<LocalDatabaseWeb> open() async {
    final web.IDBDatabase db = await _openDb();
    final Map<String, dynamic> data = await _read(db);
    data.putIfAbsent('meta', () => <String, dynamic>{});
    (data['meta'] as Map<String, dynamic>)['schemaVersion'] =
        StorageService.schemaVersion;
    return LocalDatabaseWeb._(db, data);
  }

  static Future<web.IDBDatabase> _openDb() async {
    final Completer<web.IDBDatabase> completer = Completer<web.IDBDatabase>();
    final web.IDBOpenDBRequest request = _indexedDB.open(_dbName, 1);

    request.addEventListener(
      'upgradeneeded',
      (web.Event _) {
        final web.IDBDatabase database = request.result as web.IDBDatabase;
        if (!database.objectStoreNames.contains(_storeName)) {
          database.createObjectStore(_storeName);
        }
      }.toJS,
    );
    request.addEventListener(
      'success',
      (web.Event _) {
        if (!completer.isCompleted) {
          completer.complete(request.result as web.IDBDatabase);
        }
      }.toJS,
    );
    request.addEventListener(
      'error',
      (web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Não foi possível abrir o IndexedDB do ZOOM.'),
          );
        }
      }.toJS,
    );
    return completer.future;
  }

  static Future<Map<String, dynamic>> _read(web.IDBDatabase db) async {
    try {
      final web.IDBTransaction tx = db.transaction(_storeName.toJS, 'readonly');
      final web.IDBRequest request = tx
          .objectStore(_storeName)
          .get(_recordKey.toJS);
      final JSAny? raw = await _awaitRequest(request);
      if (raw == null) return <String, dynamic>{};
      final String text = (raw as JSString).toDart;
      if (text.trim().isEmpty) return <String, dynamic>{};
      final Object? decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Future<JSAny?> _awaitRequest(web.IDBRequest request) {
    final Completer<JSAny?> completer = Completer<JSAny?>();
    request.addEventListener(
      'success',
      (web.Event _) {
        if (!completer.isCompleted) completer.complete(request.result);
      }.toJS,
    );
    request.addEventListener(
      'error',
      (web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Erro ao acessar o IndexedDB do ZOOM.'),
          );
        }
      }.toJS,
    );
    return completer.future;
  }

  @override
  Map<String, dynamic> get raw => _data;

  @override
  List<Map<String, dynamic>> listOf(String key) {
    final Object? value = _data[key];
    if (value is List) {
      return value
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
          .toList();
    }
    return <Map<String, dynamic>>[];
  }

  @override
  void setList(String key, List<Map<String, dynamic>> value) {
    _data[key] = value;
    scheduleSave();
  }

  @override
  Map<String, dynamic> mapOf(String key) {
    final Object? value = _data[key];
    if (value is Map) return value.cast<String, dynamic>();
    return <String, dynamic>{};
  }

  @override
  void setMap(String key, Map<String, dynamic> value) {
    _data[key] = value;
    scheduleSave();
  }

  @override
  void replaceAll(Map<String, dynamic> data) {
    _data = Map<String, dynamic>.from(data);
    scheduleSave();
  }

  @override
  Map<String, dynamic> snapshot() =>
      jsonDecode(jsonEncode(_data)) as Map<String, dynamic>;

  @override
  void scheduleSave() {
    _writeQueue = _writeQueue.then((_) => _save());
  }

  @override
  Future<void> flush() => _writeQueue;

  Future<void> _save() async {
    try {
      final String encoded = jsonEncode(_data);
      final web.IDBTransaction tx = _db.transaction(
        _storeName.toJS,
        'readwrite',
      );
      final web.IDBRequest request = tx
          .objectStore(_storeName)
          .put(encoded.toJS, _recordKey.toJS);
      await _awaitRequest(request);
    } catch (_) {
      // Falha silenciosa: os dados permanecem em memória.
    }
  }
}
