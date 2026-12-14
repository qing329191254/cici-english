import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cici_english_app/config/api_config.dart';
import 'package:http/http.dart' as http;
import 'package:cici_english_app/main.dart';
import 'package:cici_english_app/services/favorite_words_service.dart';
import 'package:cici_english_app/services/game_socket_service.dart';
import 'package:cici_english_app/services/points_mall_service.dart';
import 'package:cici_english_app/services/presence_service.dart';
import 'package:cici_english_app/services/study_catalog_service.dart';
import 'package:cici_english_app/services/teacher_homework_service.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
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
const seedDemoPoints = 530;
const seedLedgerReward = '新用户奖励';
const seedLedgerPractice = '完成单元练习';
const seedLedgerRedeem = '兑换小礼品';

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
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method.startsWith('HapticFeedback')) return null;
    return null;
  });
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

bool isKnownPluginNoise(Object error) {
  if (error is MissingPluginException) return true;
  final parts = <String>[error.toString()];
  if (error is FlutterError) {
    parts.add(error.message);
    parts.add(error.toStringDeep());
  }
  final text = parts.join('\n');
  if (text.contains('TestFailure')) return false;
  const needles = [
    'MissingPluginException',
    'audioplayers',
    'Cookie-Regular',
    'Nunito-',
    'google_fonts',
    'GoogleFonts.config.allowRuntimeFetching',
    'Failed to load font',
    'Multiple exceptions',
  ];
  final known = needles.any(text.contains);
  if (!known) return false;
  if (text.contains('Multiple exceptions') &&
      text.contains('were detected during the running of the current test')) {
    // takeException 只给出汇总句，具体异常已在框架日志里逐条打出。
    return true;
  }
  return true;
}

void drainPluginExceptions(WidgetTester tester) {
  while (true) {
    final error = tester.takeException();
    if (error == null) return;
    if (error is TestFailure) {
      throw error;
    }
    if (!isKnownPluginNoise(error)) {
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
  StudyCatalogService.instance.resetLocalState();
  FavoriteWordsService.instance.resetLocalState();
  PointsMallService.instance.resetLocalState();
  TeacherHomeworkService.instance.resetLocalState();
  TeacherReviewService.instance.resetLocalState();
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

Finder adjustPointsForStudent(WidgetTester tester, String nickname) {
  final names = find.text(nickname);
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
  await pumpUntil(tester, find.text(nickname));
  await scrollTo(tester, find.text(nickname));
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

Future<void> openSeedHomeworkHub(WidgetTester tester) async {
  final title = visibleSeedHomework();
  await tapVisible(tester, find.text(title));
  await pumpUntilAny(tester, [
    find.text('只看卡片'),
    find.text('跟读测评'),
    find.text('内容预览'),
  ]);
}

Future<void> dismissModal(WidgetTester tester) async {
  if (hasFinder(find.text('再想想').hitTestable())) {
    await tester.tap(find.text('再想想').hitTestable().last);
  } else if (hasFinder(find.text('取消').hitTestable())) {
    await tester.tap(find.text('取消').hitTestable().last);
  } else if (hasFinder(find.text('关闭').hitTestable())) {
    await tester.tap(find.text('关闭').hitTestable().last);
  } else if (hasFinder(find.byTooltip('关闭').hitTestable())) {
    await tester.tap(find.byTooltip('关闭').hitTestable().last);
  } else if (hasFinder(find.byType(Dialog))) {
    // 改昵称等编辑弹窗只有「确定」，点弹窗外遮罩关闭。
    final rect = tester.getRect(find.byType(Dialog).last);
    final above = Offset(rect.center.dx, rect.top / 2);
    await tester.tapAt(rect.top > 24 ? above : Offset(rect.left / 2, rect.center.dy));
  } else if (find.byType(ModalBarrier).evaluate().isNotEmpty) {
    // 词集/最近练习等底栏没有取消按钮，点遮罩关闭。
    await tester.tapAt(const Offset(24, 24));
  } else {
    fail('弹层没有可点的取消/再想想/关闭。当前可见文字: ${visibleTexts()}');
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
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
}) async {
  final buttonFinder = find.widgetWithText(FilledButton, '去组队');
  await pumpUntil(tester, buttonFinder);
  final button = tester.widget<FilledButton>(buttonFinder.first);
  if (button.onPressed != null) return;
  await tapVisible(tester, find.text('更换'));
  await pumpUntil(tester, find.text('搜索书名或单元'));
  final isBlast = hasFinder(find.text('星词突击'));
  final query = search ?? (isBlast ? '' : seedBookTitle);
  final pick = tileTitle ?? (isBlast ? '' : 'Unit 2');
  if (query.isEmpty || pick.isEmpty) {
    fail('星词突击需要先准备带「单词表」且词数足够的词集。当前可见文字: ${visibleTexts()}');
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
  final admin = await apiLogin('admin', password: 'admin123');
  final token = admin['access_token'] as String;
  final title = 'UI闭环单词表-${DateTime.now().millisecondsSinceEpoch % 100000}';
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

Future<Map<String, String>> apiWordLexicon() async {
  final session = await apiLogin(studentUser);
  final books = await apiGetJson('/books', session['access_token'] as String) as List<dynamic>;
  final map = <String, String>{};
  for (final book in books) {
    final units = (book as Map<String, dynamic>)['units'] as List<dynamic>? ?? [];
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
  final admin = await apiLogin('admin', password: 'admin123');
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

Future<Map<String, dynamic>> apiUploadSpeak({
  required String token,
  required int homeworkId,
  required String word,
  required String wordZh,
  required int aiScore,
}) async {
  final req = http.MultipartRequest(
    'POST',
    ApiConfig.uri('/homework/$homeworkId/speak-submissions'),
  );
  req.headers['Authorization'] = 'Bearer $token';
  req.fields['word'] = word;
  req.fields['ai_score'] = '$aiScore';
  req.fields['word_zh'] = wordZh;
  req.files.add(
    http.MultipartFile.fromBytes(
      'audio',
      <int>[0x52, 0x49, 0x46, 0x46, ...List<int>.filled(64, 0)],
      filename: 'audio.wav',
    ),
  );
  final streamed = await req.send();
  final resp = await http.Response.fromStream(streamed);
  if (resp.statusCode != 201) {
    fail('上传跟读录音失败 ${resp.statusCode}: ${resp.body}');
  }
  return jsonDecode(resp.body) as Map<String, dynamic>;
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
