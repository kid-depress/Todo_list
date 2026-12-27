import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/todo_draft.dart';
import '../models/todo_filter.dart';
import '../models/todo_item.dart';
import '../services/notification_service.dart';
import '../services/todo_storage.dart';
import '../widgets/todo_editor_sheet.dart';
import 'background_keepalive_guide_page.dart';
import 'settings_page.dart';

const double _homeMaxWidth = 720;

class _TodoStateSnapshot {
  const _TodoStateSnapshot({
    required this.todos,
    required this.nextId,
    required this.filter,
  });

  final List<TodoItem> todos;
  final int nextId;
  final TodoFilter filter;
}

class TodoHomePage extends StatefulWidget {
  const TodoHomePage({
    super.key,
    this.storage,
    this.notificationService,
    required this.seedColor,
    required this.onSeedColorChanged,
  });

  final TodoStorage? storage;
  final NotificationService? notificationService;
  final ValueListenable<Color> seedColor;
  final Future<void> Function(Color color) onSeedColorChanged;

  @override
  State<TodoHomePage> createState() => _TodoHomePageState();
}

class _TodoHomePageState extends State<TodoHomePage> {
  late final TodoStorage _storage;
  late final NotificationService _notificationService;
  late final bool _ownsNotificationService;
  StreamSubscription<int>? _notificationSubscription;

  List<TodoItem> _todos = <TodoItem>[];
  int _nextId = 1;
  TodoFilter _filter = TodoFilter.pending;
  bool _loading = true;
  final List<int> _pendingNotificationTodoIds = <int>[];
  bool _showingReminderDialog = false;
  NotificationPermissionStatus? _permissionStatus;
  bool _autoStartConfirmed = false;
  bool _unrestrictedBackgroundConfirmed = false;

