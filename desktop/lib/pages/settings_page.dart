import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/liquid_glass.dart';

class SettingsPage extends StatelessWidget {
  final GlassPalette palette;
  final bool busy;
  final bool hasApi;
  final TextEditingController deviceName;
  final TextEditingController proxy;
  final TextEditingController noProxy;
  final bool proxyEnabled;
  final bool autoConnect;
  final bool startAtLogin;
  final bool preventSleep;
  final VoidCallback onMarkEditing;
  final ValueChanged<bool> onProxyEnabledChanged;
  final ValueChanged<bool> onAutoConnectChanged;
  final ValueChanged<bool> onStartAtLoginChanged;
  final ValueChanged<bool> onPreventSleepChanged;
  final Future<void> Function() onSave;
  final Future<void> Function() onLogoutAll;

  const SettingsPage({
    super.key,
    required this.palette,
    required this.busy,
    required this.hasApi,
    required this.deviceName,
    required this.proxy,
    required this.noProxy,
    required this.proxyEnabled,
    required this.autoConnect,
    required this.startAtLogin,
    required this.preventSleep,
    required this.onMarkEditing,
    required this.onProxyEnabledChanged,
    required this.onAutoConnectChanged,
    required this.onStartAtLoginChanged,
    required this.onPreventSleepChanged,
    required this.onSave,
    required this.onLogoutAll,
  });

  Widget _switchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
    Key? switchKey,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: palette.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          CupertinoSwitch(
            key: switchKey,
            value: value,
            activeTrackColor: palette.accent,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        GlassSectionHeader(title: '设备与启动', palette: palette),
        LiquidGlassCard(
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('device-name'),
                controller: deviceName,
                onChanged: (_) => onMarkEditing(),
                decoration: const InputDecoration(labelText: '设备名称'),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: palette.divider),
              _switchRow(
                title: '启动后自动连接远程服务',
                value: autoConnect,
                onChanged: busy ? null : onAutoConnectChanged,
              ),
              Divider(height: 1, color: palette.divider),
              _switchRow(
                title: '登录系统后启动',
                value: startAtLogin,
                onChanged: busy ? null : onStartAtLoginChanged,
              ),
              Divider(height: 1, color: palette.divider),
              _switchRow(
                title: '连接期间阻止系统睡眠',
                value: preventSleep,
                onChanged: busy ? null : onPreventSleepChanged,
              ),
            ],
          ),
        ),
        GlassSectionHeader(title: '网络与代理', palette: palette),
        LiquidGlassCard(
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _switchRow(
                switchKey: const Key('proxy-enabled'),
                title: '启用网络代理',
                subtitle: proxyEnabled
                    ? '已开启代理：留空代理地址时自动读取 HTTP_PROXY / HTTPS_PROXY'
                    : '已显式关闭代理：所有远程请求将直连，忽略系统与环境变量代理',
                value: proxyEnabled,
                onChanged: busy ? null : onProxyEnabledChanged,
              ),
              const SizedBox(height: 12),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: proxyEnabled ? 1.0 : 0.45,
                child: Column(
                  children: [
                    TextField(
                      key: const Key('proxy-url'),
                      controller: proxy,
                      enabled: proxyEnabled && !busy,
                      onChanged: (_) => onMarkEditing(),
                      decoration: const InputDecoration(
                        labelText: '代理地址',
                        hintText: 'http://127.0.0.1:7890 或 socks5://127.0.0.1:7891',
                        helperText: '留空时读取 HTTP_PROXY、HTTPS_PROXY 等环境变量',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('no-proxy'),
                      controller: noProxy,
                      enabled: proxyEnabled && !busy,
                      onChanged: (_) => onMarkEditing(),
                      decoration: const InputDecoration(
                        labelText: '无需代理的地址',
                        hintText: 'localhost,127.0.0.1,::1',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              key: const Key('save-settings'),
              onPressed: busy || !hasApi ? null : onSave,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('保存设置 (⌘S)'),
            ),
            OutlinedButton.icon(
              onPressed: busy || !hasApi ? null : onLogoutAll,
              style: OutlinedButton.styleFrom(foregroundColor: palette.danger),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('退出全部账号'),
            ),
          ],
        ),
      ],
    );
  }
}
