import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/pages/games/blast_game_page.dart';
import 'package:cici_english_app/widgets/blast_target_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support.dart';

const _longWords = [
  ('misunderstanding', '误解'),
  ('straightforward', '直截了当的'),
  ('congratulation', '祝贺'),
  ('characteristic', '特点'),
  ('archaeological', '考古学的'),
  ('neighbourhood', '街区'),
  ('advertisement', '广告'),
];
const _phrase = ('art museum', '艺术博物馆');
const _excluded = [
  ('I like it.', '我喜欢它。', 'sentence'),
  ('look at it', '看它', 'phrase'),
  ('internationalization', '国际化', 'word'),
];

Future<String> _createBlastBook() async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final token = admin['access_token'] as String;
  final title = 'UI突击课本-${DateTime.now().millisecondsSinceEpoch % 100000}';
  final book = await apiPost('/admin/books', token, {
    'title': title,
    'series': 'UI',
    'subtitle': '突击',
  }, expectStatus: 201);
  final bookId = book['id'] as int;
  addTearDown(() async {
    final again = await apiLogin('admin', password: 'test-only-pass');
    await http.delete(
      ApiConfig.uri('/admin/books/$bookId'),
      headers: {'Authorization': 'Bearer ${again['access_token']}'},
    );
  });

  Future<void> unit(String name, List<(String, String, String)> rows) async {
    final created = await apiPost('/admin/books/$bookId/units', token, {
      'title': name,
    }, expectStatus: 201);
    for (final (en, zh, kind) in rows) {
      await apiPost(
        '/admin/books/$bookId/units/${created['id']}/entries',
        token,
        {'en': en, 'zh': zh, 'kind': kind},
        expectStatus: 201,
      );
    }
  }

  final words = [for (final (en, zh) in _longWords) (en, zh, 'word')];
  await unit('背诵版单元', [
    ...words,
    (_phrase.$1, _phrase.$2, 'phrase'),
    ..._excluded,
  ]);
  await unit('单词表但不够', [...words, ..._excluded]);
  return title;
}

Future<Map<String, dynamic>> _tempStudent([String? nickname]) async {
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

/// 词块上的文字完整显示在给定宽度内。
void _expectFits(WidgetTester tester, String text) {
  final label = tester.widget<BlastTargetLabel>(
    find.widgetWithText(BlastTargetLabel, text).first,
  );
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text).first, matching: find.byType(RichText)),
  );
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$text 被截断');
  final tops = <int>{};
  for (final token in RegExp(r'\S+').allMatches(text)) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: token.start, extentOffset: token.end),
    );
    expect(boxes.map((b) => b.top.round()).toSet(), hasLength(1),
        reason: '${token[0]} 从中间断开');
    for (final box in boxes) {
      expect(box.left, greaterThanOrEqualTo(-0.5), reason: text);
      expect(box.right, lessThanOrEqualTo(label.width + 0.5), reason: text);
      tops.add(box.top.round());
    }
  }
  final lines = tops.length;
  expect(lines, lessThanOrEqualTo(text.contains(' ') ? 2 : 1), reason: text);
}

double _fontOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text).first).style!.fontSize!;

