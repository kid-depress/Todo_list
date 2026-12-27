import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.seedColor,
    required this.onSeedColorChanged,
    required this.onCheckReminderPermissions,
    required this.onOpenKeepAliveGuide,
  });

  final ValueListenable<Color> seedColor;
  final Future<void> Function(Color color) onSeedColorChanged;
  final AsyncCallback onCheckReminderPermissions;
  final AsyncCallback onOpenKeepAliveGuide;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _openingReminderSettings = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return _SettingsScaffold(
      title: '设置',
      children: <Widget>[
        Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: ListTileTheme(
            data: ListTileThemeData(
              iconColor: colors.primary,
              contentPadding: const EdgeInsets.symmetric(horizontal: 18),
              minTileHeight: 64,
            ),
            child: Column(
              children: <Widget>[
                ValueListenableBuilder<Color>(
                  valueListenable: widget.seedColor,
                  builder: (BuildContext context, Color seedColor, _) {
                    return ListTile(
                      leading: const Icon(Icons.palette_outlined),
                      title: const Text('外观设置'),
                      subtitle: Text(_formatColor(seedColor)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _openAppearanceSettings,
                    );
                  },
                ),
                const Divider(height: 1, indent: 58, endIndent: 18),
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('检查提醒权限'),
                  onTap: _openingReminderSettings
                      ? null
                      : () => _runReminderAction(
                          widget.onCheckReminderPermissions,
                        ),
                ),
                const Divider(height: 1, indent: 58, endIndent: 18),
                ListTile(
                  leading: const Icon(Icons.battery_saver_outlined),
                  title: const Text('后台保活引导'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _openingReminderSettings
                      ? null
                      : () => _runReminderAction(widget.onOpenKeepAliveGuide),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openAppearanceSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => _AppearanceSettingsPage(
          seedColor: widget.seedColor,
          onSeedColorChanged: widget.onSeedColorChanged,
        ),
      ),
    );
  }

  Future<void> _runReminderAction(AsyncCallback action) async {
    if (_openingReminderSettings) return;
    setState(() => _openingReminderSettings = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开提醒设置，请重试')));
      }
    } finally {
      if (mounted) setState(() => _openingReminderSettings = false);
    }
  }
}

class _AppearanceSettingsPage extends StatefulWidget {
  const _AppearanceSettingsPage({
    required this.seedColor,
    required this.onSeedColorChanged,
  });

  final ValueListenable<Color> seedColor;
  final Future<void> Function(Color color) onSeedColorChanged;

  @override
  State<_AppearanceSettingsPage> createState() =>
      _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<_AppearanceSettingsPage> {
  static const List<(String, Color)> _presets = <(String, Color)>[
    ('蓝色', Colors.blue),
    ('绿色', Colors.green),
    ('紫色', Colors.deepPurple),
    ('橙色', Colors.deepOrange),
    ('青色', Colors.teal),
  ];

  bool _savingColor = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    return _SettingsScaffold(
      title: '外观设置',
      children: <Widget>[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
          ),
          title: const Text('跟随系统'),
          subtitle: Text(isDark ? '当前为深色模式' : '当前为浅色模式'),
        ),
        const SizedBox(height: 16),
        Text('种子色', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        ValueListenableBuilder<Color>(
          valueListenable: widget.seedColor,
          builder: (BuildContext context, Color seedColor, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final (String label, Color color) in _presets)
                      ChoiceChip(
                        label: Text(label),
                        avatar: CircleAvatar(backgroundColor: color),
                        showCheckmark: false,
                        selected: color.toARGB32() == seedColor.toARGB32(),
                        onSelected: _savingColor
                            ? null
                            : (bool selected) {
                                if (selected) _applySeedColor(color);
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Semantics(
                  container: true,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.colorize_rounded),
                    title: const Text('自定义种子色'),
                    subtitle: Text(_formatColor(seedColor)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _savingColor ? null : _pickCustomSeedColor,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _applySeedColor(Color color) async {
    if (_savingColor) return;
    setState(() => _savingColor = true);
    try {
      await widget.onSeedColorChanged(color);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('种子色保存失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => _savingColor = false);
    }
  }

  Future<void> _pickCustomSeedColor() async {
    final GlobalKey<FormState> formKey = GlobalKey<FormState>();
    String input = _formatColor(widget.seedColor.value);
    final Color? color = await showDialog<Color>(
      context: context,
      builder: (BuildContext dialogContext) {
        void submit() {
          if (formKey.currentState!.validate()) {
            Navigator.of(dialogContext).pop(_parseColor(input));
          }
        }

        return AlertDialog(
          title: const Text('自定义种子色'),
          content: Form(
            key: formKey,
            child: TextFormField(
              initialValue: input,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '十六进制颜色',
                hintText: '#2196F3',
              ),
              onChanged: (String value) => input = value,
              onFieldSubmitted: (_) => submit(),
              validator: (String? value) =>
                  _parseColor(value ?? '') == null ? '请输入 6 位十六进制颜色值' : null,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: submit, child: const Text('应用')),
          ],
        );
      },
    );
    if (color != null && mounted) await _applySeedColor(color);
  }

  static Color? _parseColor(String input) {
    final String hex = input.trim().replaceFirst(RegExp(r'^#'), '');
    if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
    return Color(0xFF000000 | int.parse(hex, radix: 16));
  }
}

class _SettingsScaffold extends StatelessWidget {
  const _SettingsScaffold({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: Center(
          child: SizedBox(
            width: 720,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

String _formatColor(Color color) {
  final int rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
