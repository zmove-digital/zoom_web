import 'package:flutter_test/flutter_test.dart';
import 'package:zoom/core/constants.dart';
import 'package:zoom/data/remote/supabase_user_data_repository.dart';
import 'package:zoom/data/remote/user_data_repository.dart';
import 'package:zoom/data/sync/user_data_store.dart';

class _StaticSnapshotRepository implements UserDataRepository {
  _StaticSnapshotRepository(this.snapshot);

  final UserDataSnapshot snapshot;

  @override
  Future<UserDataSnapshot> fetchAll(String userId) async => snapshot;

  @override
  Future<Map<String, DateTime>> upsert(
    String userId,
    String collection,
    List<Map<String, dynamic>> items, {
    Map<String, DateTime>? baseVersions,
  }) async =>
      const <String, DateTime>{};

  @override
  Future<void> delete(
    String userId,
    String collection,
    List<String> ids, {
    Map<String, DateTime>? baseVersions,
  }) async {}

  @override
  Future<DateTime> saveSettings(
    String userId,
    Map<String, dynamic> settings, {
    String? pinHash,
    String? pinSalt,
  }) async =>
      DateTime.utc(2026, 12, 31);
}

void main() {
  test(
      'parseSnapshotRpc lê chaves lógicas e de tabela da RPC '
      'zoom_fetch_account_snapshot sem perder coleções', () {
    final Map<String, dynamic> rpcPayload = <String, dynamic>{
      'ownerId': 'uid-1',
      'loadedAt': '2026-12-31T05:00:00+00:00',
      // Migration 004 usa chaves lógicas (DbKeys) para estas coleções:
      'accounts': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'acc-1',
          'name': 'Carteira',
          'type': 'cash',
          'initial_balance': 100.0,
          'color_hex': '06D6A0',
          'updated_at': '2026-12-31T05:00:00+00:00',
        },
      ],
      'categories': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'cat-1',
          'name': 'Supermercado',
          'kind': 'expense',
          'color_hex': 'FF6B6B',
          'icon_code_point': 0xe59c,
          'sticker': '',
          'is_default': true,
          'updated_at': '2026-12-31T05:00:00+00:00',
        },
      ],
      'transactions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'tx-1',
          'type': 'expense',
          'amount': 25.5,
          'category_id': 'cat-1',
          'account_id': 'acc-1',
          'date': '2026-12-31T05:13:01.469+00:00',
          'description': 'Teste Browser Staging',
          'notes': '',
          'is_paid': true,
          'created_at': '2026-12-31T05:13:08.303+00:00',
          'updated_at': '2026-12-31T05:13:08.765343+00:00',
        },
      ],
      'budgets': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'bud-1',
          'category_id': 'cat-1',
          'limit_amount': 500.0,
          'month_key': '2026-12',
          'updated_at': '2026-12-31T05:00:00+00:00',
        },
      ],
      'goals': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'goal-1',
          'name': 'Viagem',
          'target_amount': 1000.0,
          'color_hex': '06D6A0',
          'icon_code_point': 0xe8f7,
          'updated_at': '2026-12-31T05:00:00+00:00',
        },
      ],
      // Migration 004 usa nome da tabela para estas chaves:
      'zoom_goal_contributions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'gc-1',
          'goal_id': 'goal-1',
          'account_id': 'acc-1',
          'amount': 200.0,
          'date': '2026-12-30T12:00:00+00:00',
          'updated_at': '2026-12-30T12:00:00+00:00',
        },
      ],
      'zoom_agenda_entries': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'ag-1',
          'date': '2026-12-31T12:00:00+00:00',
          'title': 'Consulta',
          'content': 'Retorno',
          'mood': 'good',
          'color_hex': '6C5CE7',
          'tags': <String>['saude'],
          'rating': 4,
          'created_at': '2026-12-30T10:00:00+00:00',
          'updated_at': '2026-12-30T10:00:00+00:00',
        },
      ],
      'zoom_reminders': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'rem-1',
          'title': 'Pagar fatura',
          'date_time': '2027-01-05T12:00:00+00:00',
          'message': 'Fatura do cartão',
          'repeat': 'monthly',
          'enabled': true,
          'updated_at': '2026-12-30T10:00:00+00:00',
        },
      ],
      'settings': <String, dynamic>{
        'onboarding_done': true,
        'user_name': 'Rodrigo',
        'currency_code': 'BRL',
        'theme_mode': 'system',
      },
    };

    final UserDataSnapshot snapshot =
        SupabaseUserDataRepository.parseSnapshotRpc(rpcPayload);

    expect(snapshot.collections[DbKeys.accounts], hasLength(1));
    expect(snapshot.collections[DbKeys.accounts]!.first['name'], 'Carteira');
    expect(snapshot.collections[DbKeys.categories], hasLength(1));
    expect(snapshot.collections[DbKeys.categories]!.first['name'], 'Supermercado');
    expect(snapshot.collections[DbKeys.transactions], hasLength(1));
    expect(
      snapshot.collections[DbKeys.transactions]!.first['description'],
      'Teste Browser Staging',
    );
    expect(snapshot.collections[DbKeys.transactions]!.first['amount'], 25.5);
    expect(snapshot.collections[DbKeys.transactions]!.first['isPaid'], isTrue);
    expect(snapshot.collections[DbKeys.budgets], hasLength(1));
    expect(snapshot.collections[DbKeys.budgets]!.first['limit'], 500.0);
    expect(snapshot.collections[DbKeys.goals], hasLength(1));
    expect(
      (snapshot.collections[DbKeys.goals]!.first['contributions'] as List),
      hasLength(1),
    );
    expect(snapshot.collections[DbKeys.agenda], hasLength(1));
    expect(snapshot.collections[DbKeys.agenda]!.first['title'], 'Consulta');
    expect(snapshot.collections[DbKeys.reminders], hasLength(1));
    expect(snapshot.collections[DbKeys.reminders]!.first['dateTime'], isNotNull);

    // Versões indexadas por DbKeys.* para o controle de concorrência do store.
    for (final String key in <String>[
      DbKeys.accounts,
      DbKeys.categories,
      DbKeys.transactions,
      DbKeys.budgets,
      DbKeys.goals,
      DbKeys.agenda,
      DbKeys.reminders,
    ]) {
      expect(snapshot.versions[key], isNotNull, reason: 'versions[$key]');
      expect(snapshot.versions[key], isNotEmpty, reason: 'versions[$key] vazio');
    }
    expect(snapshot.settings?['userName'], 'Rodrigo');
    expect(snapshot.settings?['onboardingDone'], isTrue);
    expect(snapshot.settings?['pin'], '');
  });

  test('UserDataStore.bindUser preserva snapshot parseado da RPC', () async {
    final UserDataSnapshot snapshot = SupabaseUserDataRepository.parseSnapshotRpc(
      <String, dynamic>{
        'transactions': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'tx-1',
            'type': 'expense',
            'amount': 25.5,
            'category_id': 'cat-1',
            'date': '2026-12-31T05:13:01+00:00',
            'description': 'Persistido no Supabase',
            'updated_at': '2026-12-31T05:13:08+00:00',
          },
        ],
        'accounts': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'acc-1',
            'name': 'Carteira',
            'type': 'cash',
            'initial_balance': 0,
            'updated_at': '2026-12-31T05:00:00+00:00',
          },
        ],
      },
    );

    final UserDataStore store =
        UserDataStore(remote: _StaticSnapshotRepository(snapshot));
    await store.bindUser('uid-1');

    expect(store.hasLoadedSnapshot, isTrue);
    expect(store.items(DbKeys.transactions), hasLength(1));
    expect(store.items(DbKeys.accounts), hasLength(1));
  });
}