  @override
  void initState() {
    super.initState();
    _storage = widget.storage ?? TodoStorage();
    _notificationService = widget.notificationService ?? NotificationService();
    _ownsNotificationService = widget.notificationService == null;
    _notificationSubscription = _notificationService.notificationSelectionStream
        .listen(_handleNotificationSelection);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _notificationSubscription?.cancel();
    if (_ownsNotificationService) {
      unawaited(_notificationService.dispose());
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _notificationService.initialize();
    final List<TodoItem> todos = await _storage.loadTodos();
    final int nextId = await _storage.loadNextId();
    final bool autoStartConfirmed = await _storage.loadAutoStartConfirmed();
    final bool unrestrictedBackgroundConfirmed = await _storage
        .loadUnrestrictedBackgroundConfirmed();
    final NotificationPermissionStatus permissionStatus =
        await _notificationService.getPermissionStatusWithAutoStart(
          autoStartGranted: autoStartConfirmed,
          unrestrictedBackgroundGranted: unrestrictedBackgroundConfirmed,
        );

    if (!mounted) return;

    setState(() {
      _todos = todos;
      _nextId = nextId;
      _loading = false;
      _permissionStatus = permissionStatus;
      _autoStartConfirmed = autoStartConfirmed;
      _unrestrictedBackgroundConfirmed = unrestrictedBackgroundConfirmed;
    });

    _presentReminderDialogIfNeeded();
    unawaited(_notificationService.syncTodos(_todos));

    final DateTime now = DateTime.now();
    final int missedCount = todos
        .where(
          (TodoItem t) =>
              !t.completed && t.dueAt != null && t.dueAt!.isBefore(now),
        )
        .length;
    if (missedCount > 0 && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('有 $missedCount 项提醒已过期')));
      });
    }
  }

  Future<bool> _persistState() async {
    try {
      await _notificationService.syncTodos(_todos);
      await _storage.saveNextId(_nextId);
      await _storage.saveTodos(_todos);
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
      return false;
    }
  }

  _TodoStateSnapshot _createSnapshot() {
    return _TodoStateSnapshot(
      todos: List<TodoItem>.from(_todos),
      nextId: _nextId,
      filter: _filter,
    );
  }

  Future<void> _restoreSnapshot(_TodoStateSnapshot snapshot) async {
    if (!mounted) {
      return;
    }

    setState(() {
      _todos = List<TodoItem>.from(snapshot.todos);
      _nextId = snapshot.nextId;
      _filter = snapshot.filter;
    });

    try {
      await _notificationService.syncTodos(snapshot.todos);
      await _storage.saveNextId(snapshot.nextId);
      await _storage.saveTodos(snapshot.todos);
    } catch (_) {
      // Best effort: the rollback already restored in-memory state.
    }
  }

  Future<void> _runPersistedMutation(VoidCallback mutation) async {
    final _TodoStateSnapshot snapshot = _createSnapshot();
    setState(mutation);

    final bool persisted = await _persistState();
    if (persisted || !mounted) {
      return;
    }

    await _restoreSnapshot(snapshot);
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    await _bootstrap();
  }

  Future<void> _ensureReminderPermissions() async {
    final NotificationPermissionStatus status = await _notificationService
        .ensurePermissionsWithAutoStart(
          autoStartGranted: _autoStartConfirmed,
          unrestrictedBackgroundGranted: _unrestrictedBackgroundConfirmed,
        );
    if (!mounted) return;

    setState(() {
      _permissionStatus = status;
    });

    final String message = status.allRequiredGranted
        ? '提醒权限已开启，可以正常接收提醒'
        : '仍缺少：${status.missingRequiredPermissions.join('、')}';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));

    if (status.canScheduleReminders) {
      await _notificationService.syncTodos(_todos);
    }
  }

  Future<void> _openKeepAliveGuide() async {
    final Object? result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (BuildContext context) => const BackgroundKeepAliveGuidePage(),
      ),
    );

    if (result is! Map<String, bool>) {
      return;
    }

    final bool autoStartConfirmed = result['autoStartConfirmed'] ?? false;
    final bool unrestrictedBackgroundConfirmed =
        result['unrestrictedBackgroundConfirmed'] ?? false;

    await _storage.saveAutoStartConfirmed(autoStartConfirmed);
    await _storage.saveUnrestrictedBackgroundConfirmed(
      unrestrictedBackgroundConfirmed,
    );

    final NotificationPermissionStatus status = await _notificationService
        .getPermissionStatusWithAutoStart(
          autoStartGranted: autoStartConfirmed,
          unrestrictedBackgroundGranted: unrestrictedBackgroundConfirmed,
        );

    if (!mounted) return;

    setState(() {
      _autoStartConfirmed = autoStartConfirmed;
      _unrestrictedBackgroundConfirmed = unrestrictedBackgroundConfirmed;
      _permissionStatus = status;
    });
  }

  void _handleNotificationSelection(int todoId) {
    _pendingNotificationTodoIds.add(todoId);
    _presentReminderDialogIfNeeded();
  }

  void _presentReminderDialogIfNeeded() {
    if (!mounted ||
        _loading ||
        _showingReminderDialog ||
        _pendingNotificationTodoIds.isEmpty) {
      return;
    }

    final int todoId = _pendingNotificationTodoIds.removeAt(0);
    final TodoItem? item = _findTodoById(todoId);
    if (item == null) {
      return;
    }

    _showingReminderDialog = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      final TodoItem? latestItem = _findTodoById(todoId);
      if (latestItem == null) {
        _showingReminderDialog = false;
        return;
      }

      final bool? shouldOpen = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        builder: (BuildContext context) {
          return _RingingReminderSheet(
            item: latestItem,
            onClose: () => Navigator.of(context).pop(false),
            onOpen: () => Navigator.of(context).pop(true),
          );
        },
      );

      await _notificationService.stopRingtone(todoId);

      _showingReminderDialog = false;

      if (shouldOpen == true && mounted) {
        await _openEditor(item: latestItem);
      }
    });
  }

  List<TodoItem> get _visibleTodos {
    final DateTime now = DateTime.now();
    final List<TodoItem> filtered = switch (_filter) {
      TodoFilter.pending =>
        _todos.where((TodoItem item) => !item.completed).toList(),
      TodoFilter.completed =>
        _todos.where((TodoItem item) => item.completed).toList(),
      TodoFilter.today => _todos.where((TodoItem item) {
        return !item.completed &&
            DateUtils.isSameDay(item.dueAt?.toLocal(), now);
      }).toList(),
    };

    filtered.sort((TodoItem a, TodoItem b) {
      if (a.completed != b.completed) return a.completed ? 1 : -1;
      if (a.dueAt == null && b.dueAt == null) {
        return b.createdAt.compareTo(a.createdAt);
      }
      if (a.dueAt == null) return 1;
      if (b.dueAt == null) return -1;
      return a.dueAt!.compareTo(b.dueAt!);
    });
    return filtered;
  }

  Future<void> _addTodo(TodoDraft draft) async {
    final TodoItem item = TodoItem(
      id: _nextId,
      title: draft.title.trim(),
      notes: draft.notes.trim(),
      dueAt: draft.dueAt,
      ringOnReminder: draft.ringOnReminder,
      createdAt: DateTime.now(),
    );

    await _runPersistedMutation(() {
      _todos = <TodoItem>[item, ..._todos];
      _nextId += 1;
      _filter = TodoFilter.pending;
    });
  }

  Future<void> _updateTodo(TodoItem oldItem, TodoDraft draft) async {
    await _runPersistedMutation(() {
      _todos = _todos.map((TodoItem item) {
        if (item.id != oldItem.id) return item;
        return item.copyWith(
          title: draft.title.trim(),
          notes: draft.notes.trim(),
          dueAt: draft.dueAt,
          ringOnReminder: draft.ringOnReminder,
        );
      }).toList();
    });
  }

  Future<void> _toggleCompleted(TodoItem item, bool completed) async {
    await _runPersistedMutation(() {
      _todos = _todos.map((TodoItem current) {
        if (current.id != item.id) return current;
        return current.copyWith(completed: completed);
      }).toList();
    });
  }

  Future<void> _openEditor({TodoItem? item}) async {
    final TodoDraft? draft = await showModalBottomSheet<TodoDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => TodoEditorSheet(initialItem: item),
    );

    if (draft == null) return;

    if (item == null) {
      await _addTodo(draft);
    } else {
      await _updateTodo(item, draft);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 84,
        titleSpacing: 20,
        centerTitle: true,
        excludeHeaderSemantics: true,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: colors.onSurface,
        title: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _homeMaxWidth),
          child: Row(
            children: <Widget>[
              const Expanded(child: _HomeBrand()),
              _buildSettingsButton(colors),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _loading ? null : () => _openEditor(),
        tooltip: '新建任务',
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        shape: const CircleBorder(),
        elevation: 4,
        child: const Icon(Icons.add_rounded, size: 28),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double inset = math.max(
                    20.0,
                    (constraints.maxWidth - _homeMaxWidth) / 2,
                  );
                  return RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(inset, 12, inset, 88),
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Semantics(
                                container: true,
                                header: true,
                                child: Text(
                                  switch (_filter) {
                                    TodoFilter.pending => '待办任务',
                                    TodoFilter.today => '今天提醒',
                                    TodoFilter.completed => '已完成',
                                  },
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Semantics(
                              container: true,
                              button: true,
                              child: _buildFilterMenu(colors),
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),
                        _AnimatedTaskList(
                          todos: _visibleTodos,
                          emptyMessage: switch (_filter) {
                            TodoFilter.pending => '暂无待办任务',
                            TodoFilter.today => '今天没有待办提醒',
                            TodoFilter.completed => '暂无已完成任务',
                          },
                          onOpenEditor: _openEditor,
                          onToggleCompleted: _toggleCompleted,
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildSettingsButton(ColorScheme colors) {
    final bool needsAttention = _permissionStatus?.allRequiredGranted == false;

    return IconButton(
      tooltip: needsAttention ? '设置，提醒权限待确认' : '设置',
      icon: Badge(
        isLabelVisible: needsAttention,
        backgroundColor: colors.primary,
        child: const Icon(Icons.settings_outlined, size: 27),
      ),
      onPressed: _loading
          ? null
          : () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => SettingsPage(
                  seedColor: widget.seedColor,
                  onSeedColorChanged: widget.onSeedColorChanged,
                  onCheckReminderPermissions: _ensureReminderPermissions,
                  onOpenKeepAliveGuide: _openKeepAliveGuide,
                ),
              ),
            ),
    );
  }

  Widget _buildFilterMenu(ColorScheme colors) {
    final BorderRadius borderRadius = BorderRadius.circular(28);
    return PopupMenuButton<TodoFilter>(
      tooltip: '筛选任务',
      initialValue: _filter,
      position: PopupMenuPosition.under,
      borderRadius: borderRadius,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainer,
      onSelected: (TodoFilter filter) => setState(() => _filter = filter),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<TodoFilter>>[
        for (final TodoFilter filter in TodoFilter.values)
          PopupMenuItem<TodoFilter>(
            value: filter,
            child: Semantics(
              selected: filter == _filter,
              child: Text(
                switch (filter) {
                  TodoFilter.pending => '待办',
                  TodoFilter.today => '今天',
                  TodoFilter.completed => '已完成',
                },
                style: filter == _filter
                    ? TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      )
                    : null,
              ),
            ),
          ),
      ],
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: borderRadius,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '筛选',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.filter_list_rounded,
                  color: colors.onSurface,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  TodoItem? _findTodoById(int id) {
    for (final TodoItem item in _todos) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }
}

class _HomeBrand extends StatelessWidget {
  const _HomeBrand();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            Icons.checklist_rounded,
            size: 23,
            color: colors.onPrimary,
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            '待办提醒',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedTaskList extends StatefulWidget {
  const _AnimatedTaskList({
    required this.todos,
    required this.emptyMessage,
    required this.onOpenEditor,
    required this.onToggleCompleted,
  });

  final List<TodoItem> todos;
  final String emptyMessage;
  final Future<void> Function({TodoItem? item}) onOpenEditor;
  final Future<void> Function(TodoItem item, bool completed) onToggleCompleted;

  @override
  State<_AnimatedTaskList> createState() => _AnimatedTaskListState();
}

class _AnimatedTaskListState extends State<_AnimatedTaskList> {
  static const Duration _completeAnimationDuration = Duration(
    milliseconds: 520,
  );

  final Set<int> _completingTodoIds = <int>{};

  @override
  Widget build(BuildContext context) {
    if (widget.todos.isEmpty) {
      final ThemeData theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Text(
          widget.emptyMessage,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      children: widget.todos.map((TodoItem item) {
        final bool hiding = _completingTodoIds.contains(item.id);

        return AnimatedSlide(
          key: ValueKey<String>('task-slide-${item.id}'),
          duration: _completeAnimationDuration,
          curve: Curves.easeInOutCubicEmphasized,
          offset: hiding ? const Offset(0.08, 0) : Offset.zero,
          child: AnimatedOpacity(
            duration: _completeAnimationDuration,
            curve: Curves.easeOutCubic,
            opacity: hiding ? 0 : 1,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: hiding ? 0 : 1),
              duration: _completeAnimationDuration,
              curve: Curves.easeInOutCubicEmphasized,
              builder:
                  (BuildContext context, double heightFactor, Widget? child) {
                    return ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: heightFactor,
                        child: child,
                      ),
                    );
                  },
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _TodoRow(
                  item: item,
                  isAnimatingCompletion: hiding,
                  onTap: () => widget.onOpenEditor(item: item),
                  onToggle: (bool completed) => _handleToggle(item, completed),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Future<void> _handleToggle(TodoItem item, bool completed) async {
    if (_completingTodoIds.contains(item.id)) {
      return;
    }

    if (!completed) {
      await widget.onToggleCompleted(item, false);
      return;
    }

    setState(() {
      _completingTodoIds.add(item.id);
    });

    await Future<void>.delayed(_completeAnimationDuration);
    if (!mounted) {
      return;
    }

    await widget.onToggleCompleted(item, true);
    if (mounted) {
      setState(() => _completingTodoIds.remove(item.id));
    }
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    required this.item,
    required this.isAnimatingCompletion,
    required this.onTap,
    required this.onToggle,
  });

  final TodoItem item;
  final bool isAnimatingCompletion;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool checked = item.completed || isAnimatingCompletion;
    final String notes = item.notes.trim();
    final DateTime? dueAt = item.dueAt?.toLocal();
    final bool overdue =
        !checked && dueAt != null && dueAt.isBefore(DateTime.now());
    final MaterialLocalizations localizations = MaterialLocalizations.of(
      context,
    );
    final Color detailColor = overdue ? colors.error : colors.onSurfaceVariant;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          checked: checked,
          child: IconButton(
            tooltip: checked ? '恢复待办' : '标为完成',
            onPressed: isAnimatingCompletion ? null : () => onToggle(!checked),
            icon: Icon(
              checked
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: checked ? colors.primary : colors.outline,
              size: 30,
            ),
          ),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: checked
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                      decoration: checked ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (notes.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      notes,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DefaultTextStyle.merge(
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: detailColor,
                    ),
                    child: IconTheme(
                      data: IconThemeData(color: detailColor, size: 16),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (dueAt == null)
                            const _TaskDetail(
                              icon: Icons.notifications_none_rounded,
                              label: '未设提醒',
                            )
                          else ...<Widget>[
                            _TaskDetail(
                              icon: Icons.schedule_rounded,
                              label: localizations.formatTimeOfDay(
                                TimeOfDay.fromDateTime(dueAt),
                                alwaysUse24HourFormat:
                                    MediaQuery.alwaysUse24HourFormatOf(context),
                              ),
                            ),
                            _TaskDetail(
                              icon: Icons.calendar_today_outlined,
                              label: localizations.formatCompactDate(dueAt),
                            ),
                            if (item.ringOnReminder)
                              const Tooltip(
                                message: '提醒时响铃',
                                child: Icon(Icons.notifications_rounded),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TaskDetail extends StatelessWidget {
  const _TaskDetail({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon),
        const SizedBox(width: 5),
        Flexible(child: Text(label)),
      ],
    );
  }
}

class _RingingReminderSheet extends StatelessWidget {
  const _RingingReminderSheet({
    required this.item,
    required this.onClose,
    required this.onOpen,
  });

  final TodoItem item;
  final VoidCallback onClose;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Dismissible(
      key: ValueKey<int>(item.id),
      direction: DismissDirection.down,
      onDismissed: (_) => onClose(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          18 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.alarm_on_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '提醒时间到了',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  item.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (item.notes.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    item.notes.trim(),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  '向下滑动可关闭闹钟',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: onClose,
                        child: const Text('关闭闹钟'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: onOpen,
                        child: const Text('打开任务'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
