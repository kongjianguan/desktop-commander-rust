import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../call_time.dart';
import '../theme/liquid_glass.dart';

class HistoryPage extends StatefulWidget {
  final GlassPalette palette;
  final List<Map<String, dynamic>> calls;
  final String searchQuery;
  final bool loading;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onClear;
  final void Function(String message) onCopied;

  const HistoryPage({
    super.key,
    required this.palette,
    required this.calls,
    required this.searchQuery,
    required this.loading,
    required this.onRefresh,
    required this.onClear,
    required this.onCopied,
  });

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String _statusFilter = 'all'; // all | success | error
  int _selectedIndex = 0;

  String _prettyArgs(dynamic args) {
    if (args == null) return '{}';
    if (args is String) return args;
    try {
      return const JsonEncoder.withIndent('  ').convert(args);
    } catch (_) {
      return '$args';
    }
  }

  String _compactArgs(dynamic args) {
    if (args == null) return '';
    if (args is String) return args.replaceAll('\n', ' ');
    try {
      return jsonEncode(args);
    } catch (_) {
      return '$args';
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final q = widget.searchQuery.trim().toLowerCase();
    final filtered = widget.calls.where((c) {
      final ok = c['success'] == true;
      if (_statusFilter == 'success' && !ok) return false;
      if (_statusFilter == 'error' && ok) return false;
      if (q.isEmpty) return true;
      final name = (c['toolName'] as String? ?? '').toLowerCase();
      final argsText = _compactArgs(c['args']).toLowerCase();
      final outputText = (c['output'] as String? ?? '').toLowerCase();
      return name.contains(q) || argsText.contains(q) || outputText.contains(q);
    }).toList();

    final idx = filtered.isEmpty ? -1 : _selectedIndex.clamp(0, filtered.length - 1);
    final selected = idx >= 0 ? filtered[idx] : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _filterPill('全部 (${widget.calls.length})', 'all', p),
              const SizedBox(width: 8),
              _filterPill('成功', 'success', p),
              const SizedBox(width: 8),
              _filterPill('失败', 'error', p),
              const Spacer(),
              if (widget.loading)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              TextButton.icon(
                onPressed: widget.loading ? null : widget.onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('刷新'),
              ),
              TextButton.icon(
                onPressed: widget.calls.isEmpty || widget.loading ? null : widget.onClear,
                style: TextButton.styleFrom(foregroundColor: p.danger),
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? LiquidGlassCard(
                    palette: p,
                    margin: EdgeInsets.zero,
                    child: Center(
                      child: Text(
                        widget.calls.isEmpty ? '暂无工具调用记录' : '没有符合条件的调用记录',
                        style: TextStyle(color: p.textSecondary),
                      ),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 5,
                        child: LiquidGlassCard(
                          palette: p,
                          padding: const EdgeInsets.all(8),
                          margin: EdgeInsets.zero,
                          child: ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => Divider(height: 1, color: p.divider),
                            itemBuilder: (_, i) {
                              final item = filtered[i];
                              final ok = item['success'] == true;
                              final isSel = i == idx;
                              final compact = _compactArgs(item['args']);
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setState(() => _selectedIndex = i),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: isSel ? p.accent.withValues(alpha: 0.16) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        ok ? Icons.check_circle_rounded : Icons.error_rounded,
                                        size: 16,
                                        color: ok ? p.online : p.danger,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item['toolName'] as String? ?? 'unknown',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              compact.isNotEmpty
                                                  ? compact
                                                  : formatCallTime(item['timestamp']?.toString() ?? ''),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${item['durationMs'] ?? 0} ms',
                                        style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 6,
                        child: LiquidGlassCard(
                          palette: p,
                          margin: EdgeInsets.zero,
                          child: selected == null
                              ? const SizedBox.shrink()
                              : _detailPane(selected, p),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterPill(String label, String value, GlassPalette p) {
    final active = _statusFilter == value;
    return LiquidCapsule(
      palette: p,
      fillColor: active ? p.accent : p.capsuleBg,
      onTap: () => setState(() {
        _statusFilter = value;
        _selectedIndex = 0;
      }),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: active ? Colors.white : p.textPrimary,
        ),
      ),
    );
  }

  Widget _detailPane(Map<String, dynamic> call, GlassPalette p) {
    final ok = call['success'] == true;
    final argsText = _prettyArgs(call['args']);
    final outputText = (call['output'] as String? ?? '').isNotEmpty
        ? call['output'] as String
        : (call['error'] as String? ?? '（早期记录未保存输出详情）');

    return ListView(
      children: [
        Row(
          children: [
            Icon(
              ok ? Icons.check_circle_rounded : Icons.error_rounded,
              size: 18,
              color: ok ? p.online : p.danger,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectableText(
                call['toolName'] as String? ?? '',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ),
            Text(
              '${call['durationMs'] ?? 0} ms',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SelectableText(
          '时间：${formatCallTime(call['timestamp']?.toString() ?? '')}'
          '${call['id'] != null ? '  ·  ID: ${call['id']}' : ''}',
          style: TextStyle(fontSize: 12, color: p.textSecondary),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text('请求参数', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textSecondary)),
            const Spacer(),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: argsText));
                widget.onCopied('已复制请求参数');
              },
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text('复制'),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.innerCardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.divider),
          ),
          child: SelectableText(
            argsText,
            style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: p.textPrimary),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              ok ? '返回内容' : '错误信息',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: ok ? p.textSecondary : p.danger,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: outputText));
                widget.onCopied('已复制输出内容');
              },
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text('复制'),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.innerCardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: ok ? p.divider : p.danger.withValues(alpha: 0.4)),
          ),
          child: SelectableText(
            outputText,
            style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: p.textPrimary),
          ),
        ),
      ],
    );
  }
}
