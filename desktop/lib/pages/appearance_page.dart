import 'package:flutter/material.dart';
import '../theme/liquid_glass.dart';

class AppearancePage extends StatelessWidget {
  final GlassPalette palette;
  final ThemeMode themeMode;
  final int accentIndex;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<int> onAccentChanged;

  const AppearancePage({
    super.key,
    required this.palette,
    required this.themeMode,
    required this.accentIndex,
    required this.onThemeModeChanged,
    required this.onAccentChanged,
  });

  Widget _modePreview(String label, ThemeMode mode, bool lightPreview, bool darkPreview) {
    final selected = themeMode == mode;
    return GestureDetector(
      onTap: () => onThemeModeChanged(mode),
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 82,
            height: 54,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? palette.accent : palette.divider,
                width: selected ? 2.5 : 1,
              ),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  lightPreview ? const Color(0xFFF5F6FA) : const Color(0xFF1F2026),
                  darkPreview ? const Color(0xFF1B1C22) : const Color(0xFFE6E9F2),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    CircleAvatar(radius: 2.5, backgroundColor: Color(0xFFFF5F57)),
                    SizedBox(width: 3),
                    CircleAvatar(radius: 2.5, backgroundColor: Color(0xFFFEBC2E)),
                    SizedBox(width: 3),
                    CircleAvatar(radius: 2.5, backgroundColor: Color(0xFF28C840)),
                  ],
                ),
                const Spacer(),
                Container(
                  height: 16,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const shortcuts = [
      ('⌘ 1 ~ 4', '切换侧边栏页面'),
      ('⌘ N', '添加自定义服务端'),
      ('⌘ R', '立即刷新状态与调用历史'),
      ('⌘ S', '保存连接与代理设置'),
      ('⌘ ,', '打开连接与代理设置'),
      ('⌘ F', '聚焦搜索栏'),
      ('⌘ E', '导出诊断文件'),
      ('⌘ W', '关闭窗口并从 Dock 隐藏（后台保活）'),
      ('⌘ Q', '完全退出 Desktop Commander'),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        GlassSectionHeader(title: '外观与液态玻璃', palette: palette),
        LiquidGlassCard(
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('外观', style: TextStyle(fontSize: 14, color: palette.textPrimary)),
                  const Spacer(),
                  _modePreview('浅色', ThemeMode.light, true, false),
                  const SizedBox(width: 14),
                  _modePreview('深色', ThemeMode.dark, false, true),
                  const SizedBox(width: 14),
                  _modePreview('自动', ThemeMode.system, true, true),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: palette.divider),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('主题颜色', style: TextStyle(fontSize: 14, color: palette.textPrimary)),
                  const Spacer(),
                  Wrap(
                    spacing: 10,
                    children: List.generate(kAccentOptions.length, (i) {
                      final opt = kAccentOptions[i];
                      final selected = i == accentIndex;
                      return Tooltip(
                        message: opt.label,
                        child: GestureDetector(
                          onTap: () => onAccentChanged(i),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: opt.isMulti
                                  ? const SweepGradient(colors: [
                                      Color(0xFF0A84FF),
                                      Color(0xFFBF5AF2),
                                      Color(0xFFFF375F),
                                      Color(0xFFFF9F0A),
                                      Color(0xFF30D158),
                                      Color(0xFF0A84FF),
                                    ])
                                  : null,
                              color: opt.isMulti ? null : opt.color,
                              border: Border.all(
                                color: selected ? palette.textPrimary : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ],
          ),
        ),
        GlassSectionHeader(title: 'macOS 快捷键', palette: palette),
        LiquidGlassCard(
          palette: palette,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Column(
            children: List.generate(shortcuts.length, (i) {
              final (keys, desc) = shortcuts[i];
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Text(desc, style: TextStyle(fontSize: 13.5, color: palette.textPrimary)),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: palette.innerCardBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: palette.divider),
                          ),
                          child: Text(
                            keys,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i < shortcuts.length - 1) Divider(height: 1, color: palette.divider),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }
}
