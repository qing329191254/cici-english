import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cici_english_app/config/api_config.dart';
import 'package:http/http.dart' as http;
import 'package:cici_english_app/main.dart';
import 'package:cici_english_app/services/favorite_words_service.dart';
import 'package:cici_english_app/services/game_socket_service.dart';
import 'package:cici_english_app/services/points_mall_service.dart';
import 'package:cici_english_app/services/practice_voice_settings.dart';
import 'package:cici_english_app/services/speak_pass_score.dart';
import 'package:cici_english_app/services/presence_service.dart';
import 'package:cici_english_app/services/study_catalog_cache.dart';
import 'package:cici_english_app/services/study_catalog_service.dart';
import 'package:cici_english_app/services/teacher_groups_api_service.dart';
import 'package:cici_english_app/services/teacher_homework_service.dart';
import 'package:cici_english_app/services/user_directory_service.dart';
import 'package:cici_english_app/pages/study/word_set_hub_page.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

const studentUser = '1001';
const teacherUser = '2001';
const demoPassword = '123456';

const seedHomeworkTitle = 'Unit 2 词汇巩固';
const seedHomeworkTitle2 = '周末趣味词汇';
const seedBookTitle = '鲁科版七上';
const seedNceTitle = '新概念英语 1';
const seedTeacherWordSet = '日常口语小词本';
const seedGiftTitle = '文具套装';
const studentNickname = '测试学生';
const teacherNickname = '测试老师';
const seedDemoPoints = 530;
const seedLedgerReward = '新用户奖励';
const seedLedgerPractice = '完成单元练习';
const seedLedgerRedeem = '兑换小礼品';
const legalAgreementSnippet = '使用本应用即表示你已阅读并同意本协议';
const legalPrivacySnippet = '我们重视个人信息保护';

class UiE2eBinding extends LiveTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;

  static UiE2eBinding ensureInitialized() {
    if (_instance == null) {
      UiE2eBinding();
    }
    return _instance!;
  }

  static UiE2eBinding? _instance;

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
  }
}

Directory? _pluginStorageRoot;

/// 应用存储必须落在本次测试专属目录下。
/// 若直接返回系统临时目录根，清缓存会删掉 Flutter 测试进程自己的
/// `flutter_test_listener`，用例断言已通过，整条命令仍以失败退出。
Directory _pluginStorageRootDir() {
  final current = _pluginStorageRoot;
  if (current != null && current.existsSync()) return current;
  final created = Directory.systemTemp.createTempSync('ui_test_storage.');
  _pluginStorageRoot = created;
  return created;
}

String _pluginStoragePath(String name) {
  final dir = Directory(
    '${_pluginStorageRootDir().path}${Platform.pathSeparator}$name',
  );
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir.path;
}

Future<dynamic> _pathProviderResult(MethodCall call) async {
  switch (call.method) {
    case 'getTemporaryDirectory':
      return _pluginStoragePath('temporary');
    case 'getApplicationCacheDirectory':
      return _pluginStoragePath('cache');
    case 'getApplicationSupportDirectory':
      return _pluginStoragePath('support');
    case 'getApplicationDocumentsDirectory':
      return _pluginStoragePath('documents');
    case 'getLibraryDirectory':
      return _pluginStoragePath('library');
    case 'getDownloadsDirectory':
      return _pluginStoragePath('downloads');
    case 'getStorageDirectory':
      return _pluginStoragePath('external');
    case 'getExternalCacheDirectories':
    case 'getExternalStorageDirectories':
      return <String>[_pluginStoragePath('external')];
    default:
      return _pluginStoragePath('other');
  }
}

Future<dynamic> _pluginOk(MethodCall call) async {
  switch (call.method) {
    case 'create':
    case 'createPlayer':
      return 'ui-e2e-player';
    case 'hasPermission':
    case 'checkPermissionStatus':
    case 'requestPermissions':
      return 1;
    case 'isRecording':
      return false;
    default:
      return null;
  }
}

void mockDesktopPlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method.startsWith('HapticFeedback')) return null;
    return null;
  });
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    _pathProviderResult,
  );
  for (final name in [
    'xyz.luan/audioplayers',
    'xyz.luan/audioplayers.global',
    'com.llfbandit.record/messages',
    'flutter.baseflow.com/permissions/methods',
    'plugins.flutter.io/url_launcher',
    'plugins.flutter.io/image_picker',
    'gal',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
      if (name == 'xyz.luan/audioplayers' && call.method == 'create') {
        final args = call.arguments;
        if (args is Map && args['playerId'] is String) {
          messenger.setMockMessageHandler(
            'xyz.luan/audioplayers/events/${args['playerId']}',
            (message) async =>
                const StandardMethodCodec().encodeSuccessEnvelope(null),
          );
        }
      }
      return _pluginOk(call);
    });
  }
  for (final name in [
    'xyz.luan/audioplayers.global/events',
    'xyz.luan/audioplayers/events/ui-e2e-player',
    'com.llfbandit.record/events',
  ]) {
    messenger.setMockMessageHandler(name, (message) async {
      return const StandardMethodCodec().encodeSuccessEnvelope(null);
    });
  }
}

class _FakeWebViewPlatform extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    return _FakeWebViewController(params);
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) {
    return _FakeWebViewWidget(params);
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) {
    return _FakeNavigationDelegate(params);
  }
}

class _FakeWebViewController extends PlatformWebViewController {
  _FakeWebViewController(super.params) : super.implementation();

