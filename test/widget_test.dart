import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:my_todo_test/models/todo_filter.dart';
import 'package:my_todo_test/models/todo_item.dart';
import 'package:my_todo_test/services/notification_service.dart';
import 'package:my_todo_test/services/todo_storage.dart';
import 'package:my_todo_test/todo_app.dart';

class FakeNotificationService extends NotificationService {
  int syncCount = 0;
  int permissionCheckCount = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<NotificationPermissionStatus> getPermissionStatusWithAutoStart({
    required bool autoStartGranted,
    required bool unrestrictedBackgroundGranted,
  }) async {
    return NotificationPermissionStatus(
      notificationsGranted: true,
      exactAlarmsGranted: true,
      unrestrictedBackgroundGranted: unrestrictedBackgroundGranted,
      batteryOptimizationDisabled: true,
      autoStartGranted: autoStartGranted,
    );
  }

  @override
  Future<void> syncTodos(List<TodoItem> todos) async {
    syncCount += 1;
  }

  @override
  Future<NotificationPermissionStatus> ensurePermissionsWithAutoStart({
    required bool autoStartGranted,
    required bool unrestrictedBackgroundGranted,
  }) {
    permissionCheckCount += 1;
    return getPermissionStatusWithAutoStart(
      autoStartGranted: autoStartGranted,
      unrestrictedBackgroundGranted: unrestrictedBackgroundGranted,
    );
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('opens appearance and reminder settings from the homepage', (
    WidgetTester tester,
  ) async {
    final FakeNotificationService notificationService =
        FakeNotificationService();
    await tester.pumpWidget(TodoApp(notificationService: notificationService));
    await tester.pump();

    expect(find.text('待办提醒'), findsOneWidget);
    expect(find.text('暂无待办任务'), findsOneWidget);
    expect(find.byTooltip('新建任务'), findsOneWidget);
    expect(notificationService.syncCount, greaterThan(0));
    final Finder settingsButton = find.byIcon(Icons.settings_outlined);
    expect(
      tester.getCenter(settingsButton).dx,
      greaterThan(tester.getCenter(find.text('筛选')).dx),
    );
    expect(find.byIcon(Icons.menu_rounded), findsNothing);

    await tester.tap(settingsButton);
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('外观设置'), findsOneWidget);
    expect(find.text('检查提醒权限'), findsOneWidget);
    expect(find.text('后台保活引导'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);

    await tester.tap(find.text('检查提醒权限'));
    await tester.pumpAndSettle();
    expect(notificationService.permissionCheckCount, 1);

    await tester.tap(find.text('后台保活引导'));
    await tester.pumpAndSettle();
    expect(find.text('为什么会清后台后不提醒'), findsOneWidget);
  });

  testWidgets('filters tasks from the homepage menu', (
    WidgetTester tester,
  ) async {
    final DateTime now = DateTime.now();
    final TodoStorage storage = TodoStorage();
    await storage.saveTodos(<TodoItem>[
      TodoItem(id: 1, title: '无日期任务', createdAt: now),
      TodoItem(
        id: 2,
        title: '今日事项',
        notes: '准备会议资料',
        createdAt: now,
        dueAt: DateTime(now.year, now.month, now.day, 23, 59, 59),
        ringOnReminder: true,
      ),
      TodoItem(id: 3, title: '完成事项', createdAt: now, completed: true),
    ]);

    await tester.pumpWidget(
      TodoApp(storage: storage, notificationService: FakeNotificationService()),
    );
    await tester.pumpAndSettle();

    expect(find.text('待办任务'), findsOneWidget);
    expect(find.text('无日期任务'), findsOneWidget);
    expect(find.text('准备会议资料'), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
    expect(find.byTooltip('提醒时响铃'), findsOneWidget);

    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckedPopupMenuItem<TodoFilter>), findsNothing);
    await tester.tap(find.widgetWithText(PopupMenuItem<TodoFilter>, '今天'));
    await tester.pumpAndSettle();
    expect(find.text('今天提醒'), findsOneWidget);
    expect(find.text('今日事项'), findsOneWidget);
    expect(find.text('无日期任务'), findsNothing);

    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<TodoFilter>, '已完成'));
    await tester.pumpAndSettle();
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('完成事项'), findsOneWidget);
    expect(find.text('今日事项'), findsNothing);
  });

  testWidgets('creates, opens and completes tasks without a row menu', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 30, bottom: 48);
    tester.view.viewPadding = tester.view.padding;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await tester.pumpWidget(
      TodoApp(notificationService: FakeNotificationService()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('新建任务'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '买咖啡');
    await tester.ensureVisible(find.text('保存'));
    expect(
      tester.getBottomLeft(find.widgetWithText(FilledButton, '保存')).dy,
      lessThanOrEqualTo(844 - 48),
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('买咖啡'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '买咖啡豆');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('买咖啡豆'), findsOneWidget);
    expect(find.byTooltip('任务操作'), findsNothing);
    expect(find.byIcon(Icons.more_vert_rounded), findsNothing);

    await tester.tap(find.byTooltip('标为完成'));
    await tester.pumpAndSettle();
    expect(find.text('暂无待办任务'), findsOneWidget);

    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<TodoFilter>, '已完成'));
    await tester.pumpAndSettle();
    expect(find.text('买咖啡豆'), findsOneWidget);
  });

  testWidgets('follows system brightness with the saved seed color', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    final TodoStorage storage = TodoStorage();
    const Color seed = Color(0xFFBD3545);
    await storage.saveThemeSeedColor(seed.toARGB32());
    await tester.pumpWidget(
      TodoApp(storage: storage, notificationService: FakeNotificationService()),
    );
    await tester.pumpAndSettle();

    void expectTheme(Brightness brightness, Brightness icons) {
      final ThemeData theme = Theme.of(tester.element(find.byType(AppBar)));
      expect(theme.brightness, brightness);
      expect(
        theme.colorScheme.primary,
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness).primary,
      );
      final overlay = theme.appBarTheme.systemOverlayStyle!;
      expect(overlay.statusBarIconBrightness, icons);
      expect(overlay.systemNavigationBarIconBrightness, icons);
    }

    expectTheme(Brightness.dark, Brightness.light);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    expect(find.text('当前为深色模式'), findsOneWidget);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expectTheme(Brightness.light, Brightness.dark);
    expect(find.text('当前为浅色模式'), findsOneWidget);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expectTheme(Brightness.dark, Brightness.light);
    expect(find.text('当前为深色模式'), findsOneWidget);
    expect(find.text('#BD3545'), findsOneWidget);
  });

  testWidgets('applies preset and custom seed colors across app restarts', (
    WidgetTester tester,
  ) async {
    final TodoStorage storage = TodoStorage();
    final TodoApp app = TodoApp(
      storage: storage,
      notificationService: FakeNotificationService(),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '外观设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '紫色'));
    await tester.pumpAndSettle();
    expect(await storage.loadThemeSeedColor(), Colors.deepPurple.toARGB32());
    expect(
      Theme.of(tester.element(find.text('外观设置'))).colorScheme.primary,
      ColorScheme.fromSeed(seedColor: Colors.deepPurple).primary,
    );

    await tester.tap(find.text('自定义种子色'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '#GG1234');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 6 位十六进制颜色值'), findsOneWidget);

    const Color customSeed = Color(0xFFBD3545);
    await tester.enterText(find.byType(TextFormField), '#bd3545');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('#BD3545'), findsOneWidget);
    expect(await storage.loadThemeSeedColor(), customSeed.toARGB32());

    final Color expectedPrimary = ColorScheme.fromSeed(
      seedColor: customSeed,
    ).primary;
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('#BD3545'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .backgroundColor,
      expectedPrimary,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('待办任务'))).colorScheme.primary,
      expectedPrimary,
    );
  });

  test('can schedule reminders before keepalive guidance is confirmed', () {
    const NotificationPermissionStatus status = NotificationPermissionStatus(
      notificationsGranted: true,
      exactAlarmsGranted: true,
      unrestrictedBackgroundGranted: false,
      batteryOptimizationDisabled: true,
      autoStartGranted: false,
    );

    expect(status.canScheduleReminders, isTrue);
    expect(status.allRequiredGranted, isFalse);
  });
}
