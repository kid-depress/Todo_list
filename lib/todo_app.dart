import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'pages/todo_home_page.dart';
import 'services/notification_service.dart';
import 'services/todo_storage.dart';

class TodoApp extends StatefulWidget {
  const TodoApp({super.key, this.storage, this.notificationService});

  final TodoStorage? storage;
  final NotificationService? notificationService;

  @override
  State<TodoApp> createState() => _TodoAppState();
}

class _TodoAppState extends State<TodoApp> {
  final ValueNotifier<Color> _seedColor = ValueNotifier<Color>(Colors.blue);
  late final TodoStorage _storage;
  late Future<void> _themeUpdate;

  @override
  void initState() {
    super.initState();
    _storage = widget.storage ?? TodoStorage();
    _themeUpdate = _loadTheme();
  }

  @override
  void dispose() {
    _seedColor.dispose();
    super.dispose();
  }

  Future<void> _loadTheme() async {
    final int? argb = await _storage.loadThemeSeedColor();
    if (mounted && argb != null && argb >= 0xFF000000 && argb <= 0xFFFFFFFF) {
      _seedColor.value = Color(argb);
    }
  }

  Future<void> _saveSeedColor(Color color) {
    _themeUpdate = _themeUpdate
        .onError<Object>((Object _, StackTrace _) {})
        .then((_) async {
          if (!mounted || color.toARGB32() == _seedColor.value.toARGB32()) {
            return;
          }
          await _storage.saveThemeSeedColor(color.toARGB32());
          if (mounted) _seedColor.value = color;
        });
    return _themeUpdate;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: _seedColor,
      builder: (BuildContext context, Color color, Widget? home) {
        return _buildApp(color, home!);
      },
      child: TodoHomePage(
        storage: _storage,
        notificationService: widget.notificationService,
        seedColor: _seedColor,
        onSeedColorChanged: _saveSeedColor,
      ),
    );
  }

  Widget _buildApp(Color seedColor, Widget home) {
    return MaterialApp(
      title: '待办提醒',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      themeMode: ThemeMode.system,
      theme: _buildTheme(seedColor, Brightness.light),
      darkTheme: _buildTheme(seedColor, Brightness.dark),
      home: home,
    );
  }

  ThemeData _buildTheme(Color seedColor, Brightness brightness) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final Brightness iconBrightness = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: iconBrightness,
          statusBarBrightness: brightness,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: iconBrightness,
          systemNavigationBarContrastEnforced: false,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        surfaceTintColor: scheme.surfaceTint,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
    );
  }
}
