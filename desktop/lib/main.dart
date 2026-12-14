import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'api.dart';
import 'pages/appearance_page.dart';
import 'pages/history_page.dart';
import 'pages/servers_page.dart';
import 'pages/settings_page.dart';
import 'theme/liquid_glass.dart';

void main() => runApp(const CommanderApp());

class CommanderApp extends StatefulWidget {
  final String? descriptorPath;
  const CommanderApp({super.key, this.descriptorPath});

  @override
  State<CommanderApp> createState() => _CommanderAppState();
}

class _CommanderAppState extends State<CommanderApp> {
  ThemeMode _themeMode = ThemeMode.system;
  int _accentIndex = 0;
  bool _prefsDirty = false;

  @override
  void initState() {
    super.initState();
    _loadUiPrefs();
  }

  File? _resolveUiPrefsFile() {
    final desc = widget.descriptorPath ?? Platform.environment['DC_DESCRIPTOR'];
    if (desc != null && desc.trim().isNotEmpty) {
      final dir = File(desc).parent;
      return File('${dir.path}${Platform.pathSeparator}ui_prefs.json');
    }
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.trim().isNotEmpty) {
      return File(
        '$home${Platform.pathSeparator}.desktop-commander${Platform.pathSeparator}ui_prefs.json',
      );
    }
    return null;
  }

  ThemeMode _parseThemeMode(Object? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> _loadUiPrefs() async {
    try {
      final file = _resolveUiPrefsFile();
      if (file == null || !await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final mode = _parseThemeMode(decoded['themeMode']);
      final rawAccent = decoded['accentIndex'];
      final accent = rawAccent is int
          ? rawAccent.clamp(0, kAccentOptions.length - 1)
          : 0;
      if (!mounted || _prefsDirty) return;
      setState(() {
        _themeMode = mode;
        _accentIndex = accent;
      });
    } catch (_) {}
  }

  Future<void> _saveUiPrefs(ThemeMode mode, int accentIndex) async {
    try {
      final file = _resolveUiPrefsFile();
      if (file == null) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'themeMode': mode.name,
          'accentIndex': accentIndex,
        }),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final accent = kAccentOptions[_accentIndex].color;
    return MaterialApp(
      title: 'Desktop Commander',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.light),
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          isDense: true,
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.78),
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark),
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          isDense: true,
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.08),
        ),
      ),
      home: ControlPanel(
        descriptorPath: widget.descriptorPath,
        themeMode: _themeMode,
        accentIndex: _accentIndex,
        onThemeModeChanged: (m) {
          _prefsDirty = true;
          setState(() => _themeMode = m);
          _saveUiPrefs(m, _accentIndex);
        },
        onAccentChanged: (i) {
          final clamped = i.clamp(0, kAccentOptions.length - 1);
          _prefsDirty = true;
          setState(() => _accentIndex = clamped);
          _saveUiPrefs(_themeMode, clamped);
        },
      ),
    );
  }
}

class ControlPanel extends StatefulWidget {
  final String? descriptorPath;
  final ThemeMode themeMode;
  final int accentIndex;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<int> onAccentChanged;

  const ControlPanel({
    super.key,
    this.descriptorPath,
    required this.themeMode,
    required this.accentIndex,
    required this.onThemeModeChanged,
    required this.onAccentChanged,
  });

  @override
  State<ControlPanel> createState() => _ControlPanelState();
}

class _ControlPanelState extends State<ControlPanel> with WindowListener {
  ControlApi? _api;
  Timer? _timer;
  Map<String, dynamic>? _snapshot;
  List<Map<String, dynamic>> _historyCalls = const [];
  bool _historyLoading = false;
  String? _error;
  String? _pollError;
  String? _notice;
  bool _busy = false;
  bool _polling = false;
  bool _editing = false;
  int? _focusGeneration;

  int _tabIndex = 0;
  final List<int> _navHistory = [0];
  int _navCursor = 0;

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _name = TextEditingController();
  final _proxy = TextEditingController();
  final _noProxy = TextEditingController();
  final _newServerName = TextEditingController();
  final _newServerUrl = TextEditingController();
  final _newServerNameFocus = FocusNode();