  final document = ValueNotifier<String?>(null);
  _FakeNavigationDelegate? _delegate;

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    _delegate = handler as _FakeNavigationDelegate;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    document.value = null;
    final url = params.uri.toString();
    _delegate?.onPageStarted?.call(url);
    _delegate?.onProgress?.call(15);
    try {
      final response = await http.get(params.uri).timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _delegate?.onWebResourceError?.call(
          WebResourceError(
            errorCode: response.statusCode,
            description: 'HTTP ${response.statusCode}',
            isForMainFrame: true,
            url: url,
          ),
        );
        return;
      }
      final text = htmlToPlainText(response.body);
      if (text.trim().isEmpty) {
        _delegate?.onWebResourceError?.call(
          WebResourceError(
            errorCode: response.statusCode,
            description: '协议页正文为空',
            isForMainFrame: true,
            url: url,
          ),
        );
        return;
      }
      document.value = text;
      _delegate?.onProgress?.call(100);
      _delegate?.onPageFinished?.call(url);
    } catch (error) {
      _delegate?.onWebResourceError?.call(
        WebResourceError(
          errorCode: -1,
          description: '$error',
          isForMainFrame: true,
          url: url,
        ),
      );
    }
  }
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();

  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  ProgressCallback? onProgress;
  WebResourceErrorCallback? onWebResourceError;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {
    this.onPageStarted = onPageStarted;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {
    this.onPageFinished = onPageFinished;
  }

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {
    this.onProgress = onProgress;
  }

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {
    this.onWebResourceError = onWebResourceError;
  }

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}

  @override
  Future<void> setOnHttpAuthRequest(
    HttpAuthRequestCallback onHttpAuthRequest,
  ) async {}

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {}
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) {
    final controller = params.controller;
    if (controller is! _FakeWebViewController) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<String?>(
      valueListenable: controller.document,
      builder: (context, text, _) {
        if (text == null || text.trim().isEmpty) {
          return const SizedBox.shrink();
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Text(text),
        );
      },
    );
  }
}

String htmlToPlainText(String html) {
  var text = html.replaceAll(
    RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(
    RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'</(p|h1|h2|li|div|article)>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"');
  return text.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n{2,}'), '\n').trim();
}

void ensureUiTestBinding() {
  UiE2eBinding.ensureInitialized();
  mockDesktopPlugins();
  WebViewPlatform.instance = _FakeWebViewPlatform();
}

String visibleTexts() {
  return find.byType(Text).evaluate().map((e) {
    final widget = e.widget;
    return widget is Text
        ? (widget.data ?? widget.textSpan?.toPlainText() ?? '')
        : '';
  }).where((t) => t.trim().isNotEmpty).take(80).join(' | ');
}

void drainPluginExceptions(WidgetTester tester) {
  final error = tester.takeException();
  if (error == null) return;
  throw error;
}

void assertUsingLocalApi() {
  final host = Uri.parse(ApiConfig.baseUrl).host;
  const allowed = {'127.0.0.1', 'localhost', '10.0.2.2'};
  if (!allowed.contains(host)) {
    fail(
      'UI 测试只能打本地 API，当前是 ${ApiConfig.baseUrl}。'
      '请用 --dart-define=API_BASE_URL=http://127.0.0.1:8000，'
      '禁止登录生产账号，避免挤掉在线用户。',
    );
  }
}

Future<void> resetLocalSession() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
}

Future<void> configurePhoneSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
  });
  addTearDown(() async {
    await GameSocketService.instance.disconnect();
    PresenceService.instance.stop();
  });
}

Future<void> pumpCycle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 120));
  drainPluginExceptions(tester);
}

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('超时未找到: $finder。当前可见文字: ${visibleTexts()}');
}

Future<void> pumpUntilAny(
  WidgetTester tester,
  List<Finder> finders, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    if (finders.any((finder) => finder.evaluate().isNotEmpty)) return;
  }
  final texts = find.byType(Text).evaluate().map((e) {
    final widget = e.widget;
    return widget is Text ? (widget.data ?? widget.textSpan?.toPlainText() ?? '') : '';
  }).where((t) => t.trim().isNotEmpty).take(40).join(' | ');
  fail('超时未找到任一目标: $finders。当前可见文字: $texts');
}

Future<void> pumpUntilHit(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    if (finder.hitTestable().evaluate().isNotEmpty) return;
  }
  fail('超时未点到: $finder。当前可见文字: ${visibleTexts()}');
}

/// 学习目录是后台写盘的，等它真正落到 [username] 的本机缓存里。
Future<void> pumpUntilCatalogCached(
  WidgetTester tester,
  String username, {
  String? homeworkTitle,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    final snapshot = await StudyCatalogCache.read(username);
    if (snapshot == null) continue;
    if (homeworkTitle == null ||
        (snapshot.homework ?? '').contains(homeworkTitle)) {
      return;
    }
  }
  fail('$username 的学习目录没有写进本机缓存${homeworkTitle == null ? '' : '（缺「$homeworkTitle」）'}');
}

Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    if (finder.evaluate().isEmpty) return;
  }
  fail('超时仍在: $finder');
}

