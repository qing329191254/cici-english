import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/data/demo_word_sets.dart';
import 'package:cici_english_app/data/demo_words.dart';
import 'package:cici_english_app/main.dart';
import 'package:cici_english_app/pages/study/card_study_page.dart';
import 'package:cici_english_app/pages/study/learn_flow_page.dart';
import 'package:cici_english_app/pages/study/speak_score_panel.dart';
import 'package:cici_english_app/pages/study/speak_study_page.dart';
import 'package:cici_english_app/pages/study/word_set_hub_page.dart';
import 'package:cici_english_app/pages/teacher/review_detail_page.dart';
import 'package:cici_english_app/services/favorite_words_service.dart';
import 'package:cici_english_app/services/practice_voice_settings.dart';
import 'package:cici_english_app/services/speak_pass_score.dart';
import 'package:cici_english_app/services/speak_text.dart';
import 'package:cici_english_app/services/study_progress_service.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
import 'package:cici_english_app/services/tts_service.dart';
import 'package:cici_english_app/widgets/favorite_star_button.dart';
import 'package:cici_english_app/widgets/word_meaning_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

const _entry = 'teacher(=instructor)';
const _uk = '/ˈtiːtʃə/';
const _us = '/ˈtiːtʃər/';
const _example = 'My teacher (Mrs Li) is kind.';

Future<List<Map<String, dynamic>>> _ttsLog([String mode = '']) async {
  final uri = ApiConfig.uri(
    '/__ui_test__/tts_log',
  ).replace(queryParameters: {'mode': mode});
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: resp.body);
  final items =
      (jsonDecode(utf8.decode(resp.bodyBytes)) as Map)['items'] as List;
  return items.cast<Map<String, dynamic>>();
}

Future<Map<String, dynamic>> _waitTts(WidgetTester tester, int count) async {
  for (var i = 0; i < 80; i++) {
    await pumpCycle(tester);
    final items = await _ttsLog();
    if (items.length >= count) return items[count - 1];
  }
  fail('没有等到第 $count 次示范音请求：${await _ttsLog()}');
}

Future<String> _createBook() async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final token = admin['access_token'] as String;
  final title = 'UI口音-${DateTime.now().millisecondsSinceEpoch % 100000}';
  final book = await apiPost('/admin/books', token, {
    'title': title,
    'series': 'UI',
    'subtitle': '口音',
  }, expectStatus: 201);
  final bookId = book['id'] as int;
  addTearDown(() async {
    await http.delete(
      ApiConfig.uri('/admin/books/$bookId'),
      headers: {'Authorization': 'Bearer $token'},
    );
  });
  final unit = await apiPost('/admin/books/$bookId/units', token, {
    'title': '口音单元',
  }, expectStatus: 201);
  await apiPost('/admin/books/$bookId/units/${unit['id']}/entries', token, {
    'en': _entry,
    'zh': '老师',
    'kind': 'word',
    'ipa_uk': _uk,
    'ipa_us': _us,
    'example_en': _example,
  }, expectStatus: 201);
  return title;
}

Future<void> _openBook(WidgetTester tester, String title) async {
  await openTab(tester, '学习');
  await pumpUntil(tester, find.text('课本 / 词库'));
  final more = find.text('更多');
  await pumpUntil(tester, more);
  await tapVisible(tester, more.last);
  await pumpUntil(tester, find.text('搜索教材名称'));
  await tester.enterText(find.byType(TextField).hitTestable().last, title);
  await tester.pump(const Duration(milliseconds: 400));
  await tapVisible(
    tester,
    find.byWidgetPredicate((w) => w is Text && w.data == title),
  );
  await pumpUntilAny(tester, [find.text('搜索单元名称'), find.text('只看卡片')]);
  if (hasFinder(find.text('搜索单元名称'))) {
    await tapVisible(tester, find.textContaining('口音单元'));
  }
  await pumpUntil(tester, find.text('只看卡片'));
}

Future<void> _backHome(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  for (var i = 0; i < 6 && !hasFinder(find.text('对话')); i++) {
    await goBack(tester);
    await tester.pump(const Duration(milliseconds: 500));
  }
  await pumpUntil(tester, find.text('对话'));
}

Future<void> _tapRecord(WidgetTester tester, Finder button) async {
  // 轻提示会盖住底部按钮，等它消失再点。
  await pumpUntilHit(tester, button);
  await tester.tap(button.hitTestable().first);
  await tester.pump();
}

Finder _inPage(Type page, String text) =>
    find.descendant(of: find.byType(page), matching: find.text(text));

class _FakeRecorder {
  bool permitted = true;
  bool failStart = false;
  int starts = 0;
  List<int>? audio;
  Object? playbackAtStart = 'unset';

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async {
        switch (call.method) {
          case 'create':
            final id = (call.arguments as Map)['recorderId'];
            messenger.setMockMessageHandler(
              'com.llfbandit.record/events/$id',
              (_) async =>
                  const StandardMethodCodec().encodeSuccessEnvelope(null),
            );
            return null;
          case 'hasPermission':
            return permitted;
          case 'isRecording':
          case 'isPaused':
            return false;
          case 'start':
            starts++;
            playbackAtStart = TtsService.instance.activePlayback.value;
            if (failStart) throw PlatformException(code: 'record');
            if (audio != null) {
              File(
                (call.arguments as Map)['path'] as String,
              ).writeAsBytesSync(audio!);
            }
            return null;
          default:
            return null;
        }
      },
    );
    addTearDown(mockDesktopPlugins);
  }
}

