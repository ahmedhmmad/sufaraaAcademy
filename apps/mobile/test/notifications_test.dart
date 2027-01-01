import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/features/messages/notifications_screen.dart';
import 'package:sufaraa_app/features/messages/conversation_screen.dart';

class _Inbox extends Fake implements TeacherApi {
  final read = <String>[];
  @override
  Future<List<dynamic>> notifications() async => [
    for (final id in ['one', 'two'])
      <String, dynamic>{
        'id': id, 'title': id, 'created_at': '2026-12-13T09:00:00Z',
        'read_at': read.contains(id) ? '2026-12-13T09:01:00Z' : null,
      }
  ];

  @override
  Future<int> unreadNotifications() async => 2 - read.length;

  @override
  Future<void> markNotificationRead(String id) async => read.add(id);
}

class _Threads extends _Inbox {
  @override
  Future<Map<String, dynamic>> conversation(String id) async {
    if (id != 'first') throw StateError('denied');
    read.add('one');
    return {'id': id, 'notification_ids': ['one']};
  }
}

void main() {
  test('opening a conversation refreshes the bell and keeps the other thread unread', () async {
    final api = _Threads();
    final scope = ProviderContainer.test(overrides: [
      currentUidProvider.overrideWithValue('owner'),
      apiProvider.overrideWithValue(api),
    ]);
    expect(await scope.read(unreadNotificationsProvider.future), 2);
    expect((await scope.read(notificationsProvider.future)).first['read_at'], isNull);
    await scope.read(conversationProvider('first').future);
    expect(await scope.read(unreadNotificationsProvider.future), 1);
    final rows = await scope.read(notificationsProvider.future);
    expect(rows.first['read_at'], isNotNull);
    expect(rows.last['read_at'], isNull);
  });
  testWidgets('individual reads refresh the count once and hide mark-all at zero', (tester) async {
    final api = _Inbox();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUidProvider.overrideWithValue('owner'),
        apiProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: NotificationsScreen()),
    ));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(tester.element(find.byType(NotificationsScreen)));
    expect(scope.read(unreadNotificationsProvider).value, 2);
    for (final title in ['one', 'one', 'two']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(scope.read(unreadNotificationsProvider).value, title == 'one' ? 1 : 0);
    }
    expect(api.read, ['one', 'two']);
    expect(find.text('تعليم الكل كمقروء'), findsNothing);
  });

  test('message opens its conversation only for valid conversation metadata', () {
    const id = '051bf42e-a159-4f35-834a-47fc55985c21';
    final item = {'link': '/correspondence', 'kind': 'message', 'entity_type': 'conversation', 'entity_id': id};
    expect(notificationDestination(item), '/conversation/$id');
    expect(notificationDestination({...item, 'entity_id': '../other'}), '/messages');
    expect(notificationDestination({...item, 'kind': 'other'}), '/messages');
  });

  test('only supported app destinations are opened', () {
    expect(notificationRoute('/correspondence'), '/messages');
    expect(notificationRoute('/requests/051bf42e-a159-4f35-834a-47fc55985c21'), '/requests/051bf42e-a159-4f35-834a-47fc55985c21');
    expect(notificationRoute('//other.example/requests'), isNull);
    expect(notificationRoute('/unknown'), isNull);
    expect(notificationRoute('/reports/monthly/051bf42e-a159-4f35-834a-47fc55985c21'), '/report/051bf42e-a159-4f35-834a-47fc55985c21');
    expect(notificationRoute('/reports/monthly?m=2026-12&t=hifz'), '/reports');
    expect(notificationRoute(null), isNull);
  });
}