Future<void> launchLoggedOutApp(WidgetTester tester) async {
  assertUsingLocalApi();
  await resetLocalSession();
  PracticeVoiceSettings.instance.resetForTest();
  SpeakPassScore.instance.resetForTest();
  StudyCatalogService.instance.resetLocalState();
  FavoriteWordsService.instance.resetLocalState();
  PointsMallService.instance.resetLocalState();
  TeacherHomeworkService.instance.resetLocalState();
  TeacherReviewService.instance.resetLocalState();
  UserDirectoryService.instance.resetLocalState();
  TeacherGroupsApiService.instance.resetLocalState();
  await configurePhoneSurface(tester);
  // 冷启动：先卸掉上一棵树，否则 AuthGate 状态会复用，启动检查不会再跑。
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pumpWidget(const CiciEnglishApp());
  drainPluginExceptions(tester);
  await pumpUntil(tester, find.text('开始学习'));
}

Future<void> agreeAndLogin(
  WidgetTester tester, {
  required String username,
  required String password,
}) async {
  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), username);
  await tester.enterText(fields.at(1), password);
  await tester.tap(find.byType(Checkbox));
  await tester.pump();
  await tester.tap(find.text('开始学习'));
  await tester.pump();
}

Future<void> loginAsStudent(WidgetTester tester) async {
  await loginAsStudentAccount(
    tester,
    username: studentUser,
    password: demoPassword,
  );
  await pumpUntil(tester, find.text('老师作业'));
  await pumpUntil(tester, find.text('课本 / 词库'));
}

Future<void> loginAsStudentAccount(
  WidgetTester tester, {
  required String username,
  required String password,
}) async {
  await launchLoggedOutApp(tester);
  await agreeAndLogin(tester, username: username, password: password);
  await pumpUntil(tester, find.text('学习'));
  await pumpUntil(tester, find.text('我的'));
  await pumpUntilGone(tester, find.text('加载中'));
}

Future<void> loginAsTeacher(WidgetTester tester) async {
  await launchLoggedOutApp(tester);
  await agreeAndLogin(tester, username: teacherUser, password: demoPassword);
  await pumpUntil(tester, find.text('作业'));
  await pumpUntil(tester, find.textContaining('进行中'));
  await pumpUntil(tester, find.text('布置'));
}

Finder currentScrollable() {
  final hit = find.byType(Scrollable).hitTestable();
  if (hit.evaluate().isNotEmpty) return hit.last;
  final all = find.byType(Scrollable);
  if (all.evaluate().isEmpty) {
    fail('当前页没有可滚动区域。当前可见文字: ${visibleTexts()}');
  }
  return all.last;
}

bool hasFinder(Finder finder) => finder.evaluate().isNotEmpty;

Future<void> tapLinkedText(WidgetTester tester, String label) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pump();
    final link = find.semantics.byLabel(label);
    final matches = link.evaluate();
    if (matches.isEmpty) {
      fail('找不到可点的「$label」。当前可见文字: ${visibleTexts()}');
    }
    if (matches.length != 1) {
      fail('「$label」有 ${matches.length} 处，无法确定要点哪一个。');
    }
    tester.semantics.tap(link);
    await tester.pump();
  } finally {
    handle.dispose();
  }
}

/// 名册里的名字；`find.text` 会连搜索框里输入的同名文字一起匹配。
Finder rosterName(String nickname) =>
    find.byWidgetPredicate((w) => w is Text && w.data == nickname);

/// 名册是懒加载列表，测试学生多了目标可能不在首屏；像老师一样先搜昵称。
Future<void> searchRoster(WidgetTester tester, String nickname) async {
  final field = find.widgetWithText(TextField, '搜索昵称 / 手机号');
  await pumpUntil(tester, field);
  await tester.enterText(field.first, nickname);
  await tester.pump(const Duration(milliseconds: 400));
  await pumpUntil(tester, rosterName(nickname));
}

Finder adjustPointsForStudent(WidgetTester tester, String nickname) {
  final names = rosterName(nickname);
  expect(names, findsWidgets, reason: '名册里找不到 $nickname');
  final nameY = tester.getCenter(names.first).dy;
  final buttons = find.byTooltip('发放积分');
  expect(buttons, findsWidgets, reason: '名册里没有发放积分按钮');
  var bestIndex = 0;
  var best = double.infinity;
  for (var i = 0; i < buttons.evaluate().length; i++) {
    final dy = (tester.getCenter(buttons.at(i)).dy - nameY).abs();
    if (dy < best) {
      best = dy;
      bestIndex = i;
    }
  }
  expect(best, lessThan(36), reason: '找不到 $nickname 这一行的发放积分按钮');
  return buttons.at(bestIndex);
}

Future<void> tapAdjustPointsForStudent(
  WidgetTester tester,
  String nickname,
) async {
  await pumpUntil(tester, rosterName(nickname));
  await scrollTo(tester, rosterName(nickname));
  final button = adjustPointsForStudent(tester, nickname);
  await tapVisible(tester, button);
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await pumpUntil(tester, finder);
  await scrollTo(tester, finder);
  final hit = finder.hitTestable();
  final target = hit.evaluate().isNotEmpty ? hit.first : finder.first;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
}

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder.first);
    await tester.pump();
    return;
  }
  for (var i = 0; i < 18 && finder.evaluate().isEmpty; i++) {
    await tester.drag(currentScrollable(), const Offset(0, -320));
    await tester.pump();
  }
  for (var i = 0; i < 18 && finder.evaluate().isEmpty; i++) {
    await tester.drag(currentScrollable(), const Offset(0, 320));
    await tester.pump();
  }
  if (finder.evaluate().isEmpty) {
    fail('滚动后仍未找到 $finder。当前可见文字: ${visibleTexts()}');
  }
  await tester.ensureVisible(finder.first);
  await tester.pump();
}