List<int> _wav(int amplitude) {
  const n = 8000;
  final b = ByteData(44 + n * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, 16000, Endian.little);
  b.setUint32(28, 32000, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setInt16(
      44 + i * 2,
      (amplitude * math.sin(i / 8)).round(),
      Endian.little,
    );
  }
  return b.buffer.asUint8List();
}

Future<void> _stubOral([int? overall, int tip = 0, String phones = '']) async {
  final uri = ApiConfig.uri('/__ui_test__/oral').replace(
    queryParameters: overall == null
        ? {}
        : {'overall': '$overall', 'tip': '$tip', 'phones': phones},
  );
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: resp.body);
}

Future<void> _failSpeakStorage(bool fail) async {
  final uri = ApiConfig.uri(
    '/__ui_test__/speak_storage',
  ).replace(queryParameters: {'fail': fail ? '1' : '0'});
  final resp = await http.get(uri);
  expect(resp.statusCode, 200, reason: resp.body);
}

/// 布置一份只有跟读的作业，并以学生身份进入跟读。
Future<(String, int)> _openSpeakHomework(
  WidgetTester tester,
  String prefix,
  int score,
) async {
  final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
  final account = await apiCreateStudent(nickname: '$prefix$stamp');
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final teacher = await apiLogin(teacherUser);
  final title = '$prefix-$stamp';
  final created = await apiPost(
    '/teacher/homework',
    teacher['access_token'] as String,
    {
      'title': title,
      'words': [
        {'en': 'cat', 'zh': '猫'},
        {'en': 'dog', 'zh': '狗'},
      ],
      'recipients': [
        {
          'student_id': account['id'] as int,
          'modes': ['speak'],
        },
      ],
    },
    expectStatus: 201,
  );
  final hwId = created['id'] as int;
  addTearDown(
    () => apiDeleteHomework(admin['access_token'] as String, hwId),
  );
  _FakeRecorder()
    ..audio = _wav(12000)
    ..install();
  await _ttsLog('on');
  addTearDown(() => _ttsLog('off'));
  await _stubOral(score);
  addTearDown(_stubOral);
  await loginAsStudentAccount(
    tester,
    username: account['username'] as String,
    password: account['password'] as String,
  );
  await tapVisible(tester, find.text(title));
  await tapVisible(tester, find.text('开始作业'));
  await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
  await pumpUntil(tester, find.text('跟读 1/2'));
  return (title, hwId);
}

Future<void> _recordOnce(WidgetTester tester, String label) async {
  await _tapRecord(tester, find.text(label));
  await _tapRecord(tester, find.text('结束录音'));
}

const _green = Color(0xFF4EBEB2);
const _red = Color(0xFFF07A9F);

Color? _textColor(WidgetTester tester, Finder finder) =>
    tester.widget<Text>(finder).style?.color;

/// 检查评分面板的总分和各音素颜色。
void _expectPanel(
  WidgetTester tester,
  int score,
  Color color, [
  List<Color> phones = const [],
]) {
  final panel = find.byType(SpeakScorePanel).last;
  Finder inside(Finder f) => find.descendant(of: panel, matching: f);
  expect(_textColor(tester, inside(find.text('$score'))), color);
  expect(
    tester
        .widget<CircularProgressIndicator>(
          inside(find.byType(CircularProgressIndicator)),
        )
        .color,
    color,
  );
  final rows = tester.widget<SpeakScorePanel>(panel).phonemes;
  expect(rows.length, phones.length);
  for (var i = 0; i < phones.length; i++) {
    expect(
      _textColor(tester, inside(find.text(rows[i].displayLabel))),
      phones[i],
      reason: '音素 ${rows[i].symbol} ${rows[i].score}',
    );
  }
}

Future<Future<void> Function(int)> _passSetter(int initial) async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  Future<void> setPass(int score) async {
    await apiPut(
      '/admin/homework/settings',
      admin['access_token'] as String,
      {'speak_pass_score': score},
    );
  }

  await setPass(initial);
  addTearDown(() => setPass(60));
  return setPass;
}

Future<Map<String, dynamic>> _tempStudent(String nickname) async {
  final account = await apiCreateStudent(nickname: nickname);
  addTearDown(() async {
    final admin = await apiLogin('admin', password: 'test-only-pass');
    await http.delete(
      ApiConfig.uri('/admin/users/${account['id']}'),
      headers: {'Authorization': 'Bearer ${admin['access_token']}'},
    );
  });
  return account;
}

