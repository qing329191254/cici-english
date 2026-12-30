import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config/app_info.dart';
import 'models/user_session.dart';
import 'pages/home_shell.dart';
import 'pages/login_page.dart';
import 'services/account_local_state.dart';
import 'services/app_update_service.dart';
import 'services/auth_service.dart';
import 'services/favorite_words_service.dart';
import 'services/game_socket_service.dart';
import 'services/game_sound_settings.dart';
import 'services/points_mall_service.dart';
import 'services/practice_voice_settings.dart';
import 'services/presence_service.dart';
import 'services/session_guard.dart';
import 'services/study_progress_service.dart';
import 'theme/app_theme.dart';
import 'widgets/app_toast.dart';
import 'widgets/app_update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppInfo.ensureLoaded();
  // 让页面背景延伸到状态栏后面（别的 App 常见的沉浸式顶栏）
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarDividerColor: Colors.transparent,
  ));
  runApp(const CiciEnglishApp());
}

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class CiciEnglishApp extends StatelessWidget {
  const CiciEnglishApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: MaterialApp(
        title: 'Cici',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [
          Locale('zh', 'CN'),
          Locale('zh'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        navigatorKey: appNavigatorKey,
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _auth = AuthService();
  UserSession? _session;
  bool _booting = true;

  @override
  void initState() {
    super.initState();
    SessionGuard.kickMessage.addListener(_onSessionKicked);
    _restore();
  }

  @override
  void dispose() {
    SessionGuard.kickMessage.removeListener(_onSessionKicked);
    super.dispose();
  }

  void _resetAccountScopedCaches() {
    leaveAccountLocalState();
  }

  Future<void> _disconnectGameSocket() async {
    try {
      await GameSocketService.instance.disconnect();
    } catch (_) {}
  }

  void _onSessionKicked() {
    final message = SessionGuard.kickMessage.value;
    if (message == null || message.isEmpty) return;
    if (!mounted) return;
    _resetAccountScopedCaches();
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(_disconnectGameSocket());
    setState(() => _session = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = appNavigatorKey.currentContext ?? context;
      if (!ctx.mounted) return;
      AppToast.show(ctx, message, duration: const Duration(milliseconds: 2400));
      SessionGuard.clearKickMessage();
    });
  }

  Future<void> _restore() async {
    // 只读本地，尽快出登录页 / 首页；网络刷新放到后台。
    final session = await _auth.restoreSession();
    await PracticeVoiceSettings.instance.ensureLoaded();
    if (!mounted) return;
    if (session != null) enterAccountLocalState(session);
    setState(() {
      _session = session;
      _booting = false;
    });
    unawaited(_warmAfterBoot(session));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkAppUpdate());
    });
  }

  Future<void> _checkAppUpdate() async {
    final ctx = appNavigatorKey.currentContext ?? context;
    if (!ctx.mounted) return;
    await AppUpdateService.instance.checkAndPrompt((info) async {
      final dialogCtx = appNavigatorKey.currentContext ?? context;
      if (!dialogCtx.mounted) return;
      await showAppUpdateDialog(dialogCtx, info);
    });
  }

  Future<void> _warmAfterBoot(UserSession? session) async {
    unawaited(StudyProgressService.instance.ensureReady());
    unawaited(GameSoundSettings.instance.ensureLoaded());

    if (session == null) return;

    PointsMallService.instance.syncBalanceFromServer(session.points);

    final refreshed = await _auth.refreshSession(session);
    if (!mounted) return;
    if (refreshed == null) {
      // 401：SessionGuard 会踢回登录；这里兜底清 UI。
      _resetAccountScopedCaches();
      unawaited(_disconnectGameSocket());
      setState(() => _session = null);
      return;
    }

    PointsMallService.instance.syncBalanceFromServer(refreshed.points);
    setState(() => _session = refreshed);

    // 冷启动不要立刻预拉商城礼品图：用户马上进「去兑换」时会和转场抢主线程。
    // 礼品改由积分商城页打开后再拉。
    unawaited(FavoriteWordsService.instance.ensureLoaded(force: true));
  }

  Future<void> _onLoggedIn(UserSession session) async {
    enterAccountLocalState(session);
    PointsMallService.instance.syncBalanceFromServer(session.points);
    // 和冷启动一致：首页用不到的数据不挡着进首页；礼品等打开积分商城再拉。
    unawaited(FavoriteWordsService.instance.ensureLoaded(force: true));
    setState(() => _session = session);
  }

  Future<void> _onLogout() async {
    if (!mounted) return;
    // 先退栈让房间页 dispose 发 room.leave，再断 WS，避免旧连接挂在服务器上
    Navigator.of(context).popUntil((route) => route.isFirst);
    // 清 token 前主动报离线，否则同机切号会短暂显示旧号仍在线
    await PresenceService.instance.markOfflineAndStop();
    await _disconnectGameSocket();
    await _auth.logout();
    _resetAccountScopedCaches();
    if (!mounted) return;
    setState(() => _session = null);
  }

  void _onSessionChanged(UserSession session) {
    PointsMallService.instance.syncBalanceFromServer(session.points);
    setState(() => _session = session);
  }

  @override
  Widget build(BuildContext context) {
    if (_booting) {
      return Scaffold(
        body: CartoonBackground(
          child: const Center(
            child: CircularProgressIndicator(color: AppTheme.primary),
          ),
        ),
      );
    }

    final session = _session;
    if (session == null) {
      return LoginPage(onLoggedIn: _onLoggedIn);
    }
    return HomeShell(
      session: session,
      onLogout: _onLogout,
      onSessionChanged: _onSessionChanged,
    );
  }
}
