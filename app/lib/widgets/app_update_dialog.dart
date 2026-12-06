import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: !info.isForced,
    builder: (ctx) => _AppUpdateDialog(info: info),
  );
}

class _AppUpdateDialog extends StatelessWidget {
  const _AppUpdateDialog({required this.info});

  final AppUpdateInfo info;

  String get _actionLabel {
    if (info.platform == 'ios') return '前往 TestFlight 更新';
    return '下载更新';
  }

  Future<void> _open(BuildContext context) async {
    final ok = await AppUpdateService.instance.openDownload(info.downloadUrl);
    if (!context.mounted) return;
    if (!ok) {
      AppToast.show(context, '无法打开更新链接，请稍后重试');
      return;
    }
    // 强制更新保持弹窗；可选更新打开链接后关闭。
    if (!info.isForced) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _skip(BuildContext context) async {
    await AppUpdateService.instance.skipOptional(info.latestVersion);
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final changelog = info.changelog.trim().isEmpty
        ? '建议更新到最新版本以获得更好体验。'
        : info.changelog.trim();

    return PopScope(
      canPop: !info.isForced,
      child: Dialog(
        backgroundColor: Colors.white,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 36),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                info.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                info.platform == 'ios'
                    ? '最新构建 ${info.latestVersion}'
                    : '最新版本 ${info.latestVersion}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: Text(
                    changelog,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.ink,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
              if (info.platform == 'ios') ...[
                const SizedBox(height: 10),
                const Text(
                  '请在 TestFlight 中安装或更新公测版',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.muted,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              if (info.isForced)
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: () => _open(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(_actionLabel),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          onPressed: () => _skip(context),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.ink,
                            side: const BorderSide(
                              color: AppTheme.ink,
                              width: 1.2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Text('稍后再说'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: FilledButton(
                          onPressed: () => _open(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: Text(
                            info.platform == 'ios' ? '去更新' : '去下载',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
