import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/ai_chat_service.dart';
import '../services/tts_service.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

/// 兼容旧调用；现仅保留表达建议。
enum SuggestionTab { express, pronunciation }

Future<void> showSuggestionSheet(
  BuildContext context, {
  required String text,
  SuggestionTab initialTab = SuggestionTab.express,
  SuggestionFeedback? cached,
  ValueChanged<SuggestionFeedback>? onLoaded,
}) async {
  final cleaned = text.trim();
  if (cleaned.isEmpty) return;

  FocusManager.instance.primaryFocus?.unfocus();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    enableDrag: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final height = MediaQuery.sizeOf(ctx).height * 0.72;
      return SizedBox(
        height: height,
        child: _SuggestionSheetBody(
          text: cleaned,
          cached: cached,
          onLoaded: onLoaded,
        ),
      );
    },
  );
  // 关弹层时点击穿透可能重新聚焦输入框，延后卸掉
  FocusManager.instance.primaryFocus?.unfocus();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    FocusManager.instance.primaryFocus?.unfocus();
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      FocusManager.instance.primaryFocus?.unfocus();
    });
  });
}

class _SuggestionSheetBody extends StatefulWidget {
  const _SuggestionSheetBody({
    required this.text,
    this.cached,
    this.onLoaded,
  });

  final String text;
  final SuggestionFeedback? cached;
  final ValueChanged<SuggestionFeedback>? onLoaded;

  @override
  State<_SuggestionSheetBody> createState() => _SuggestionSheetBodyState();
}

class _SuggestionSheetBodyState extends State<_SuggestionSheetBody> {
  static const _teal = Color(0xFF4EBEB2);

  final _ai = AiChatService();
  var _styleNatural = true;
  var _loading = true;
  String? _error;
  SuggestionFeedback? _data;

  @override
  void initState() {
    super.initState();
    _data = widget.cached;
    _loading = _data == null;
    _load();
  }

  Future<void> _load() async {
    if (_data != null) {
      setState(() {
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _ai.suggest(widget.text);
      widget.onLoaded?.call(result);
      if (!mounted) return;
      setState(() {
        _data = result;
        _loading = false;
      });
    } on AiChatException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '获取建议失败，请稍后重试';
        _loading = false;
      });
    }
  }

  SuggestStyle? get _activeStyle {
    final data = _data;
    if (data == null) return null;
    return _styleNatural ? data.natural : data.formal;
  }

  Future<void> _speak(String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    try {
      await TtsService.instance.speak(cleaned);
    } on TtsException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {}
  }

  Future<void> _copy(String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: cleaned));
    if (!mounted) return;
    AppToast.show(context, '已复制');
  }

  @override
  Widget build(BuildContext context) {
    final style = _activeStyle;
    final playText = style?.en ?? widget.text;

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: const Color(0xFFE5EAF2),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '建议',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            children: [
              const Text(
                '您的表达',
                style: TextStyle(
                  color: _teal,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _data?.originalEn ?? widget.text,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              if (_data != null && _data!.zh.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '中文翻译：${_data!.zh}',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (_data != null && _data!.nativeComment.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '母语者评价：${_data!.nativeComment}',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              const Row(
                children: [
                  Icon(Icons.circle, size: 8, color: _teal),
                  SizedBox(width: 8),
                  Text(
                    '其它说法',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loading) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Column(
                      children: [
                        CircularProgressIndicator(strokeWidth: 2),
                        SizedBox(height: 12),
                        Text(
                          '正在分析表达…',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else if (_error != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFF07A9F)),
                      ),
                      TextButton(onPressed: _load, child: const Text('重试')),
                    ],
                  ),
                ),
              ] else if (style != null) ...[
                _StyleSwitch(
                  natural: _styleNatural,
                  onChanged: (v) => setState(() => _styleNatural = v),
                ),
                const SizedBox(height: 12),
                Text(
                  style.en,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _roundIcon(
                      icon: Icons.volume_up_rounded,
                      onTap: () => _speak(style.en),
                    ),
                    const SizedBox(width: 10),
                    _roundIcon(
                      icon: Icons.copy_rounded,
                      onTap: () => _copy(style.en),
                    ),
                  ],
                ),
                if (style.zh.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '中文翻译：${style.zh}',
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (style.analysis.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text(
                    '分析',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < style.analysis.length; i++) ...[
                    Text(
                      '${i + 1}. ${style.analysis[i]}',
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => _speak(playText),
                    child: const Center(
                      child: Text(
                        '播放此说法',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _roundIcon({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0xFFE8F8F6),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: _teal),
        ),
      ),
    );
  }
}

class _StyleSwitch extends StatelessWidget {
  const _StyleSwitch({
    required this.natural,
    required this.onChanged,
  });

  final bool natural;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F3F8),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          Expanded(
            child: _chip(
              label: '更自然',
              selected: natural,
              onTap: () => onChanged(true),
            ),
          ),
          Expanded(
            child: _chip(
              label: '更正式',
              selected: !natural,
              onTap: () => onChanged(false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: selected ? const Color(0xFF4EBEB2) : AppTheme.ink,
            ),
          ),
        ),
      ),
    );
  }
}
