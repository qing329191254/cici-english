import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/pages/teacher/teacher_homework_page.dart';
import 'package:cici_english_app/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('布置页学生列表不等词集接口', (tester) async {
    final studentId = await _studentId(studentUser);
    await loginAsTeacher(tester);
    await setApiDelay('/books', _slowMs);
    addTearDown(() => setApiDelay('/books', 0));

    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('布置作业'));
    await pumpUntil(
      tester,
      _studentCell(studentId),
      timeout: const Duration(seconds: 3),
    );
    expect(find.text(studentNickname), findsWidgets);
    expect(find.text('学生列表加载失败'), findsNothing);
    await setApiDelay('/books', 0);
    await _waitSlowRequest(tester);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('从用户页进布置页，名册接口慢也直接显示学生不转圈', (tester) async {
    final studentId = await _studentId(studentUser);
    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await searchRoster(tester, studentNickname);
    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));

    await setApiDelay('/users/directory', _slowMs);
    addTearDown(() => setApiDelay('/users/directory', 0));
    await _tapRosterAssign(tester);
    await pumpUntil(tester, find.text('选择学生'));
    await pumpUntil(
      tester,
      _studentCell(studentId),
      timeout: const Duration(seconds: 2),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_studentCellSelected(tester, studentId), isTrue,
        reason: '从用户页勾选的学生进来应已选中');
    await setApiDelay('/users/directory', 0);
    await _waitSlowRequest(tester);
    await goBack(tester);
    await pumpUntil(tester, find.text('全选学生'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('新建分组后进布置页立刻按新分组显示', (tester) async {
    final name = 'UI布置组-${DateTime.now().millisecondsSinceEpoch % 100000}';
    addTearDown(() => _deleteTeacherGroup(teacherUser, name));
    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await pumpUntil(tester, find.text('搜索昵称 / 手机号'));
    await tester.tap(find.byTooltip('新建分组'));
    await pumpUntil(tester, find.text('新建分组'));
    await tester.enterText(find.byType(TextField).last, name);
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '确定'));
    await pumpUntil(tester, find.text('已创建「$name」'));
    if (hasFinder(find.textContaining('管理「$name」组员'))) {
      await tapVisible(tester, find.widgetWithText(FilledButton, '完成(0)'));
      await pumpUntilGone(tester, find.textContaining('管理「$name」组员'));
    }
    await searchRoster(tester, studentNickname);
    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));

    await setApiDelay('/teacher/groups', _slowMs);
    addTearDown(() => setApiDelay('/teacher/groups', 0));
    await _tapRosterAssign(tester);
    await pumpUntil(tester, find.text('选择学生'));
    await pumpUntil(
      tester,
      _inAssign(find.text('$name · 0')),
      timeout: const Duration(seconds: 2),
    );
    await setApiDelay('/teacher/groups', 0);
    await _waitSlowRequest(tester);
    await goBack(tester);
    await pumpUntil(tester, find.text('全选学生'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('换老师账号后布置页不显示上一个老师的分组', (tester) async {
    final name = 'UI别人的组-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final teacher = await apiLogin(teacherUser);
    await apiPost(
      '/teacher/groups',
      teacher['access_token'] as String,
      {'name': name, 'member_ids': <int>[]},
      expectStatus: 201,
    );
    addTearDown(() => _deleteTeacherGroup(teacherUser, name));
    final other = await _createTeacher();
    final studentId = await _studentId(studentUser);

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await pumpUntil(tester, find.textContaining('$name ·'));
    await logoutFromMine(tester);
    // 不走 launchLoggedOutApp：它会清内存缓存，测不到换号残留。
    await agreeAndLogin(
      tester,
      username: other['username']!,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('布置'));

    await setApiDelay('/teacher/groups', _slowMs);
    addTearDown(() => setApiDelay('/teacher/groups', 0));
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('选择学生'));
    for (var i = 0; i < 16; i++) {
      await pumpCycle(tester);
      expect(_inAssign(find.textContaining('$name ·')), findsNothing,
          reason: '新老师看到了上一个老师的分组');
    }
    await pumpUntil(tester, _studentCell(studentId));
    expect(_inAssign(find.textContaining('$name ·')), findsNothing);
    await setApiDelay('/teacher/groups', 0);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('布置页学生名字长短不一也是等宽三列', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    final created = [
      await apiCreateStudent(nickname: '甲$stamp'),
      await apiCreateStudent(nickname: 'UI名字特别特别特别长的同学$stamp'),
      await apiCreateStudent(nickname: '乙中$stamp'),
    ];
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('选择学生'));
    for (final s in created) {
      await pumpUntil(tester, _studentCell('${s['id']}'));
    }

    final cells = find.byWidgetPredicate((w) {
      final key = w.key;
      return key is ValueKey<String> && key.value.startsWith('assign-student-');
    });
    final rects = [
      for (var i = 0; i < cells.evaluate().length; i++) tester.getRect(cells.at(i)),
    ];
    expect(rects.length, greaterThanOrEqualTo(3));
    final width = rects.first.width;
    final height = rects.first.height;
    for (final r in rects) {
      expect(r.width, closeTo(width, 0.5), reason: '学生格子宽度不一致');
      expect(r.height, closeTo(height, 0.5), reason: '长名字把格子撑高了');
    }
    final lefts = <int>{for (final r in rects) r.left.round()};
    expect(lefts.length, 3, reason: '列没对齐：出现了 ${lefts.length} 种起始位置');
    final perRow = <int, int>{};
    for (final r in rects) {
      perRow.update(r.top.round(), (n) => n + 1, ifAbsent: () => 1);
    }
    expect(perRow.values.every((n) => n <= 3), isTrue);
    expect(perRow.values.any((n) => n == 3), isTrue);
    expect(_inAssign(find.textContaining('$studentNickname · ')), findsNothing,
        reason: '布置页学生格子不再显示积分');
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('布置成功回到用户页：搜索框不抢焦点，能看到成功提示', (tester) async {
    final title = 'UI焦点布置-${DateTime.now().millisecondsSinceEpoch % 100000}';
    // 多出来的进行中作业会把种子作业挤出老师首页预览，影响后面的用例。
    addTearDown(() => _deleteHomeworkByTitle(title));
    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await searchRoster(tester, studentNickname);
    expect(_searchFocused(tester), isTrue, reason: '前置条件：搜索框应已聚焦');

    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));
    await _tapRosterAssign(tester);
    await pumpUntil(tester, find.text('点此选择词集'));
    await tapVisible(tester, find.text('点此选择词集'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    await tester.enterText(find.byType(TextField).last, seedTeacherWordSet);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tapVisible(tester, find.widgetWithText(ListTile, seedTeacherWordSet));
    await pumpUntil(tester, find.text('作业标题（可选）'));
    await tester.enterText(find.byType(TextField).first, title);
    await tester.pump();
    await tapVisible(tester, find.widgetWithText(FilledButton, '布置作业'));

    await pumpUntil(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已布置「$title」'));
    expect(_searchFocused(tester), isFalse, reason: '返回后搜索框又抢了焦点，会弹键盘');
    expect(find.textContaining('已布置「$title」'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('键盘弹起时 Overlay 轻提示浮在键盘上方', (tester) async {
    await configurePhoneSurface(tester);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final dpr = tester.view.devicePixelRatio;
    const keyboard = 300.0;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * dpr);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();

    AppToast.show(ctx, '键盘上方的提示');
    await tester.pump();
    final screen = tester.getRect(find.byType(Overlay).first);
    final toast = tester.getRect(find.text('键盘上方的提示'));
    expect(toast.bottom, lessThan(screen.bottom - keyboard),
        reason: '轻提示被键盘挡住');
    await tester.pump(const Duration(seconds: 2));
  });
}

const _slowMs = 5000;

/// 被拖慢的请求要等它自己回来；带着本条用例的旧登录态落到下一条用例，会把那边踢回登录页。
Future<void> _waitSlowRequest(WidgetTester tester) async {
  for (var i = 0; i < _slowMs ~/ 120 + 5; i++) {
    await pumpCycle(tester);
  }
}

Finder _studentCell(String id) => find.byKey(ValueKey('assign-student-$id'));

Finder _inAssign(Finder finder) =>
    find.descendant(of: find.byType(AssignHomeworkPage), matching: finder);

bool _studentCellSelected(WidgetTester tester, String id) {
  return hasFinder(
    find.descendant(
      of: _studentCell(id),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.selected == true,
      ),
    ),
  );
}

/// 用户页底部勾选栏的「布置作业」。
Future<void> _tapRosterAssign(WidgetTester tester) async {
  await tapVisible(tester, find.text('布置作业'));
}

bool _searchFocused(WidgetTester tester) {
  final field = find.byWidgetPredicate(
    (w) => w is EditableText && w.controller.text == studentNickname,
  );
  expect(field, findsOneWidget);
  return tester.widget<EditableText>(field).focusNode.hasFocus;
}

Future<String> _studentId(String username) async {
  final session = await apiLogin(username);
  final me = await apiGet('/auth/me', session['access_token'] as String);
  return '${me['id']}';
}

Future<Map<String, String>> _createTeacher() async {
  final admin = await apiLogin('admin', password: 'test-only-pass');
  final stamp = DateTime.now().microsecondsSinceEpoch % 10000000;
  final username = '1997${stamp.toString().padLeft(7, '0')}';
  await apiPost(
    '/admin/users',
    admin['access_token'] as String,
    {
      'username': username,
      'password': demoPassword,
      'role': 'teacher',
      'nickname': 'UI老师$stamp',
    },
    expectStatus: 201,
  );
  return {'username': username};
}

Future<void> _deleteHomeworkByTitle(String title) async {
  final session = await apiLogin(teacherUser);
  final token = session['access_token'] as String;
  final listed = await apiGetJson(
    '/teacher/homework?status=active&q=${Uri.encodeQueryComponent(title)}',
    token,
  ) as Map<String, dynamic>;
  for (final row in (listed['items'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>()) {
    if (row['title'] != title) continue;
    await apiDeleteHomework(token, (row['id'] as num).toInt());
  }
}

Future<void> _deleteTeacherGroup(String username, String name) async {
  final session = await apiLogin(username);
  final token = session['access_token'] as String;
  final groups = await apiGetJson('/teacher/groups', token) as List<dynamic>;
  for (final row in groups.cast<Map<String, dynamic>>()) {
    if (row['name'] != name) continue;
    await http.delete(
      ApiConfig.uri('/teacher/groups/${row['id']}'),
      headers: {'Authorization': 'Bearer $token'},
    );
  }
}