  bool _proxyEnabled = true;
  bool _autoConnect = true;
  bool _preventSleep = false;
  bool _startAtLogin = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await windowManager.ensureInitialized();
      await windowManager.setMinimumSize(const Size(740, 560));
      await windowManager.setSize(const Size(960, 680));
      if (Platform.isMacOS) {
        try {
          await windowManager.setTitleBarStyle(
            TitleBarStyle.hidden,
            windowButtonVisibility: true,
          );
        } catch (_) {}
      }
      if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
        try {
          await windowManager.setPreventClose(true);
        } catch (_) {}
      }
      _api = await ControlApi.load(descriptorPath: widget.descriptorPath);
      await Future.wait([_refresh(), _loadHistory()]);
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Future<void> onWindowClose() async {
    try {
      await windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  Future<void> _closeWindow() async {
    try {
      await windowManager.close();
    } catch (_) {
      exit(0);
    }
  }

  Future<void> _quitAll() async {
    if (_api != null && !_busy) {
      await _action('/quit');
    }
    exit(0);
  }

  Future<void> _refresh() async {
    if (_polling || _api == null) return;
    _polling = true;
    try {
      final data = await _api!.request('GET', '/status');
      if (!mounted) return;
      if (_focusGeneration != data['guiGeneration']) {
        _focusGeneration = data['guiGeneration'] as int;
        try {
          await windowManager.show();
          await windowManager.focus();
        } catch (_) {}
      }
      if (_snapshot == null || !_editing) {
        final settings = data['settings'] as Map<String, dynamic>;
        _name.text = settings['deviceName'] as String? ?? '';
        _proxyEnabled = settings['proxyEnabled'] as bool? ?? true;
        _proxy.text = settings['proxy'] as String? ?? '';
        _noProxy.text = settings['noProxy'] as String? ?? '';
        _autoConnect = settings['autoConnect'] as bool? ?? true;
        _preventSleep = settings['preventSleep'] as bool? ?? false;
        _startAtLogin = settings['startAtLogin'] as bool? ?? false;
      }
      final liveEvents = (data['events'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList()
          .reversed
          .toList();
      if (liveEvents.isNotEmpty) {
        final seen = <String>{
          for (final item in _historyCalls) _callDedupKey(item),
        };
        final incoming = <Map<String, dynamic>>[];
        for (final event in liveEvents) {
          final key = _callDedupKey(event);
          if (seen.add(key)) {
            incoming.add(event);
          }
        }
        if (incoming.isNotEmpty) {
          _historyCalls = [...incoming, ..._historyCalls];
        }
      }
      setState(() {
        _snapshot = data;
        _pollError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _pollError = '$error');
    } finally {
      _polling = false;
    }
  }

  String _callDedupKey(Map<String, dynamic> call) {
    final id = call['id'];
    if (id != null) {
      final text = id.toString();
      if (text.isNotEmpty) return 'id:$text';
    }
    return 'ts:${call['timestamp'] ?? ''}|${call['toolName'] ?? ''}|${call['durationMs'] ?? ''}';
  }

  Future<void> _loadHistory() async {
    if (_api == null || _historyLoading) return;
    setState(() => _historyLoading = true);
    try {
      final res = await _api!.request('GET', '/history');
      if (!mounted) return;
      final calls = (res['calls'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() => _historyCalls = calls);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _clearHistory() async {
    if (_api == null || _historyLoading) return;
    setState(() => _historyLoading = true);
    try {
      await _api!.request('POST', '/history/clear');
      if (!mounted) return;
      setState(() {
        _historyCalls = const [];
        _notice = '已清空调用历史';
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _action(String path) async {
    if (_busy || _api == null) return;
    setState(() {
      _busy = true;
      _notice = null;
      _error = null;
    });
    try {
      final response = await _api!.request('POST', path);
      if (mounted && response['path'] != null) {
        setState(() => _notice = '诊断文件已保存：${response['path']}');
      }
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveSettings(
    Map<String, dynamic> settings, {
    String notice = '设置已保存',
    bool resetEditing = false,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _api!.request('PUT', '/settings', settings);
      if (resetEditing) {
        _editing = false;
      }
      await _refresh();
      if (mounted) setState(() => _notice = notice);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_snapshot == null) return;
    final settings = Map<String, dynamic>.from(_snapshot!['settings'] as Map);
    settings.addAll({
      'deviceName': _name.text.trim(),
      'proxyEnabled': _proxyEnabled,
      'proxy': _proxy.text.trim(),
      'noProxy': _noProxy.text.trim(),
      'autoConnect': _autoConnect,
      'preventSleep': _preventSleep,
      'startAtLogin': _startAtLogin,
    });
    await _saveSettings(settings, resetEditing: true);
  }

  Future<void> _addServer() async {
    if (_snapshot == null || _busy) return;
    final name = _newServerName.text.trim();
    final url = _newServerUrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (name.isEmpty || url.isEmpty) {
      setState(() => _error = '请输入服务端名称和 HTTPS 地址');
      return;
    }
    final settings = Map<String, dynamic>.from(_snapshot!['settings'] as Map);
    final servers = List<Map<String, dynamic>>.from(
      (settings['servers'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
    final id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
    servers.add({'id': id, 'name': name, 'url': url, 'enabled': true});
    settings['servers'] = servers;
    await _saveSettings(settings, notice: '已添加服务端：$name');
    if (_error == null) {
      _newServerName.clear();
      _newServerUrl.clear();
    }
  }

  Future<void> _toggleServer(String id, bool enabled) async {
    if (_snapshot == null || _busy) return;
    final settings = Map<String, dynamic>.from(_snapshot!['settings'] as Map);
    final servers = List<Map<String, dynamic>>.from(
      (settings['servers'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
    for (final s in servers) {
      if (s['id'] == id) s['enabled'] = enabled;
    }
    settings['servers'] = servers;
    await _saveSettings(settings, notice: enabled ? '已启用服务端' : '已禁用服务端');
  }

  Future<void> _removeServer(String id) async {
    if (_snapshot == null || _busy) return;
    final settings = Map<String, dynamic>.from(_snapshot!['settings'] as Map);
    final servers = List<Map<String, dynamic>>.from(
      (settings['servers'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    )..removeWhere((s) => s['id'] == id);
    settings['servers'] = servers;
    await _saveSettings(settings, notice: '已删除服务端');
  }

  void _selectTab(int index, {bool record = true}) {
    if (_tabIndex == index) return;
    setState(() {
      _tabIndex = index;
      if (record) {
        if (_navCursor < _navHistory.length - 1) {
          _navHistory.removeRange(_navCursor + 1, _navHistory.length);
        }
        _navHistory.add(index);
        _navCursor = _navHistory.length - 1;
      }
    });
    if (index == 2) _loadHistory();
  }

  void _goBack() {
    if (_navCursor <= 0) return;
    setState(() {
      _navCursor--;
      _tabIndex = _navHistory[_navCursor];
    });
  }

  void _goForward() {
    if (_navCursor >= _navHistory.length - 1) return;
    setState(() {
      _navCursor++;
      _tabIndex = _navHistory[_navCursor];
    });
  }

  void _focusAddServer() {
    _selectTab(0);
    Future.microtask(() => _newServerNameFocus.requestFocus());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _timer?.cancel();
    _api?.close();
    _search.dispose();
    _searchFocus.dispose();
    _name.dispose();
    _proxy.dispose();
    _noProxy.dispose();
    _newServerName.dispose();
    _newServerUrl.dispose();
    _newServerNameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = GlassPalette(
      isDark: isDark,
      accent: kAccentOptions[widget.accentIndex].color,
    );

    final status = _snapshot?['status'] as Map<String, dynamic>?;
    final online = status?['state'] == 'online';
    final deviceLabel = _name.text.trim().isNotEmpty ? _name.text.trim() : 'Desktop Commander';
    final error = _error ?? _pollError;

    const titles = ['概览与服务端', '连接与代理', '调用历史', '外观与快捷键'];
    final useMeta = Platform.isMacOS;
    final bindings = <ShortcutActivator, VoidCallback>{
      SingleActivator(LogicalKeyboardKey.digit1, meta: useMeta, control: !useMeta): () => _selectTab(0),
      SingleActivator(LogicalKeyboardKey.digit2, meta: useMeta, control: !useMeta): () => _selectTab(1),
      SingleActivator(LogicalKeyboardKey.digit3, meta: useMeta, control: !useMeta): () => _selectTab(2),
      SingleActivator(LogicalKeyboardKey.digit4, meta: useMeta, control: !useMeta): () => _selectTab(3),
      SingleActivator(LogicalKeyboardKey.comma, meta: useMeta, control: !useMeta): () => _selectTab(1),
      SingleActivator(LogicalKeyboardKey.keyN, meta: useMeta, control: !useMeta): _focusAddServer,
      SingleActivator(LogicalKeyboardKey.keyR, meta: useMeta, control: !useMeta): () {
        _refresh();
        _loadHistory();
      },
      SingleActivator(LogicalKeyboardKey.keyS, meta: useMeta, control: !useMeta): _save,
      SingleActivator(LogicalKeyboardKey.keyF, meta: useMeta, control: !useMeta): () => _searchFocus.requestFocus(),
      SingleActivator(LogicalKeyboardKey.keyE, meta: useMeta, control: !useMeta): () => _action('/export'),
      SingleActivator(LogicalKeyboardKey.keyW, meta: useMeta, control: !useMeta): _closeWindow,
      SingleActivator(LogicalKeyboardKey.keyQ, meta: useMeta, control: !useMeta): _quitAll,
    };

    final content = CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.windowBgTop, palette.windowBgBottom],
              ),
            ),
            child: Row(
              children: [
                _buildSidebar(palette, deviceLabel, online),
                Expanded(
                  child: Column(
                    children: [
                      _buildHeader(palette, titles[_tabIndex]),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                          child: LiquidGlassCard(
                            palette: palette,
                            margin: EdgeInsets.zero,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            tint: palette.danger.withValues(alpha: 0.14),
                            child: Row(
                              children: [
                                Icon(Icons.error_outline_rounded, size: 18, color: palette.danger),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SelectableText(
                                    error,
                                    style: TextStyle(fontSize: 13, color: palette.danger),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_notice != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                          child: LiquidGlassCard(
                            palette: palette,
                            margin: EdgeInsets.zero,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            tint: palette.online.withValues(alpha: 0.14),
                            child: Row(
                              children: [
                                Icon(Icons.check_circle_outline_rounded, size: 18, color: palette.online),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SelectableText(
                                    _notice!,
                                    style: TextStyle(fontSize: 13, color: palette.textPrimary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: IndexedStack(
                          index: _tabIndex,
                          children: [
                            ServersPage(
                              palette: palette,
                              snapshot: _snapshot,
                              busy: _busy,
                              hasApi: _api != null,
                              searchQuery: _search.text,
                              newServerName: _newServerName,
                              newServerUrl: _newServerUrl,
                              newServerNameFocus: _newServerNameFocus,
                              onAction: _action,
                              onAddServer: _addServer,
                              onToggleServer: _toggleServer,
                              onRemoveServer: _removeServer,
                              onCopied: (m) => setState(() => _notice = m),
                            ),
                            SettingsPage(
                              palette: palette,
                              busy: _busy,
                              hasApi: _api != null,
                              deviceName: _name,
                              proxy: _proxy,
                              noProxy: _noProxy,
                              proxyEnabled: _proxyEnabled,
                              autoConnect: _autoConnect,
                              startAtLogin: _startAtLogin,
                              preventSleep: _preventSleep,
                              onMarkEditing: () => _editing = true,
                              onProxyEnabledChanged: (v) => setState(() {
                                _proxyEnabled = v;
                                _editing = true;
                              }),
                              onAutoConnectChanged: (v) => setState(() {
                                _autoConnect = v;
                                _editing = true;
                              }),
                              onStartAtLoginChanged: (v) => setState(() {
                                _startAtLogin = v;
                                _editing = true;
                              }),
                              onPreventSleepChanged: (v) => setState(() {
                                _preventSleep = v;
                                _editing = true;
                              }),
                              onSave: _save,
                              onLogoutAll: () => _action('/logout'),
                            ),
                            HistoryPage(
                              palette: palette,
                              calls: _historyCalls,
                              searchQuery: _search.text,
                              loading: _historyLoading,
                              onRefresh: _loadHistory,
                              onClear: _clearHistory,
                              onCopied: (m) => setState(() => _notice = m),
                            ),
                            AppearancePage(
                              palette: palette,
                              themeMode: widget.themeMode,
                              accentIndex: widget.accentIndex,
                              onThemeModeChanged: widget.onThemeModeChanged,
                              onAccentChanged: widget.onAccentChanged,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!Platform.isMacOS) return content;

    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: 'Desktop Commander',
          menus: [
            PlatformMenuItem(
              label: '连接与代理设置…',
              shortcut: const SingleActivator(LogicalKeyboardKey.comma, meta: true),
              onSelected: () => _selectTab(1),
            ),
            PlatformMenuItem(
              label: '关闭窗口（隐藏到菜单栏）',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyW, meta: true),
              onSelected: _closeWindow,
            ),
            PlatformMenuItem(
              label: '退出 Desktop Commander',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyQ, meta: true),
              onSelected: _quitAll,
            ),
          ],
        ),
        PlatformMenu(
          label: '操作',
          menus: [
            PlatformMenuItem(
              label: '添加自定义服务端',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyN, meta: true),
              onSelected: _focusAddServer,
            ),
            PlatformMenuItem(
              label: '刷新状态与历史',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyR, meta: true),
              onSelected: () {
                _refresh();
                _loadHistory();
              },
            ),
            PlatformMenuItem(
              label: '保存设置',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyS, meta: true),
              onSelected: _save,
            ),
            PlatformMenuItem(
              label: '导出诊断文件',
              shortcut: const SingleActivator(LogicalKeyboardKey.keyE, meta: true),
              onSelected: () => _action('/export'),
            ),
          ],
        ),
        PlatformMenu(
          label: '视图',
          menus: [
            PlatformMenuItem(
              label: '概览与服务端',
              shortcut: const SingleActivator(LogicalKeyboardKey.digit1, meta: true),
              onSelected: () => _selectTab(0),
            ),
            PlatformMenuItem(
              label: '连接与代理',
              shortcut: const SingleActivator(LogicalKeyboardKey.digit2, meta: true),
              onSelected: () => _selectTab(1),
            ),
            PlatformMenuItem(
              label: '调用历史',
              shortcut: const SingleActivator(LogicalKeyboardKey.digit3, meta: true),
              onSelected: () => _selectTab(2),
            ),
            PlatformMenuItem(
              label: '外观与快捷键',
              shortcut: const SingleActivator(LogicalKeyboardKey.digit4, meta: true),
              onSelected: () => _selectTab(3),
            ),
          ],
        ),
      ],
      child: content,
    );
  }

  Widget _buildSidebar(GlassPalette palette, String deviceLabel, bool online) {
    final navItems = [
      (0, '概览与服务端', Icons.hub_outlined, const Key('nav-servers')),
      (1, '连接与代理', Icons.tune_rounded, const Key('nav-settings')),
      (2, '调用历史', Icons.history_rounded, const Key('nav-history')),
      (3, '外观与快捷键', Icons.palette_outlined, const Key('nav-appearance')),
    ];

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          width: 232,
          decoration: BoxDecoration(
            color: palette.sidebarBg,
            border: Border(right: BorderSide(color: palette.outerHairline, width: 0.8)),
          ),
          child: Column(
            children: [
              DragToMoveArea(
                child: SizedBox(height: Platform.isMacOS ? 38 : 14, width: double.infinity),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: palette.isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.divider),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 16, color: palette.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          key: const Key('global-search'),
                          controller: _search,
                          focusNode: _searchFocus,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(fontSize: 13, color: palette.textPrimary),
                          decoration: InputDecoration(
                            hintText: '搜索 (⌘F)',
                            hintStyle: TextStyle(fontSize: 13, color: palette.textSecondary),
                            border: InputBorder.none,
                            isDense: true,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      if (_search.text.isNotEmpty)
                        GestureDetector(
                          onTap: () => setState(() => _search.clear()),
                          child: Icon(Icons.close_rounded, size: 14, color: palette.textSecondary),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [palette.accent, palette.accent.withValues(alpha: 0.6)],
                        ),
                      ),
                      child: Icon(
                        online ? Icons.terminal_rounded : Icons.desktop_mac_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            deviceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            'v${_snapshot?['version'] ?? '—'} · ${online ? '在线' : '待机'}',
                            style: TextStyle(fontSize: 11.5, color: palette.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: navItems.map((item) {
                    final (idx, label, icon, key) = item;
                    final selected = _tabIndex == idx;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: InkWell(
                        key: key,
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _selectTab(idx),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: selected ? palette.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.22)
                                      : palette.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Icon(
                                  icon,
                                  size: 15,
                                  color: selected ? Colors.white : palette.accent,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                                    color: selected ? Colors.white : palette.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '关闭窗口后从 Dock 隐藏，后台保活',
                      style: TextStyle(fontSize: 11, color: palette.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _busy || _api == null ? null : _quitAll,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.textSecondary,
                        alignment: Alignment.centerLeft,
                      ),
                      icon: const Icon(Icons.power_settings_new_rounded, size: 15),
                      label: const Text('退出整个程序 (⌘Q)', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(GlassPalette palette, String title) {
    return DragToMoveArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: Row(
          children: [
            LiquidCapsule(
              palette: palette,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: _navCursor > 0 ? _goBack : null,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 18,
                        color: _navCursor > 0 ? palette.textPrimary : palette.textSecondary.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  Container(width: 1, height: 14, color: palette.divider),
                  InkWell(
                    onTap: _navCursor < _navHistory.length - 1 ? _goForward : null,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: _navCursor < _navHistory.length - 1
                            ? palette.textPrimary
                            : palette.textSecondary.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
            const Spacer(),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(right: 10),
                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            LiquidCapsule(
              palette: palette,
              onTap: () {
                _refresh();
                _loadHistory();
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, size: 15, color: palette.textPrimary),
                  const SizedBox(width: 5),
                  Text('刷新', style: TextStyle(fontSize: 12.5, color: palette.textPrimary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