String visibleSeedHomework() {
  if (hasFinder(find.text(seedHomeworkTitle))) return seedHomeworkTitle;
  if (hasFinder(find.text(seedHomeworkTitle2))) return seedHomeworkTitle2;
  fail('首页没有种子作业。当前可见文字: ${visibleTexts()}');
}

Future<String> openSeedHomeworkHub(WidgetTester tester) async {
  const title = seedHomeworkTitle;
  final tile = find.byWidgetPredicate(
    (widget) => widget is Text && widget.data == title,
  );
  if (tile.hitTestable().evaluate().isEmpty) {
    final more = find.text('更多').hitTestable();
    expect(more, findsWidgets, reason: '首页没有「$title」，也没有「更多」可以进去找');
    await tapVisible(tester, more.first);
    await pumpUntil(tester, find.text('搜索词集名称'));
    await tester.enterText(find.byType(TextField).hitTestable().last, title);
    await tester.pump();
    await pumpUntilHit(tester, tile);
  }
  await tapVisible(tester, tile);
  await pumpUntilAny(tester, [
    find.text('开始作业'),
    find.text('内容预览'),
  ]);
  return title;
}

Future<void> finishCardsOnlyHomeworkFlow(WidgetTester tester) async {
  await tapVisible(tester, find.text('开始作业'));
  await pumpUntil(tester, find.widgetWithText(FilledButton, '开始学习'));
  await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
  for (var i = 0; i < 12; i++) {
    if (hasFinder(find.text('本轮学习完成'))) break;
    final known = find.text('认识').hitTestable();
    if (known.evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 300));
      continue;
    }
    await tester.tap(known.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  await pumpUntil(tester, find.text('本轮学习完成'));
  await tapVisible(tester, find.text('返回词集'));
  await pumpUntil(tester, find.text('开始作业'));
}