void main() {
  ensureUiTestBinding();

  testWidgets('词块文字放得下不缩，放不下缩小且完整显示', (tester) async {
    Future<void> show(String text) => tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: BlastTargetLabel(text: text, width: 100, fontSize: 10),
            ),
          ),
        );

    await show('cat');
    expect(_fontOf(tester, 'cat'), 10);
    _expectFits(tester, 'cat');

    await show('misunderstanding');
    expect(_fontOf(tester, 'misunderstanding'), lessThan(10));
    _expectFits(tester, 'misunderstanding');

    const phrase = 'science museums';
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: BlastTargetLabel(text: phrase, width: 100, fontSize: 12),
        ),
      ),
    );
    expect(_fontOf(tester, phrase), 12);
    _expectFits(tester, phrase);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(phrase), matching: find.byType(RichText)),
    );
    double top(int at) => paragraph
        .getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1))
        .first
        .top;
    expect(top(6), top(0), reason: '单词不应从中间断开');
    expect(top(8), greaterThan(top(0)), reason: '短语应在空格处换行');
    expect(top(14), top(8), reason: '单词不应从中间断开');
  });

  testWidgets('星词突击按可用短词数量选词集，长词完整显示', (tester) async {
    final title = await _createBlastBook();
    await loginAsStudent(tester);
    await openTab(tester, '游戏');
    await tapVisible(tester, find.text('星词突击'));
    await pumpUntil(tester, find.text('更换'));
    final before = find.textContaining('个可用单词');
    final selectedBefore = tester.widget<Text>(before).data;

    await tapVisible(tester, find.text('更换'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    expect(find.text('选择词集'), findsOneWidget);
    expect(find.text('只列出至少有 8 个短词的词集，句子和长短语不计入'), findsOneWidget);
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('搜索书名或单元'));
    expect(tester.widget<Text>(before).data, selectedBefore);

    await tapVisible(tester, find.text('更换'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    await tester.enterText(find.byType(TextField).hitTestable().last, title);
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(tester, find.widgetWithText(ListTile, '背诵版单元'));
    expect(find.text('单词表但不够'), findsNothing);
    await tapVisible(tester, find.widgetWithText(ListTile, '背诵版单元'));
    await pumpUntilGone(tester, find.text('搜索书名或单元'));
    expect(find.textContaining('背诵版单元'), findsWidgets);
    expect(find.textContaining('· 8 个可用单词'), findsOneWidget);

    await tapVisible(tester, find.text('去组队'));
    await tapVisible(tester, find.text('开始游戏'));
    await pumpUntil(tester, find.byType(BlastGamePage));
    final game = tester.widget<BlastGamePage>(find.byType(BlastGamePage));
    expect(
      game.words.map((w) => w.en).toSet(),
      {for (final (en, _) in _longWords) en, _phrase.$1},
    );
    await pumpUntil(tester, find.byType(BlastTargetLabel));
    final shown = tester
        .widgetList<BlastTargetLabel>(find.byType(BlastTargetLabel))
        .map((l) => l.text)
        .toSet();
    for (final text in shown) {
      _expectFits(tester, text);
    }
    final long = shown.firstWhere((t) => !t.contains(' '));
    expect(_fontOf(tester, long), lessThan(112 * 0.145));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('没有够 8 个短词的词集时星词突击提示空态', (tester) async {
    final account = await _tempStudent();
    addTearDown(() => setApiEmpty('/books', false));
    await setApiEmpty('/books', true);
    await loginAsStudentAccount(
      tester,
      username: account['username'] as String,
      password: account['password'] as String,
    );
    await openTab(tester, '游戏');
    await tapVisible(tester, find.text('星词突击'));
    await pumpUntil(tester, find.text('暂无可用词集'));
    await tapVisible(tester, find.text('更换'));
    await pumpUntil(tester, find.text('暂无可用词集，需要至少 8 个短词'));
    expect(find.text('搜索书名或单元'), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('同一条录音已被点评时提示不重复加分，重录后可再点评', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await _tempStudent('UI重评$stamp');
    final nickname = account['nickname'] as String;
    final student = await apiLogin(account['username'] as String);
    final studentToken = student['access_token'] as String;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final teacher = await apiLogin(teacherUser);
    final title = 'UI重评-$stamp';
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          {'en': 'cat', 'zh': '猫'},
        ],
        'recipients': [
          {
            'student_id': account['id'],
            'modes': ['speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(adminToken, hwId));
    Future<int> record(int score) async => (await apiUploadSpeak(
          token: studentToken,
          homeworkId: hwId,
          word: 'cat',
          wordZh: '猫',
          aiScore: score,
        ))['id'] as int;
    Future<int> points() async =>
        (await apiGet('/auth/me', studentToken))['points'] as int;

    final reviewId = await record(80);
    final start = await points();

    Future<void> openReview() async {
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
      await tapVisible(tester, find.text(nickname));
      await tapVisible(tester, find.textContaining('cat · 猫'));
      await pumpUntil(tester, find.text('听录音点评'));
    }

    await openReview();
    await apiPost('/teacher/reviews/$reviewId', adminToken, {
      'comment': '先到的点评',
      'points_delta': 3,
    });
    await tester.enterText(find.byType(TextField).last, '后到的点评');
    await scrollTo(tester, find.text('提交点评'));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.text('这条录音已经点评过了，积分没有重复变动'));
    expect(find.text('点评详情'), findsOneWidget);
    expect(find.text('提交点评'), findsNothing);
    expect(find.text('先到的点评'), findsOneWidget);
    expect(await points(), start + 3);

    expect(await record(90), reviewId);
    await openReview();
    await scrollTo(tester, find.text('提交点评'));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.textContaining('已提交对 $nickname 的点评'));
    expect(await points(), start + 8);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
