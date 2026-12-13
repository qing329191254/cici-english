import 'dart:io';

import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/main.dart';
import 'package:cici_english_app/services/game_socket_service.dart';
import 'package:cici_english_app/services/presence_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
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
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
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
    messenger.setMockMethodCallHandler(MethodChannel(name), _pluginOk);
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

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {}

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {}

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
  Widget build(BuildContext context) => const SizedBox.expand();
}

void ensureUiTestBinding() {
  UiE2eBinding.ensureInitialized();
  mockDesktopPlugins();
  WebViewPlatform.instance = _FakeWebViewPlatform();
  GoogleFonts.config.allowRuntimeFetching = false;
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
  while (true) {
    final error = tester.takeException();
    if (error == null) return;
    if (error is TestFailure) {
      throw error;
    }
  }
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
  await configurePhoneSurface(tester);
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
  await launchLoggedOutApp(tester);
  await agreeAndLogin(tester, username: studentUser, password: demoPassword);
  await pumpUntil(tester, find.text('学习'));
  await pumpUntil(tester, find.text('老师作业'));
  await pumpUntilGone(tester, find.text('加载中'));
  await pumpUntilAny(tester, [
    find.text(seedHomeworkTitle),
    find.text(seedHomeworkTitle2),
    find.text('请完成跟读与拼写'),
    find.text('趣味练习'),
    find.textContaining('未交作业'),
  ]);
}

Future<void> loginAsTeacher(WidgetTester tester) async {
  await launchLoggedOutApp(tester);
  await agreeAndLogin(tester, username: teacherUser, password: demoPassword);
  await pumpUntil(tester, find.text('作业'));
  await pumpUntil(tester, find.textContaining('进行中'));
  await pumpUntilAny(tester, [
    find.text(seedHomeworkTitle),
    find.text(seedHomeworkTitle2),
    find.textContaining('暂无进行中的作业'),
  ]);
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

Future<void> tapTextSpan(WidgetTester tester, String spanText) async {
  final rich = find.byWidgetPredicate((widget) {
    return widget is RichText && widget.text.toPlainText().contains(spanText);
  });
  await pumpUntil(tester, rich);
  final paragraph = tester.renderObject<RenderParagraph>(rich.first);
  final plain = paragraph.text.toPlainText();
  final start = plain.indexOf(spanText);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + spanText.length),
  );
  if (boxes.isEmpty) {
    fail('找不到文字片段: $spanText。当前可见文字: ${visibleTexts()}');
  }
  final local = boxes.first.toRect().center;
  await tester.tapAt(paragraph.localToGlobal(local));
  await tester.pump();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await pumpUntil(tester, finder);
  await scrollTo(tester, finder);
  final hit = finder.hitTestable();
  final target = hit.evaluate().isNotEmpty ? hit.first : finder.first;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target, warnIfMissed: false);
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

Future<void> openSeedHomeworkHub(WidgetTester tester) async {
  final title = visibleSeedHomework();
  await tapVisible(tester, find.text(title));
  await pumpUntilAny(tester, [
    find.text('只看卡片'),
    find.text('跟读测评'),
    find.text('内容预览'),
  ]);
}

Future<void> cancelOpenDialog(WidgetTester tester) async {
  if (hasFinder(find.text('再想想'))) {
    await tester.tap(find.text('再想想').last);
  } else if (hasFinder(find.text('取消'))) {
    await tester.tap(find.text('取消').last);
  } else {
    await tester.tapAt(const Offset(8, 8));
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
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
  final iconBack = find.byIcon(Icons.arrow_back_rounded).hitTestable();
  if (iconBack.evaluate().isNotEmpty) {
    await tester.tap(iconBack.last);
  } else {
    final back = find.byTooltip('Back').hitTestable();
    if (back.evaluate().isNotEmpty) {
      await tester.tap(back.last);
    } else {
      await tester.pageBack();
    }
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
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