Future<void> dismissModal(WidgetTester tester) async {
  if (!await _tapModalCloseControl(tester)) {
    await _tapExposedBarrier(tester);
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<bool> _tapModalCloseControl(WidgetTester tester) async {
  for (final label in ['再想想', '取消', '关闭']) {
    final hit = find.text(label).hitTestable();
    if (hit.evaluate().isNotEmpty) {
      await tester.tap(hit.last);
      return true;
    }
  }
  final tooltip = find.byTooltip('关闭').hitTestable();
  if (tooltip.evaluate().isNotEmpty) {
    await tester.tap(tooltip.last);
    return true;
  }
  final icon = find.byIcon(Icons.close_rounded).hitTestable();
  if (icon.evaluate().isNotEmpty) {
    await tester.tap(icon.last);
    return true;
  }
  return false;
}

Future<void> _tapExposedBarrier(WidgetTester tester) async {
  final barriers = find.byWidgetPredicate(
    (widget) => widget is ModalBarrier && widget.dismissible,
  );
  if (barriers.evaluate().isEmpty) {
    fail('弹层没有可点的取消、关闭或遮罩。当前可见文字: ${visibleTexts()}');
  }
  final barrierRect = tester.getRect(barriers.last);
  final content = _topModalContentRect(tester);
  final spot = _exposedBarrierPoint(tester, barrierRect, content);
  if (spot == null) {
    fail('遮罩没有露在弹层外面的可点区域。当前可见文字: ${visibleTexts()}');
  }
  await tester.tapAt(spot);
}

Rect? _topModalContentRect(WidgetTester tester) {
  final dialogs = find.byType(Dialog);
  if (dialogs.evaluate().isNotEmpty) {
    return _dialogCardRect(tester, dialogs.last);
  }
  final sheets = find.byType(BottomSheet);
  if (sheets.evaluate().isNotEmpty) return tester.getRect(sheets.last);
  return null;
}

/// [Dialog] 自己的渲染盒铺满路由，真正的白卡片是里面更小的那块 [Material]。
Rect _dialogCardRect(WidgetTester tester, Finder dialog) {
  final outer = tester.getRect(dialog);
  final materials = find.descendant(
    of: dialog,
    matching: find.byType(Material),
  );
  Rect? card;
  final count = materials.evaluate().length;
  for (var i = 0; i < count; i++) {
    final rect = tester.getRect(materials.at(i));
    final smaller = rect.width < outer.width - 1 || rect.height < outer.height - 1;
    if (!smaller) continue;
    if (card == null || rect.width * rect.height > card.width * card.height) {
      card = rect;
    }
  }
  return card ?? outer;
}

Offset? _exposedBarrierPoint(
  WidgetTester tester,
  Rect barrier,
  Rect? content,
) {
  final candidates = <Offset>[
    if (content != null) ...[
      Offset(content.center.dx, (barrier.top + content.top) / 2),
      Offset((barrier.left + content.left) / 2, content.center.dy),
      Offset((content.right + barrier.right) / 2, content.center.dy),
      Offset(content.center.dx, (content.bottom + barrier.bottom) / 2),
    ],
  ];
  for (final point in candidates) {
    if (!_barrierContains(barrier, point)) continue;
    if (content != null && content.contains(point)) continue;
    if (_pointHitsDismissibleBarrier(tester, point)) return point;
  }
  return null;
}

bool _barrierContains(Rect barrier, Offset point) {
  return point.dx > barrier.left + 8 &&
      point.dx < barrier.right - 8 &&
      point.dy > barrier.top + 8 &&
      point.dy < barrier.bottom - 8;
}

bool _pointHitsDismissibleBarrier(WidgetTester tester, Offset global) {
  final result = HitTestResult();
  tester.binding.hitTestInView(result, global, tester.view.viewId);
  for (final entry in result.path) {
    final target = entry.target;
    if (target is! RenderObject) continue;
    final creator = target.debugCreator;
    final element = switch (creator) {
      DebugCreator(:final element) => element,
      Element() => creator,
      _ => null,
    };
    if (element == null) continue;
    if (_elementInDismissibleBarrier(element)) return true;
  }
  return false;
}

bool _elementInDismissibleBarrier(Element element) {
  if (_isDismissibleBarrier(element.widget)) return true;
  var found = false;
  element.visitAncestorElements((ancestor) {
    if (_isDismissibleBarrier(ancestor.widget)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

bool _isDismissibleBarrier(Widget widget) {
  if (widget is ModalBarrier && widget.dismissible) return true;
  if (widget is AnimatedModalBarrier && widget.dismissible) return true;
  return false;
}

Future<void> cancelOpenDialog(WidgetTester tester) async {
  await dismissModal(tester);
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tapVisible(tester, find.text(label).last);
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> openMineMenu(WidgetTester tester, String title) async {
  await openTab(tester, '我的');
  await scrollTo(tester, find.text(title));
  await tapVisible(tester, find.text(title));
  await pumpUntil(tester, find.text(title));
}

Future<void> goBack(WidgetTester tester) async {
  final candidates = <Finder>[
    find.byIcon(Icons.arrow_back_rounded),
    find.byIcon(Icons.arrow_back),
    find.byType(BackButton),
    find.byTooltip('Back'),
    find.byIcon(Icons.close_rounded),
  ];
  for (var attempt = 0; attempt < 20; attempt++) {
    for (final finder in candidates) {
      final hit = finder.hitTestable();
      if (hit.evaluate().isNotEmpty) {
        await tester.tap(hit.last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        return;
      }
    }
    await pumpCycle(tester);
  }
  fail('当前页没有可点的返回控件。当前可见文字: ${visibleTexts()}');
}

Future<void> pickPlayableGameWordSet(
  WidgetTester tester, {
  String? search,
  String? tileTitle,
  bool force = false,
}) async {
  final buttonFinder = find.widgetWithText(FilledButton, '去组队');
  await pumpUntil(tester, buttonFinder);
  final button = tester.widget<FilledButton>(buttonFinder.first);
  if (!force && button.onPressed != null) return;
  await pumpUntil(tester, find.text('更换'));
  await tapVisible(tester, find.text('更换'));
  await pumpUntil(tester, find.text('搜索书名或单元'));
  final isBlast = hasFinder(find.text('星词突击'));
  final query = search ?? (isBlast ? '' : seedBookTitle);
  final pick = tileTitle ?? (isBlast ? '' : 'Unit 2');
  if (query.isEmpty || pick.isEmpty) {
    fail('星词突击需要先准备短词足够的词集。当前可见文字: ${visibleTexts()}');
  }
  final searchField = find.byType(TextField).hitTestable();
  await tester.enterText(searchField.last, query);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tapVisible(tester, find.widgetWithText(ListTile, pick));
  await pumpUntilGone(tester, find.text('搜索书名或单元'));
  await waitForEnabledFilledButton(tester, '去组队');
}

Future<String> ensureBlastWordListBook() async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final token = admin['access_token'] as String;
  final title = 'UI闭环课本-${DateTime.now().millisecondsSinceEpoch % 100000}';
  final book = await apiPost(
    '/admin/books',
    token,
    {'title': title, 'series': 'UI', 'subtitle': '闭环星词突击词表'},
    expectStatus: 201,
  );
  final bookId = book['id'] as int;
  final unit = await apiPost(
    '/admin/books/$bookId/units',
    token,
    {'title': '基础词汇'},
    expectStatus: 201,
  );
  final unitId = unit['id'] as int;
  const words = [
    ['apple', '苹果'],
    ['book', '书'],
    ['cat', '猫'],
    ['dog', '狗'],
    ['school', '学校'],
    ['water', '水'],
    ['happy', '开心的'],
    ['run', '跑'],
    ['jump', '跳'],
    ['music', '音乐'],
  ];
  for (final pair in words) {
    await apiPost(
      '/admin/books/$bookId/units/$unitId/entries',
      token,
      {'en': pair[0], 'zh': pair[1], 'kind': 'word'},
      expectStatus: 201,
    );
  }
  return title;
}

Future<void> openTeacherHomeworkByTitle(
  WidgetTester tester,
  String title,
) async {
  Future<void> tapHomeworkCard() async {
    await tapVisible(
      tester,
      find.descendant(
        of: find.byType(InkWell),
        matching: find.text(title),
      ),
    );
  }

  if (hasFinder(find.text(title))) {
    await tapHomeworkCard();
    return;
  }
  final doneChip = find.textContaining('已完成 ');
  if (doneChip.evaluate().isNotEmpty) {
    await tapVisible(tester, doneChip);
    await tester.pump(const Duration(milliseconds: 400));
  }
  if (hasFinder(find.text(title))) {
    await tapHomeworkCard();
    return;
  }
  if (hasFinder(find.text('查看全部已完成'))) {
    await tapVisible(tester, find.text('查看全部已完成'));
  } else if (hasFinder(find.text('查看更多已完成'))) {
    await tapVisible(tester, find.text('查看更多已完成'));
  } else {
    fail('老师首页找不到作业「$title」。当前可见文字: ${visibleTexts()}');
  }
  await pumpUntil(tester, find.text('搜索作业标题'));
  await tester.enterText(find.byType(TextField).first, title);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tapHomeworkCard();
}

Future<void> waitForEnabledFilledButton(
  WidgetTester tester,
  String label, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final steps = timeout.inMilliseconds ~/ 120;
  for (var i = 0; i < steps; i++) {
    await pumpCycle(tester);
    final finder = find.widgetWithText(FilledButton, label);
    if (finder.evaluate().isEmpty) continue;
    final button = tester.widget<FilledButton>(finder.first);
    if (button.onPressed != null) return;
  }
  fail('「$label」一直不可点。当前可见文字: ${visibleTexts()}');
}

Future<void> backUntil(
  WidgetTester tester,
  Finder finder, {
  int maxPops = 6,
}) async {
  for (var i = 0; i < maxPops; i++) {
    if (finder.evaluate().isNotEmpty && finder.hitTestable().evaluate().isNotEmpty) {
      return;
    }
    await goBack(tester);
  }
  await pumpUntil(tester, finder);
}

Future<void> logoutFromMine(WidgetTester tester) async {
  await backUntil(tester, find.text('我的'));
  await openMineMenu(tester, '设置');
  final logout = find.text('退出登录');
  await scrollTo(tester, logout);
  await tapVisible(tester, logout);
  await pumpUntil(tester, find.text('您确定要退出登录吗？'));
  await tester.tap(find.widgetWithText(OutlinedButton, '退出登录'));
  await pumpUntil(tester, find.text('开始学习'));
}

Future<void> dismissDialog(WidgetTester tester, String buttonText) async {
  await tester.tap(find.widgetWithText(OutlinedButton, buttonText).hitTestable());
  await tester.pump();
}

void expectPluginSafePage(WidgetTester tester, String title) {
  drainPluginExceptions(tester);
  if (find.text(title).evaluate().isEmpty) {
    fail('未打开「$title」。当前可见文字: ${visibleTexts()}');
  }
}

Future<void> expectLegalDocument(
  WidgetTester tester,
  String title,
  String snippet,
) async {
  drainPluginExceptions(tester);
  await pumpUntil(tester, find.text(title));
  await pumpUntil(tester, find.textContaining(snippet));
  expect(find.text('页面加载失败，请检查网络后重试'), findsNothing);
  expect(find.textContaining(snippet), findsWidgets);
}

Future<Map<String, dynamic>> apiLogin(String username, {String password = demoPassword}) async {
  assertUsingLocalApi();
  final resp = await http.post(
    ApiConfig.uri('/auth/login'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'username': username, 'password': password}),
  );
  if (resp.statusCode != 200) {
    fail('API 登录失败 ${resp.statusCode}: ${resp.body}');
  }
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> apiGet(String path, String token) async {
  final resp = await http.get(
    ApiConfig.uri(path),
    headers: {'Authorization': 'Bearer $token'},
  );
  if (resp.statusCode != 200) {
    fail('GET $path 失败 ${resp.statusCode}: ${resp.body}');
  }
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

Future<dynamic> apiGetJson(String path, String token) async {
  final resp = await http.get(
    ApiConfig.uri(path),
    headers: {'Authorization': 'Bearer $token'},
  );
  if (resp.statusCode != 200) {
    fail('GET $path 失败 ${resp.statusCode}: ${resp.body}');
  }
  return jsonDecode(resp.body);
}

Future<http.Response> apiGetRaw(String path, String token) async {
  return http.get(
    ApiConfig.uri(path),
    headers: {'Authorization': 'Bearer $token'},
  );
}

/// 让隔离 API 里以 [pathSuffix] 结尾的接口延迟 [ms] 毫秒返回；ms 为 0 时恢复。
/// 多个接口可同时设置，各自独立。
/// 只有 server/scripts/run_ui_test_api.py 提供该能力。
Future<void> setApiDelay(String pathSuffix, int ms) async {
  final uri = ApiConfig.uri('/__ui_test__/slow').replace(
    queryParameters: {'path': pathSuffix, 'ms': '$ms'},
  );
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: '设置接口延迟失败：${resp.body}');
}

/// 让隔离 API 里以 [pathSuffix] 结尾的接口返回 [status]（延迟照样先生效）；status 为 0 时恢复。
/// 只有 server/scripts/run_ui_test_api.py 提供该能力。
Future<void> setApiFailure(String pathSuffix, int status) async {
  final uri = ApiConfig.uri('/__ui_test__/fail').replace(
    queryParameters: {'path': pathSuffix, 'status': '$status'},
  );
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: '设置接口失败注入失败：${resp.body}');
}

/// 让隔离 API 里以 [pathSuffix] 结尾的 GET 接口返回空数组；on 为 false 时恢复。
Future<void> setApiEmpty(String pathSuffix, bool on) async {
  final uri = ApiConfig.uri('/__ui_test__/empty').replace(
    queryParameters: {'path': pathSuffix, 'on': on ? '1' : '0'},
  );
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: '设置空列表注入失败：${resp.body}');
}

Future<http.Response> apiPostRaw(
  String path,
  String token,
  Map<String, dynamic> body,
) async {
  return http.post(
    ApiConfig.uri(path),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(body),
  );
}

Future<void> apiDeleteHomework(String teacherToken, int homeworkId) async {
  final resp = await http.delete(
    ApiConfig.uri('/teacher/homework/$homeworkId'),
    headers: {'Authorization': 'Bearer $teacherToken'},
  );
  if (resp.statusCode != 204 && resp.statusCode != 404) {
    fail('删除作业 $homeworkId 失败 ${resp.statusCode}: ${resp.body}');
  }
}

Future<Map<String, dynamic>> apiPut(
  String path,
  String token,
  Map<String, dynamic> body, {
  int expectStatus = 200,
}) async {
  final resp = await http.put(
    ApiConfig.uri(path),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(body),
  );
  if (resp.statusCode != expectStatus) {
    fail('PUT $path 失败 ${resp.statusCode}: ${resp.body}');
  }
  if (resp.body.isEmpty) return {};
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> apiPatch(
  String path,
  String token,
  Map<String, dynamic> body, {
  int expectStatus = 200,
}) async {
  final resp = await http.patch(
    ApiConfig.uri(path),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(body),
  );
  if (resp.statusCode != expectStatus) {
    fail('PATCH $path 失败 ${resp.statusCode}: ${resp.body}');
  }
  if (resp.body.isEmpty) return {};
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

Future<int> adminFeedbackCount() async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final rows = await apiGetJson(
    '/admin/feedback',
    admin['access_token'] as String,
  ) as List<dynamic>;
  return rows.length;
}

/// 内容为空时只看到失败提示，反馈页还在，后台条数不变。
Future<void> expectEmptyFeedbackRejected(WidgetTester tester) async {
  final before = await adminFeedbackCount();
  await tapVisible(tester, find.widgetWithText(FilledButton, '提交反馈'));
  await pumpUntil(tester, find.text('请填写反馈内容'));
  expect(find.text('已提交，谢谢反馈'), findsNothing);
  expect(find.text('说说你的问题或建议'), findsOneWidget);
  expect(
    await adminFeedbackCount(),
    before,
    reason: '空反馈不应写入后台',
  );
  await pumpUntilGone(tester, find.text('请填写反馈内容'));
}

/// 词数为 0 时点薄弱词本，只看到提示，不进入词集页。
Future<void> expectEmptyWeakBookStaysOnStudy(WidgetTester tester) async {
  await scrollTo(tester, find.text('薄弱词本'));
  await tapVisible(tester, find.text('薄弱词本'));
  await pumpUntil(tester, find.text('暂无薄弱词'));
  expect(
    find.byType(WordSetHubPage),
    findsNothing,
    reason: '空薄弱词本不应进入词集页',
  );
  expect(
    find.text('练过后仍模糊、常错或跟读偏低的词会汇总到这里'),
    findsWidgets,
    reason: '空薄弱词本提示后应留在学习页',
  );
  expect(find.text('我的 / 薄弱词'), findsWidgets);
  await pumpUntilGone(tester, find.text('暂无薄弱词'));
}

Future<void> expectAdminFeedbackContains({
  required String content,
  required String username,
}) async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final rows = (await apiGetJson(
    '/admin/feedback',
    admin['access_token'] as String,
  ) as List<dynamic>)
      .cast<Map<String, dynamic>>();
  expect(
    rows.any(
      (row) => row['content'] == content && row['username'] == username,
    ),
    isTrue,
    reason: '后台反馈列表没有这次界面提交的原文「$content」',
  );
}

Future<Map<String, dynamic>> apiPost(
  String path,
  String token,
  Map<String, dynamic> body, {
  int expectStatus = 200,
}) async {
  final resp = await http.post(
    ApiConfig.uri(path),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(body),
  );
  if (resp.statusCode != expectStatus) {
    fail('POST $path 失败 ${resp.statusCode}: ${resp.body}');
  }
  if (resp.body.isEmpty) return {};
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

/// 只取 [bookTitle] 这本课本的词，避免别的课本里同一个词的不同释义覆盖。
Future<Map<String, String>> apiWordLexicon(String bookTitle) async {
  final session = await apiLogin(studentUser);
  final books = await apiGetJson('/books', session['access_token'] as String) as List<dynamic>;
  final map = <String, String>{};
  for (final book in books) {
    if ((book as Map<String, dynamic>)['title'] != bookTitle) continue;
    final units = book['units'] as List<dynamic>? ?? [];
    for (final unit in units) {
      final entries = (unit as Map<String, dynamic>)['entries'] as List<dynamic>? ?? [];
      for (final entry in entries) {
        final row = entry as Map<String, dynamic>;
        final en = (row['en'] as String? ?? '').trim();
        final zh = (row['zh'] as String? ?? '').trim();
        if (en.isNotEmpty && zh.isNotEmpty) {
          map[en] = zh;
        }
      }
    }
  }
  return map;
}

Future<Map<String, dynamic>> apiCreateStudent({
  String password = demoPassword,
  String? nickname,
}) async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  // App 登录框只收 11 位手机号；4 位前缀后再取 7 位，避免被截成 12 位号。
  final stamp = DateTime.now().microsecondsSinceEpoch % 10000000;
  final username = '1998${stamp.toString().padLeft(7, '0')}';
  expect(username.length, 11, reason: '一次性学生账号必须是 11 位，才能走 App 登录框');
  final nick = nickname ?? 'UI学生$stamp';
  final created = await apiPost(
    '/admin/users',
    admin['access_token'] as String,
    {
      'username': username,
      'password': password,
      'role': 'student',
      'nickname': nick,
    },
    expectStatus: 201,
  );
  return {
    'id': created['id'],
    'username': username,
    'password': password,
    'nickname': nick,
  };
}

Future<void> apiHeartbeatIdle(String token) async {
  await apiPost('/presence/heartbeat', token, {'status': 'idle'});
}

Future<void> apiStubOral([int? overall, int tip = 0]) async {
  final uri = ApiConfig.uri('/__ui_test__/oral').replace(
    queryParameters: overall == null
        ? {}
        : {'overall': '$overall', 'tip': '$tip'},
  );
  final resp = await http.get(uri);
  if (resp.statusCode != 200) {
    fail('固定口语评测失败 ${resp.statusCode}: ${resp.body}');
  }
}

/// 作业跟读：先走服务端评测（会保存录音和分数），再读兼容接口取待点评记录。
Future<Map<String, dynamic>> apiUploadSpeak({
  required String token,
  required int homeworkId,
  required String word,
  required String wordZh,
  required int aiScore,
  int? fakeClientScore,
}) async {
  await apiStubOral(aiScore);
  final audio = <int>[0x52, 0x49, 0x46, 0x46, ...List<int>.filled(64, 0)];
  final eval = http.MultipartRequest(
    'POST',
    ApiConfig.uri('/speech/evaluate'),
  )
    ..headers['Authorization'] = 'Bearer $token'
    ..fields.addAll({
      'ref_text': word,
      'word': word,
      'homework_id': '$homeworkId',
    })
    ..files.add(
      http.MultipartFile.fromBytes('audio', audio, filename: 'audio.wav'),
    );
  final http.Response evalResp;
  try {
    evalResp = await http.Response.fromStream(await eval.send());
  } finally {
    await apiStubOral();
  }
  if (evalResp.statusCode != 200) {
    fail('作业跟读评测失败 ${evalResp.statusCode}: ${evalResp.body}');
  }

  final req = http.MultipartRequest(
    'POST',
    ApiConfig.uri('/homework/$homeworkId/speak-submissions'),
  );
  req.headers['Authorization'] = 'Bearer $token';
  req.fields['word'] = word;
  req.fields['ai_score'] = '${fakeClientScore ?? aiScore + 99}';
  req.fields['word_zh'] = wordZh;
  req.files.add(
    http.MultipartFile.fromBytes('audio', audio, filename: 'audio.wav'),
  );
  final streamed = await req.send();
  final resp = await http.Response.fromStream(streamed);
  if (resp.statusCode != 201) {
    fail('读取跟读录音失败 ${resp.statusCode}: ${resp.body}');
  }
  final row = jsonDecode(resp.body) as Map<String, dynamic>;
  if (row['ai_score'] != aiScore) {
    fail('老师侧分数应来自服务端评测 $aiScore，实际 ${row['ai_score']}');
  }
  return row;
}

class GuestGameSocket {
  GuestGameSocket();

  WebSocket? _socket;
  final messages = <Map<String, dynamic>>[];
  StreamSubscription? _sub;

  Future<void> connect(String token) async {
    final httpUri = ApiConfig.uri('/ws/games');
    final scheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    final uri = httpUri.replace(
      scheme: scheme,
      queryParameters: {'token': token},
    );
    _socket = await WebSocket.connect(uri.toString());
    _sub = _socket!.listen((raw) {
      try {
        final decoded = jsonDecode(raw as String);
        if (decoded is Map<String, dynamic>) {
          messages.add(decoded);
        }
      } catch (_) {}
    });
  }

  void send(Map<String, dynamic> payload) {
    final socket = _socket;
    if (socket == null) {
      fail('访客游戏通道未连接');
    }
    socket.add(jsonEncode(payload));
  }

  Future<Map<String, dynamic>> waitType(
    WidgetTester tester,
    String type, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final steps = timeout.inMilliseconds ~/ 120;
    for (var i = 0; i < steps; i++) {
      await pumpCycle(tester);
      for (final msg in messages.reversed) {
        if (msg['type'] == type) return msg;
      }
    }
    fail('访客未收到 $type。已收到: $messages。当前可见文字: ${visibleTexts()}');
  }

  Future<void> close() async {
    await _sub?.cancel();
    await _socket?.close();
    _socket = null;
  }
}

Future<String> currentChoiceWord(
  WidgetTester tester,
  Map<String, String> words,
) async {
  for (var i = 0; i < 80; i++) {
    for (final en in words.keys) {
      if (hasFinder(find.text(en).hitTestable())) return en;
    }
    await pumpCycle(tester);
  }
  fail('作业选择题没有出现词表里的单词。当前可见文字: ${visibleTexts()}');
}

Future<void> answerChoice(WidgetTester tester, String zh) async {
  final option = find.widgetWithText(OutlinedButton, zh).hitTestable();
  await pumpUntil(tester, option);
  await tester.tap(option.first);
  await tester.pump();
}

Future<void> tapNextQuestion(WidgetTester tester) async {
  final next = find.widgetWithText(FilledButton, '下一题').hitTestable();
  final finish = find.widgetWithText(FilledButton, '完成本轮').hitTestable();
  await pumpUntilAny(tester, [next, finish]);
  await tester.tap(hasFinder(next) ? next.first : finish.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}
