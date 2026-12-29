import '../../core/constants.dart';

enum SyncOperationType { upsert, delete, saveSettings }

class SyncOperation {
  SyncOperation({
    required this.id,
    required this.type,
    required this.collection,
    required this.payload,
    required this.createdAt,
    this.baseVersions = const <String, String>{},
  });

  final String id;
  final SyncOperationType type;
  final String collection;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final Map<String, String> baseVersions;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'collection': collection,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
        'baseVersions': baseVersions,
      };

  static SyncOperation fromJson(Map<String, dynamic> json) => SyncOperation(
        id: json['id'] as String? ?? '',
        type: SyncOperationType.values.firstWhere(
          (SyncOperationType e) => e.name == json['type'],
          orElse: () => SyncOperationType.upsert,
        ),
        collection: json['collection'] as String? ?? DbKeys.transactions,
        payload: (json['payload'] as Map? ?? const <String, dynamic>{})
            .cast<String, dynamic>(),
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        baseVersions: (json['baseVersions'] as Map? ?? const <String, String>{})
            .map((dynamic k, dynamic v) => MapEntry('$k', '$v')),
      );
}

class SyncState {
  const SyncState({
    this.pendingCount = 0,
    this.syncing = false,
    this.lastError,
    this.lastSyncedAt,
  });

  final int pendingCount;
  final bool syncing;
  final String? lastError;
  final DateTime? lastSyncedAt;

  bool get hasPending => pendingCount > 0;

  SyncState copyWith({
    int? pendingCount,
    bool? syncing,
    Object? lastError = _unset,
    Object? lastSyncedAt = _unset,
  }) =>
      SyncState(
        pendingCount: pendingCount ?? this.pendingCount,
        syncing: syncing ?? this.syncing,
        lastError:
            identical(lastError, _unset) ? this.lastError : lastError as String?,
        lastSyncedAt: identical(lastSyncedAt, _unset)
            ? this.lastSyncedAt
            : lastSyncedAt as DateTime?,
      );

  static const Object _unset = Object();
}
