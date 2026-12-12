import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/liquid_glass.dart';

class ServersPage extends StatelessWidget {
  final GlassPalette palette;
  final Map<String, dynamic>? snapshot;
  final bool busy;
  final bool hasApi;
  final String searchQuery;
  final TextEditingController newServerName;
  final TextEditingController newServerUrl;
  final FocusNode newServerNameFocus;
  final Future<void> Function(String path) onAction;
  final Future<void> Function() onAddServer;
  final Future<void> Function(String id, bool enabled) onToggleServer;
  final Future<void> Function(String id) onRemoveServer;
  final void Function(String message) onCopied;

  const ServersPage({
    super.key,
    required this.palette,
    required this.snapshot,
    required this.busy,
    required this.hasApi,
    required this.searchQuery,
    required this.newServerName,
    required this.newServerUrl,
    required this.newServerNameFocus,
    required this.onAction,
    required this.onAddServer,
    required this.onToggleServer,
    required this.onRemoveServer,
    required this.onCopied,
  });

  @override
  Widget build(BuildContext context) {
    final status = snapshot?['status'] as Map<String, dynamic>?;
    final state = status?['state'] as String?;
    final online = state == 'online';
    const labels = {
      'online': '远程连接正常',
      'connecting': '正在连接',
      'authorizing': '等待设备授权',
      'reconnecting': '正在重新连接',
      'error': '连接发生错误',
      'stopped': '远程连接已停止',
    };
    const serverLabels = {
      'online': '已连接',
      'connecting': '连接中',
      'authorizing': '待授权',
      'reconnecting': '重连中',
      'error': '连接错误',
      'stopped': '已停止',
    };

    final allServers = (snapshot?['servers'] as List? ?? []).cast<Map<String, dynamic>>();
    final enabledServers = allServers.where((s) => s['enabled'] as bool? ?? true).toList();
    final allEnabledOnlineOrConnecting = allServers.isEmpty
        ? online
        : enabledServers.every((s) {
            final st = s['state'] as String? ?? 'stopped';
            return st == 'online' || st == 'connecting';
          });
    final q = searchQuery.trim().toLowerCase();
    final servers = q.isEmpty
        ? allServers
        : allServers.where((s) {
            final name = (s['name'] as String? ?? '').toLowerCase();
            final url = (s['url'] as String? ?? '').toLowerCase();
            return name.contains(q) || url.contains(q);
          }).toList();

    final settings = snapshot?['settings'] as Map<String, dynamic>?;
    final proxyEnabled = settings?['proxyEnabled'] as bool? ?? true;
    final proxyUrl = (settings?['proxy'] as String? ?? '').trim();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        LiquidGlassCard(
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: (online ? palette.online : palette.accent).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                      size: 24,
                      color: online ? palette.online : palette.accent,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          labels[state] ?? '正在读取状态',
                          key: const Key('connection-status'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SelectableText(
                          status?['detail'] as String? ?? '正在连接本机管理接口',
                          style: TextStyle(fontSize: 13, color: palette.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  LiquidCapsule(
                    palette: palette,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          proxyEnabled ? Icons.shield_outlined : Icons.bolt_rounded,
                          size: 14,
                          color: proxyEnabled ? palette.accent : palette.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          !proxyEnabled
                              ? '代理已关闭'
                              : (proxyUrl.isEmpty ? '系统代理' : '自定义代理'),
                          style: TextStyle(fontSize: 12, color: palette.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if ((status?['deviceId'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  '设备编号：${status!['deviceId']}',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    key: const Key('connect'),
                    onPressed: busy || !hasApi || allEnabledOnlineOrConnecting
                        ? null
                        : () => onAction('/connect'),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('连接全部'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('disconnect'),
                    onPressed: busy || !hasApi ? null : () => onAction('/disconnect'),
                    icon: const Icon(Icons.pause_rounded, size: 18),
                    label: const Text('停止全部'),
                  ),
                  TextButton.icon(
                    onPressed: busy || !hasApi ? null : () => onAction('/export'),
                    icon: const Icon(Icons.ios_share_rounded, size: 16),
                    label: const Text('导出诊断 (⌘E)'),
                  ),
                ],
              ),
            ],
          ),
        ),
        GlassSectionHeader(
          title: '服务端列表（并行连接 ${servers.where((s) => s['state'] == 'online').length}/${servers.length}）',
          palette: palette,
        ),
        if (snapshot != null)
          LiquidGlassCard(
            palette: palette,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (servers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        '没有匹配的服务端',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ),
                  ),
                ...servers.map((srv) {
                  final id = srv['id'] as String;
                  final srvState = srv['state'] as String? ?? 'stopped';
                  final srvOnline = srvState == 'online';
                  final enabled = srv['enabled'] as bool? ?? true;
                  final verifyUri = srv['verificationUri'] as String? ?? '';
                  final userCode = srv['userCode'] as String? ?? '';
                  final devId = srv['deviceId'] as String? ?? '';
                  final detail = srv['detail'] as String? ?? '';

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.innerCardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: srvOnline
                                    ? palette.online
                                    : (srvState == 'error' ? palette.danger : palette.textSecondary),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    srv['name'] as String? ?? id,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  SelectableText(
                                    srv['url'] as String? ?? '',
                                    style: TextStyle(fontSize: 12, color: palette.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: (srvOnline ? palette.online : palette.textSecondary)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                serverLabels[srvState] ?? srvState,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: srvOnline ? palette.online : palette.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            CupertinoSwitch(
                              value: enabled,
                              activeTrackColor: palette.accent,
                              onChanged: busy ? null : (v) => onToggleServer(id, v),
                            ),
                          ],
                        ),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SelectableText(
                            detail,
                            style: TextStyle(fontSize: 12.5, color: palette.textSecondary),
                          ),
                        ],
                        if (devId.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            '设备编号：$devId',
                            style: TextStyle(fontSize: 12, color: palette.textSecondary),
                          ),
                        ],
                        if (verifyUri.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: palette.accent.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '请在浏览器确认验证码：$userCode',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  verifyUri,
                                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                                ),
                                const SizedBox(height: 4),
                                TextButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: verifyUri));
                                    onCopied('已复制授权链接');
                                  },
                                  icon: const Icon(Icons.copy_rounded, size: 15),
                                  label: const Text('复制授权链接'),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (enabled && !srvOnline)
                              OutlinedButton(
                                onPressed: busy ? null : () => onAction('/servers/$id/connect'),
                                child: const Text('连接'),
                              ),
                            if (srvState != 'stopped')
                              OutlinedButton(
                                onPressed: busy ? null : () => onAction('/servers/$id/disconnect'),
                                child: const Text('断开'),
                              ),
                            TextButton(
                              onPressed: busy ? null : () => onAction('/servers/$id/logout'),
                              child: const Text('退出账号'),
                            ),
                            if (id != 'official')
                              TextButton(
                                onPressed: busy ? null : () => onRemoveServer(id),
                                style: TextButton.styleFrom(foregroundColor: palette.danger),
                                child: const Text('删除'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        GlassSectionHeader(title: '添加自定义服务端 (⌘N)', palette: palette),
        LiquidGlassCard(
          palette: palette,
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('new-server-name'),
                  focusNode: newServerNameFocus,
                  controller: newServerName,
                  decoration: const InputDecoration(
                    labelText: '名称',
                    hintText: '例如：jdcloud 自建',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 4,
                child: TextField(
                  key: const Key('new-server-url'),
                  controller: newServerUrl,
                  onSubmitted: (_) {
                    if (!busy) onAddServer();
                  },
                  decoration: const InputDecoration(
                    labelText: '服务端 HTTPS 地址',
                    hintText: 'https://dc.kongjianguan.com/s/...',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('add-server'),
                onPressed: busy ? null : onAddServer,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