void main() {
  ensureUiTestBinding();

  test('过关分只接受 1 到 100 的数字', () async {
    SharedPreferences.setMockInitialValues({});
    final pass = SpeakPassScore.instance..resetForTest();
    addTearDown(pass.resetForTest);
    pass.update(72);
    for (final bad in [null, '80', 0, -1, 101]) {
      pass.update(bad);
      expect(pass.value, 72, reason: '$bad');
    }
    await Future<void>.delayed(Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('speak_pass_score'), 72);
  });

  testWidgets('薄弱词本只收低于过关分的跟读词，取不到过关分时沿用上次的值', (tester) async {
    final title = await _createBook();
    final account = await _tempStudent(
      'UI薄弱${DateTime.now().millisecondsSinceEpoch % 100000}',
    );
    final setPass = await _passSetter(75);
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(70);
    addTearDown(_stubOral);
    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, find.text('开始跟读'));
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    await _backHome(tester);
    await openTab(tester, '学习');

    const filled = '自动汇总练过但仍薄弱的词';
    const empty = '练过后仍模糊、常错或跟读偏低的词会汇总到这里';
    Future<void> backToStudy() async {
      await openTab(tester, '我的');
      await openTab(tester, '学习');
      await scrollTo(tester, find.text('薄弱词本'));
    }

    Future<void> expectWeak() async {
      await scrollTo(tester, find.text('薄弱词本'));
      await pumpUntil(tester, find.text(filled));
      await tapVisible(tester, find.text('薄弱词本'));
      await pumpUntil(tester, find.byType(WordSetHubPage));
      final word = _inPage(WordSetHubPage, _entry);
      await scrollTo(tester, word);
      expect(word, findsWidgets);
      await goBack(tester);
      await pumpUntilGone(tester, find.byType(WordSetHubPage));
    }

    await expectWeak();

    // 刚好达到过关分就不算薄弱。
    await setPass(70);
    await backToStudy();
    await pumpUntil(tester, find.text(empty));
    await expectEmptyWeakBookStaysOnStudy(tester);

    // 标成认识，但跟读没过关，仍留在薄弱词本。
    final progress = StudyProgressService.instance;
    progress.rate(
      progress.speakEvents().last.wordSetId,
      _entry,
      CardFamiliarity.known,
    );
    await setPass(71);
    await backToStudy();
    await expectWeak();

    // 冷启动时过关分接口失败，沿用本机记下的 71。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('speak_pass_score'), 71);
    await setPass(50);
    await setApiFailure('/speech/pass-score', 500);
    addTearDown(() => setApiFailure('/speech/pass-score', 0));
    await tester.pumpWidget(const SizedBox.shrink());
    SpeakPassScore.instance.resetForTest();
    await tester.pumpWidget(const CiciEnglishApp());
    await pumpUntil(tester, find.text('课本 / 词库'));
    await pumpUntilGone(tester, find.text('加载中'));
    await scrollTo(tester, find.text('薄弱词本'));
    for (var i = 0; i < 10; i++) {
      await pumpCycle(tester);
    }
    expect(SpeakPassScore.instance.value, 71);
    expect(find.text(filled), findsWidgets);

    await setApiFailure('/speech/pass-score', 0);
    await backToStudy();
    await pumpUntil(tester, find.text(empty));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('评分面板的总分和音素颜色跟随过关分', (tester) async {
    final title = await _createBook();
    final account = await _tempStudent(
      'UI面板${DateTime.now().millisecondsSinceEpoch % 100000}',
    );
    final setPass = await _passSetter(70);
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    const phones = 't:70,k:69,s:95:1';
    await _stubOral(70, 0, phones);
    addTearDown(_stubOral);
    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, find.text('开始跟读'));
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    _expectPanel(tester, 70, _green, [_green, _red, _red]);

    await setPass(71);
    await _stubOral(69, 0, phones);
    await _recordOnce(tester, '再录一次');
    await pumpUntil(tester, find.text('69'));
    _expectPanel(tester, 69, _red, [_red, _red, _red]);

    // 释义弹窗没有单独传过关分，用评测接口带回来的值。
    await setPass(40);
    await _stubOral(45, 0, 't:40,k:39');
    showWordMeaningSheet(tester.element(find.byType(SpeakStudyPage)), word: 'cat');
    await pumpUntilHit(tester, find.text('点击跟读'));
    await tester.pump(const Duration(milliseconds: 500));
    await _recordOnce(tester, '点击跟读');
    await pumpUntil(tester, find.text('45'));
    _expectPanel(tester, 45, _green, [_green, _red]);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('作业评分面板和老师点评都按过关分显示', (tester) async {
    final setPass = await _passSetter(80);
    final (title, _) = await _openSpeakHomework(tester, 'UI点评线', 79);
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.text('79'));
    _expectPanel(tester, 79, _red);

    await _stubOral(80, 0, 'k:80,t:79');
    await _recordOnce(tester, '再录一次');
    await pumpUntil(tester, find.text('80'));
    _expectPanel(tester, 80, _green, [_green, _red]);

    final name = title.replaceFirst('UI点评线-', 'UI点评线');
    Future<void> openList() async {
      await loginAsTeacher(tester);
      await openTab(tester, '点评');
      await pumpUntil(tester, find.text('按作业批次点评'));
      if (!hasFinder(find.text(title))) {
        await tapVisible(
          tester,
          find.textContaining(RegExp('查看(更多|全部)待办')),
        );
      }
      await tapVisible(tester, find.text(title));
      await pumpUntil(tester, find.text('本批待办'));
      if (!hasFinder(find.text(name)) &&
          hasFinder(find.text('含进行中的零散录音'))) {
        await tapVisible(tester, find.text('含进行中的零散录音'));
      }
      await tapVisible(tester, find.text(name));
      await pumpUntil(tester, find.textContaining('cat · 猫'));
    }

    Future<void> expectReview(String label, Color color) async {
      await openList();
      expect(_textColor(tester, find.text('80')), color);
      await tapVisible(tester, find.textContaining('cat · 猫'));
      await pumpUntil(tester, find.text(label));
      expect(
        _textColor(tester, _inPage(TeacherReviewDetailPage, '80')),
        color,
      );
    }

    await expectReview('已过关（过关分 80）', _green);
    await setPass(81);
    await expectReview('未过关（过关分 81），建议指出重音 / 尾音问题', _red);

    // 点评提交后，这条记录仍保留过关判断。
    await setPass(50);
    await expectReview('已过关（过关分 50）', _green);
    final reviewId = tester
        .widget<TeacherReviewDetailPage>(find.byType(TeacherReviewDetailPage))
        .reviewId;
    await scrollTo(tester, find.text('提交点评'));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntilGone(tester, find.byType(TeacherReviewDetailPage));
    final done = TeacherReviewService.instance.byId(reviewId)!;
    expect(done.isPending, isFalse);
    expect((done.speakPassScore, done.speakPassed), (50, true));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('朗读文本和服务端规则一致', () {
    final cases =
        jsonDecode(
              File('../server/tests/speak_text_cases.json').readAsStringSync(),
            )
            as List;
    for (final row in cases.cast<List>()) {
      expect(speakableText(row[0] as String), row[1], reason: row[0] as String);
    }
  });

  test('没选过口音默认英式，已保存的选择保留', () async {
    final voice = PracticeVoiceSettings.instance;
    Future<PracticeVoiceAccent> load(String? saved) async {
      SharedPreferences.setMockInitialValues({'practice_voice_accent': ?saved});
      voice.resetForTest();
      await voice.ensureLoaded();
      return voice.accent;
    }

    expect(await load(null), PracticeVoiceAccent.uk);
    expect(await load(''), PracticeVoiceAccent.uk);
    expect(await load('general'), PracticeVoiceAccent.uk);
    expect(await load('nonsense'), PracticeVoiceAccent.uk);
    expect(await load('us'), PracticeVoiceAccent.us);
    expect(await load('global'), PracticeVoiceAccent.global);
    expect(await load('uk'), PracticeVoiceAccent.uk);

    const both = DemoWord(en: 'a', zh: 'a', ipaUk: 'uk', ipaUs: 'us');
    const onlyUk = DemoWord(en: 'a', zh: 'a', ipaUk: 'uk');
    const onlyUs = DemoWord(en: 'a', zh: 'a', ipaUs: 'us');
    const none = DemoWord(en: 'a', zh: 'a');
    expect([both, onlyUk, onlyUs, none].map((w) => w.displayIpa), [
      'uk',
      'uk',
      'us',
      '',
    ]);
    for (final accent in [PracticeVoiceAccent.us, PracticeVoiceAccent.global]) {
      await voice.setAccent(accent);
      expect([both, onlyUk, onlyUs, none].map((w) => w.displayIpa), [
        'us',
        'uk',
        'us',
        '',
      ]);
    }
    voice.resetForTest();
  });

  testWidgets('收藏单词时保存当前口音显示的音标，没有音标时存空值', (tester) async {
    final account = await _tempStudent(
      'UI收藏${DateTime.now().millisecondsSinceEpoch % 100000}',
    );
    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    final favorites = FavoriteWordsService.instance;
    for (var i = 0; i < 80 && !favorites.isLoaded; i++) {
      await pumpCycle(tester);
    }
    expect(favorites.isLoaded, isTrue);
    final voice = PracticeVoiceSettings.instance;
    await voice.ensureLoaded();
    addTearDown(voice.resetForTest);
    addTearDown(favorites.resetLocalState);

    Future<void> favorite(DemoWord word, String expected) async {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(word.en),
          home: Scaffold(
            body: Center(
              child: FavoriteStarButton(
                word: word,
                wordSet: DemoWordSet(
                  id: 'ui_favorite_ipa',
                  title: 'UI收藏音标',
                  source: WordSetSource.demo,
                  words: [word],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('收藏'));
      await pumpUntil(tester, find.text('已收藏'));
      final saved = (await favorites.fetchPage()).items.singleWhere(
        (item) => item.en == word.en,
      );
      expect(saved.ipa, expected, reason: '${voice.accent.name} ${word.en}');
    }

    for (final (accent, expected) in [
      (PracticeVoiceAccent.uk, '/uk/'),
      (PracticeVoiceAccent.us, '/us/'),
      (PracticeVoiceAccent.global, '/us/'),
    ]) {
      await voice.setAccent(accent);
      await favorite(
        DemoWord(
          en: 'fav${accent.name}',
          zh: '收藏',
          ipaUk: ' /uk/ ',
          ipaUs: ' /us/ ',
        ),
        expected,
      );
      await favorite(DemoWord(en: 'none${accent.name}', zh: '无音标'), '');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('默认英式示范音和音标，切到美式后一起切换，重启后保留', (tester) async {
    final title = await _createBook();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await loginAsStudent(tester);

    await openMineMenu(tester, '设置');
    await pumpUntil(tester, find.textContaining('当前 女音 · 英式 · Stokie'));
    await _backHome(tester);

    await _openBook(tester, title);
    await scrollTo(tester, find.text(_uk));
    expect(find.text(_us), findsNothing);

    await tapVisible(tester, find.text('只看卡片'));
    await pumpUntil(tester, _inPage(CardStudyPage, _uk));
    expect(_inPage(CardStudyPage, _entry), findsOneWidget);
    var req = await _waitTts(tester, 1);
    expect(req['text'], 'teacher');
    expect(req['accent'], '英式');

    await tapVisible(tester, find.text('点按卡片查看释义'));
    await pumpUntilHit(tester, find.text(_example));
    await tester.pump(const Duration(milliseconds: 400));
    req = await _waitTts(tester, 2);
    expect(req['text'], '老师');
    expect(req['language_code'], 'zh-CN');
    await tapVisible(tester, find.text(_example));
    req = await _waitTts(tester, 3);
    expect(req['text'], _example, reason: '例句不按词条规则删减');
    await _backHome(tester);

    await openMineMenu(tester, '设置');
    await tapVisible(tester, find.text('美式'));
    await pumpUntil(tester, find.textContaining('当前 女音 · 美式 · Myra'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('practice_voice_accent'), 'us');

    // 冷启动：内存里的设置清空，只能从本机存储读回。
    await tester.pumpWidget(const SizedBox.shrink());
    PracticeVoiceSettings.instance.resetForTest();
    await tester.pumpWidget(const CiciEnglishApp());
    await pumpUntil(tester, find.text('课本 / 词库'));
    await pumpUntilGone(tester, find.text('加载中'));

    await _ttsLog('on');
    await _openBook(tester, title);
    await scrollTo(tester, find.text(_us));
    expect(find.text(_uk), findsNothing);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, _inPage(SpeakStudyPage, _us));
    req = await _waitTts(tester, 1);
    expect(req['text'], 'teacher');
    expect(req['accent'], '美式');
    await pumpUntil(tester, find.text('发音服务未配置'));

    await tapVisible(tester, _inPage(SpeakStudyPage, '英'));
    req = await _waitTts(tester, 2);
    expect(req['text'], 'teacher');
    expect(req['accent'], '英式');
    expect(_inPage(SpeakStudyPage, _us), findsOneWidget);
  });

  testWidgets('录音时停掉示范音，录音结束后恢复', (tester) async {
    final title = await _createBook();
    final recorder = _FakeRecorder()..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await loginAsStudent(tester);
    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await _waitTts(tester, 1);
    final tts = TtsService.instance;
    final start = find.widgetWithText(FilledButton, '开始跟读');
    final stop = find.widgetWithText(FilledButton, '结束录音');

    recorder.permitted = false;
    await _tapRecord(tester, start);
    await pumpUntil(tester, find.text('请先允许麦克风权限'));
    expect(tts.recordingLock, isFalse);
    recorder.permitted = true;

    recorder.failStart = true;
    await _tapRecord(tester, start);
    await pumpUntil(tester, find.text('无法开始录音'));
    expect(tts.recordingLock, isFalse);
    recorder.failStart = false;

    // 示范音还在路上时开始录音。
    await pumpUntilHit(tester, start);
    await setApiDelay('/speech/tts', 3000);
    addTearDown(() => setApiDelay('/speech/tts', 0));
    await tapVisible(tester, _inPage(SpeakStudyPage, '英'));
    for (var i = 0; i < 20 && tts.activePlayback.value == null; i++) {
      await pumpCycle(tester);
    }
    expect(tts.activePlayback.value, 'teacher');
    await _tapRecord(tester, start);
    await pumpUntil(tester, stop);
    expect(recorder.playbackAtStart, isNull);
    await setApiDelay('/speech/tts', 0);
    await _waitTts(tester, 2);
    expect(tts.activePlayback.value, isNull);

    await tapVisible(tester, _inPage(SpeakStudyPage, '美'));
    for (var i = 0; i < 6; i++) {
      await pumpCycle(tester);
    }
    expect((await _ttsLog()).length, 2, reason: '录音中不应再播示范音');

    await _tapRecord(tester, stop);
    await pumpUntil(tester, find.text('录音文件不存在'));
    expect(tts.recordingLock, isFalse);
    await tapVisible(tester, _inPage(SpeakStudyPage, '美'));
    expect((await _waitTts(tester, 3))['accent'], '美式');

    // 录音中直接离开页面也要解锁。
    await _tapRecord(tester, start);
    await pumpUntil(tester, stop);
    await goBack(tester);
    await pumpUntilGone(tester, find.byType(SpeakStudyPage));
    for (var i = 0; i < 10 && tts.recordingLock; i++) {
      await pumpCycle(tester);
    }
    expect(tts.recordingLock, isFalse);
  });

  testWidgets('录音质量差时提示重录且不计分，重录合格后出分', (tester) async {
    final title = await _createBook();
    _FakeRecorder()
      ..audio = _wav(600)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(30, 10004);
    addTearDown(_stubOral);
    await loginAsStudent(tester);
    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, find.text('开始跟读'));

    const quiet = '声音太小，请靠近麦克风再读一次';
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.text(quiet));
    expect(find.byType(SpeakScorePanel), findsNothing);
    expect(find.text('完成'), findsNothing);
    List<int> scores() => [
      for (final e in StudyProgressService.instance.speakEvents())
        if (e.word == _entry || e.word == 'cat') e.score,
    ];
    expect(scores(), isEmpty);

    await _stubOral(20, 10006);
    await _tapRecord(tester, find.text('再录一次'));
    await pumpUntil(tester, find.text('结束录音'));
    expect(find.text(quiet), findsNothing);
    await _tapRecord(tester, find.text('结束录音'));
    await pumpUntil(tester, find.text('周围有点吵，请换个安静的地方再读一次'));

    await _stubOral(88, 10004);
    await _recordOnce(tester, '再录一次');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('88'), findsOneWidget);
    expect(find.byType(SpeakQualityHint), findsNothing);
    expect(scores(), [88]);

    // 对话里点词弹出的释义也能跟读。
    await _stubOral(0, 10000);
    final ctx = tester.element(find.byType(SpeakStudyPage));
    showWordMeaningSheet(ctx, word: 'cat');
    await pumpUntilHit(tester, find.text('点击跟读'));
    await tester.pump(const Duration(milliseconds: 500));
    await _recordOnce(tester, '点击跟读');
    await pumpUntil(tester, find.text('没听到声音，请再读一次'));
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('再录一次'),
      ),
      findsOneWidget,
    );
    expect(scores(), [88]);
  });

  testWidgets('作业跟读连续三次录音质量差后可先练下一个，该词仍未过关', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI音质$stamp');
    final studentId = account['id'] as int;
    final teacher = await apiLogin(teacherUser);
    final teacherToken = teacher['access_token'] as String;
    final title = 'UI音质-$stamp';
    final created = await apiPost('/teacher/homework', teacherToken, {
      'title': title,
      'words': [
        {'en': 'cat', 'zh': '猫'},
        {'en': 'dog', 'zh': '狗'},
      ],
      'recipients': [
        {
          'student_id': studentId,
          'modes': ['speak'],
        },
      ],
    }, expectStatus: 201);
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(teacherToken, hwId));
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(10, 10005);
    addTearDown(_stubOral);

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('跟读 1/2'));

    const loud = '声音太大，请离麦克风远一点再读一次';
    final skip = find.widgetWithText(FilledButton, '先练下一个');
    for (var i = 0; i < 3; i++) {
      expect(skip, findsNothing);
      await _recordOnce(tester, i == 0 ? '开始跟读' : '再录一次');
      await pumpUntil(tester, find.text(loud));
      expect(find.byType(SpeakScorePanel), findsNothing);
    }
    await _tapRecord(tester, skip);
    await pumpUntil(tester, find.text('跟读 2/2'));
    expect(find.text(loud), findsNothing);
    expect(find.text('开始跟读'), findsOneWidget);

    final detail = await apiGet('/teacher/homework/$hwId', teacherToken);
    final row = (detail['recipients'] as List)
        .cast<Map<String, dynamic>>()
        .single;
    expect(row['mastered_count'], 0);
    expect(row['recording_count'], 0);
  });

  testWidgets('作业跟读连续三次低于过关分后可先练下一个，该词仍未过关', (tester) async {
    final (_, hwId) = await _openSpeakHomework(tester, 'UI低分跳过', 59);
    final skip = find.widgetWithText(FilledButton, '先练下一个');
    final next = find.widgetWithText(FilledButton, '下一个');

    for (final score in [59, 58, 57]) {
      expect(skip, findsNothing);
      await _stubOral(score);
      await _recordOnce(tester, score == 59 ? '开始跟读' : '再录一次');
      await pumpUntil(tester, find.text('$score'));
      expect(find.text('跟读 1/2'), findsOneWidget);
      expect(next, findsNothing);
    }

    await _tapRecord(tester, skip);
    await pumpUntil(tester, find.text('跟读 2/2'));
    expect(_inPage(LearnFlowPage, 'dog'), findsWidgets);
    expect(find.text('开始跟读'), findsOneWidget);

    // 换到下一个词后重新计数。
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.text('57'));
    expect(skip, findsNothing);

    await goBack(tester);
    await pumpUntil(tester, find.text('已掌握 0/2，过关后才能交作业'));

    final teacher = await apiLogin(teacherUser);
    final detail = await apiGet(
      '/teacher/homework/$hwId',
      teacher['access_token'] as String,
    );
    final row = (detail['recipients'] as List)
        .cast<Map<String, dynamic>>()
        .single;
    expect(row['mastered_count'], 0);
    expect(row['recording_count'], 2);
  });

  testWidgets('作业跟读 59 分不过关，60 分过关，重新进入只练没过关的词', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI过关线$stamp');
    final teacher = await apiLogin(teacherUser);
    final teacherToken = teacher['access_token'] as String;
    final title = 'UI过关线-$stamp';
    final created = await apiPost('/teacher/homework', teacherToken, {
      'title': title,
      'words': [
        {'en': 'cat', 'zh': '猫'},
        {'en': 'dog', 'zh': '狗'},
      ],
      'recipients': [
        {
          'student_id': account['id'] as int,
          'modes': ['speak'],
        },
      ],
    }, expectStatus: 201);
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(teacherToken, hwId));
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(59);
    addTearDown(_stubOral);

    Future<int> mastered() async {
      final detail = await apiGet('/teacher/homework/$hwId', teacherToken);
      final row = (detail['recipients'] as List)
          .cast<Map<String, dynamic>>()
          .single;
      return row['mastered_count'] as int;
    }

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('跟读 1/2'));

    final next = find.widgetWithText(FilledButton, '下一个');
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('59'), findsOneWidget);
    expect(next, findsNothing);
    expect(await mastered(), 0);

    await _stubOral(60);
    await _recordOnce(tester, '再录一次');
    await pumpUntil(tester, next);
    expect(find.text('60'), findsOneWidget);
    expect(await mastered(), 1);
    await _tapRecord(tester, next);
    await pumpUntil(tester, find.text('跟读 2/2'));
    expect(find.text('这个词还没过关，可以稍后再练'), findsNothing);

    await goBack(tester);
    await pumpUntil(tester, find.text('已掌握 1/2，过关后才能交作业'));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('跟读 1/1'));
    Finder inFlow(String word) => find.descendant(
      of: find.byType(LearnFlowPage),
      matching: find.text(word),
    );
    expect(inFlow('dog'), findsWidgets);
    expect(inFlow('cat'), findsNothing);

    await _recordOnce(tester, '开始跟读');
    await _tapRecord(tester, find.widgetWithText(FilledButton, '完成本轮'));
    await pumpUntil(tester, find.text('本轮单词已过关，可以返回交作业'));
    expect(await mastered(), 2);
  });

  testWidgets('口语报告的低分词、平均分提示和说明都跟随过关分', (tester) async {
    final title = await _createBook();
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI报告$stamp');
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    addTearDown(() async {
      await http.delete(
        ApiConfig.uri('/admin/users/${account['id']}'),
        headers: {'Authorization': 'Bearer $adminToken'},
      );
    });
    Future<void> setPass(int score) => apiPut(
      '/admin/homework/settings',
      adminToken,
      {'speak_pass_score': score},
    );
    await setPass(75);
    addTearDown(() => setPass(60));
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(70);
    addTearDown(_stubOral);
    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );

    Future<void> expectReport(int pass, {required bool low}) async {
      await pumpUntil(tester, find.text('平均分 70'));
      await tester.tap(find.byTooltip('评分说明'));
      await pumpUntil(tester, find.text('分数参考'));
      expect(
        find.text('$pass 分及以上算过关；低于 $pass 分的词会列进低分词，建议多练几遍。'),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await pumpUntilGone(tester, find.text('分数参考'));
      await scrollTo(tester, find.text('建议'));
      if (low) {
        expect(find.text('低分词'), findsOneWidget);
        expect(find.text(_entry), findsOneWidget);
        expect(find.textContaining('争取读到 $pass 分及以上'), findsOneWidget);
        expect(find.textContaining('近期平均分低于 $pass 分'), findsOneWidget);
      } else {
        expect(find.text('低分词'), findsNothing);
        expect(find.textContaining('近期平均分低于'), findsNothing);
        expect(find.textContaining('低于 $pass 分的词建议多听示范音'), findsOneWidget);
      }
    }

    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, find.text('开始跟读'));
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    await tapVisible(tester, find.text('完成'));
    await tapVisible(tester, find.text('查看本次评估'));
    await pumpUntil(tester, find.text('本次评估报告'));
    await expectReport(75, low: true);
    await _backHome(tester);

    await openMineMenu(tester, '口语评估报告');
    await pumpUntil(tester, find.textContaining('近 7 天共跟读'));
    await expectReport(75, low: true);
    await goBack(tester);

    await setPass(50);
    await openMineMenu(tester, '口语评估报告');
    await pumpUntil(tester, find.textContaining('近 7 天共跟读'));
    await expectReport(50, low: false);
    await goBack(tester);

    await _openBook(tester, title);
    await tapVisible(tester, find.text('跟读测评'));
    await pumpUntil(tester, find.text('开始跟读'));
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    await tapVisible(tester, find.text('完成'));
    await tapVisible(tester, find.text('查看本次评估'));
    await pumpUntil(tester, find.text('本次评估报告'));
    await expectReport(50, low: false);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('后台改了跟读过关分，学生和老师都按新分数', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI配置$stamp');
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    Future<void> setPass(int score) => apiPut(
      '/admin/homework/settings',
      adminToken,
      {'speak_pass_score': score},
    );
    await setPass(50);
    addTearDown(() => setPass(60));
    final teacher = await apiLogin(teacherUser);
    final title = 'UI配置-$stamp';
    const words = {'cat': '猫', 'dog': '狗', 'bird': '鸟'};
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          for (final e in words.entries) {'en': e.key, 'zh': e.value},
        ],
        'recipients': [
          {
            'student_id': account['id'] as int,
            'modes': ['meaningChoice', 'speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(adminToken, hwId));
    _FakeRecorder()
      ..audio = _wav(12000)
      ..install();
    await _ttsLog('on');
    addTearDown(() => _ttsLog('off'));
    await _stubOral(55);
    addTearDown(_stubOral);

    // cat 之前跟读拿过 55 分，按 50 分过关线算已过关。
    final student = await apiLogin(
      account['username'] as String,
      password: account['password'] as String,
    );
    final seeded =
        http.MultipartRequest('POST', ApiConfig.uri('/speech/evaluate'))
          ..headers['Authorization'] = 'Bearer ${student['access_token']}'
          ..fields.addAll({
            'ref_text': 'cat',
            'word': 'cat',
            'homework_id': '$hwId',
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'audio',
              _wav(12000),
              filename: 'a.wav',
            ),
          );
    expect((await seeded.send()).statusCode, 200);
    await _stubOral(45);

    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text('开始作业'));
    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    for (var i = 0; i < words.length; i++) {
      final en = await currentChoiceWord(tester, words);
      await answerChoice(tester, words[en]!);
      await pumpUntil(tester, find.text('答对了'));
      if (i < words.length - 1) {
        await tapNextQuestion(tester);
      } else {
        await tapVisible(tester, find.text('进入跟读'));
      }
    }
    await pumpUntil(tester, find.text('跟读 1/2'));
    expect(
      find.descendant(
        of: find.byType(LearnFlowPage),
        matching: find.text('dog'),
      ),
      findsWidgets,
    );

    final next = find.widgetWithText(FilledButton, '下一个');
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('45'), findsOneWidget);
    expect(next, findsNothing);

    await _stubOral(55);
    await _recordOnce(tester, '再录一次');
    await pumpUntil(tester, next);
    await _tapRecord(tester, next);
    await pumpUntil(tester, find.text('跟读 2/2'));

    // 练习途中后台又改了分数，下一次评测就按新的算。
    await setPass(80);
    await _stubOral(75);
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('75'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '完成本轮'), findsNothing);

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    final waive = find.text('放行跟读（还剩 3 词）');
    await pumpUntil(tester, find.text('学生进度'));
    await scrollTo(tester, waive);
    await tapVisible(tester, waive);
    await pumpUntil(tester, find.textContaining('尚未达到 80 分的跟读'));
    await tester.tap(find.widgetWithText(FilledButton, '再想想'));
    await pumpUntilGone(tester, find.text('确认放行'));
    expect(waive, findsOneWidget);
  });

  testWidgets('学生在作业里跟读后，老师看到同一次评测的分数', (tester) async {
    final (title, _) = await _openSpeakHomework(tester, 'UI录音同步', 73);
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('73'), findsOneWidget);
    expect(find.textContaining('录音已评分，但未同步给老师'), findsNothing);

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    final progress = find.textContaining('跟读 73 · 录音 1');
    await scrollTo(tester, progress);
    expect(progress, findsOneWidget);

    await goBack(tester);
    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    if (!hasFinder(find.text(title))) {
      if (hasFinder(find.text('查看更多待办'))) {
        await tapVisible(tester, find.text('查看更多待办'));
      } else if (hasFinder(find.text('查看全部待办'))) {
        await tapVisible(tester, find.text('查看全部待办'));
      }
    }
    await tapVisible(tester, find.text(title));
    await pumpUntil(tester, find.text('本批待办'));
    final name = title.replaceFirst('UI录音同步-', 'UI录音同步');
    if (!hasFinder(find.text(name)) &&
        hasFinder(find.text('含进行中的零散录音'))) {
      await tapVisible(tester, find.text('含进行中的零散录音'));
    }
    await tapVisible(tester, find.text(name));
    await pumpUntil(tester, find.textContaining('cat · 猫'));
    expect(find.textContaining('AI 73 分'), findsOneWidget);
  });

  testWidgets('录音没能保存时提示学生，分数照常算过关', (tester) async {
    final (title, hwId) = await _openSpeakHomework(tester, 'UI录音失败', 81);
    await _failSpeakStorage(true);
    addTearDown(() => _failSpeakStorage(false));
    await _recordOnce(tester, '开始跟读');
    await pumpUntil(tester, find.text('录音已评分，但未同步给老师：录音上传失败'));
    await pumpUntil(tester, find.byType(SpeakScorePanel));
    expect(find.text('81'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '下一个'), findsOneWidget);

    final teacher = await apiLogin(teacherUser);
    final detail = await apiGet(
      '/teacher/homework/$hwId',
      teacher['access_token'] as String,
    );
    final row = (detail['recipients'] as List)
        .cast<Map<String, dynamic>>()
        .single;
    expect(row['mastered_count'], 1);
    expect(row['recording_count'], 0);

    await loginAsTeacher(tester);
    await openTeacherHomeworkByTitle(tester, title);
    await pumpUntil(tester, find.text('学生进度'));
    await scrollTo(tester, find.text('已过关 1/2'));
    expect(find.textContaining('录音 1'), findsNothing);
  });
}
