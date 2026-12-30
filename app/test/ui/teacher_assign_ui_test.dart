import 'dart:async';

import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/services/account_scope.dart';
import 'package:cici_english_app/pages/teacher/teacher_homework_page.dart';
import 'package:cici_english_app/services/teacher_homework_service.dart';
import 'package:cici_english_app/services/user_directory_service.dart';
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

  testWidgets('名册没缓存时加载失败：先转圈再报错，重试后显示学生', (tester) async {
    final studentId = await _studentId(studentUser);
    await loginAsTeacher(tester);
    expect(UserDirectoryService.instance.cachedDirectory, isNull,
        reason: '前置条件：名册还没缓存');
    addTearDown(() => setApiDelay('/users/directory', 0));
    addTearDown(() => setApiFailure('/users/directory', 0));
    await setApiDelay('/users/directory', 1500);
    await setApiFailure('/users/directory', 503);

    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('选择学生'));
    expect(_inAssign(find.byType(CircularProgressIndicator)), findsOneWidget,
        reason: '没缓存时应先转圈');
    await pumpUntil(tester, _inAssign(find.text('学生列表加载失败')));
    expect(_inAssign(find.byType(CircularProgressIndicator)), findsNothing);
    expect(_studentCell(studentId), findsNothing);

    await setApiFailure('/users/directory', 0);
    await setApiDelay('/users/directory', 0);
    await tapVisible(tester, _inAssign(find.widgetWithText(TextButton, '重试')));
    await pumpUntil(tester, _studentCell(studentId));
    expect(find.text('学生列表加载失败'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('词集加载失败时显示错误，重试成功后可以选词集', (tester) async {
    await loginAsTeacher(tester);
    addTearDown(() => setApiDelay('/books', 0));
    addTearDown(() => setApiFailure('/books', 0));
    await setApiDelay('/books', 1500);
    await setApiFailure('/books', 503);

    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, _inAssign(find.text('正在加载词集…')));
    await pumpUntil(tester, _inAssign(find.text('词集加载失败')));
    expect(find.text('正在加载词集…'), findsNothing);
    expect(find.text('暂无可用词集'), findsNothing);
    await tester.tap(find.text('词集加载失败'));
    await pumpCycle(tester);
    expect(find.text('搜索书名或单元'), findsNothing);

    final retry = find.byKey(const ValueKey('assign-word-sets-retry'));
    await tapVisible(tester, retry);
    await pumpUntil(tester, _inAssign(find.text('正在加载词集…')));
    expect(retry, findsNothing);
    await pumpUntil(tester, _inAssign(find.text('词集加载失败')));

    await setApiFailure('/books', 0);
    await setApiDelay('/books', 0);
    await tapVisible(tester, retry);
    await pumpUntil(tester, _inAssign(find.text('点此选择词集')));
    expect(find.text('词集加载失败'), findsNothing);
    expect(retry, findsNothing);
    await tapVisible(tester, find.text('点此选择词集'));
    await pumpUntil(tester, find.text('搜索书名或单元'));
    await dismissModal(tester);
    await pumpUntilGone(tester, find.text('搜索书名或单元'));
    expect(find.text('点此选择词集'), findsOneWidget);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('没有可选词集时显示空态', (tester) async {
    await loginAsTeacher(tester);
    for (final path in ['/books', '/teacher/word-sets']) {
      addTearDown(() => setApiEmpty(path, false));
      await setApiEmpty(path, true);
    }
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, _inAssign(find.text('暂无可用词集')));
    expect(find.text('可先在「我的 → 词集管理」里新建词集'), findsOneWidget);
    expect(find.text('正在加载词集…'), findsNothing);
    expect(find.text('词集加载失败'), findsNothing);
    expect(find.byKey(const ValueKey('assign-word-sets-retry')), findsNothing);
    await tester.tap(find.text('暂无可用词集'));
    await pumpCycle(tester);
    expect(find.text('搜索书名或单元'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('词集有缓存时刷新失败：保留已有词集', (tester) async {
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, find.text('点此选择词集'));
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));

    addTearDown(() => setApiFailure('/books', 0));
    await setApiFailure('/books', 503);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, _inAssign(find.text('点此选择词集')));
    for (var i = 0; i < 12; i++) {
      await pumpCycle(tester);
    }
    expect(_inAssign(find.text('点此选择词集')), findsOneWidget);
    expect(find.text('词集加载失败'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('换老师账号后布置页看不到上一个老师的词集', (tester) async {
    final other = await _createTeacher();
    await loginAsTeacher(tester);
    await tapVisible(tester, find.text('布置'));
    await pumpUntil(tester, _inAssign(find.text('点此选择词集')));
    expect(_hasSeedTeacherSet(), isTrue, reason: '前置条件：A 已加载自己的词集');
    await goBack(tester);
    await pumpUntil(tester, find.text('布置'));
    await logoutFromMine(tester);

    await agreeAndLogin(
      tester,
      username: other['username']!,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('布置'));
    await _expectNoPreviousTeacherSets(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('上一个老师的词集在退出后才返回，新老师刷新失败也看不到', (tester) async {
    final other = await _createTeacher();
    await loginAsTeacher(tester);
    addTearDown(() async {
      await setApiDelay('/books', 0);
      await setApiDelay('/teacher/word-sets', 0);
    });

    const slowMs = 8000;
    await setApiDelay('/books', slowMs);
    await setApiDelay('/teacher/word-sets', slowMs);

    // 只留这一条在途请求；退出前不要取消延迟，确保响应一定在退出之后才回来。
    bool? lateResult;
    unawaited(
      TeacherHomeworkService.instance.loadAssignableWordSets().then((ok) {
        lateResult = ok;
      }),
    );
    for (var i = 0; i < 30; i++) {
      await pumpCycle(tester);
      if (lateResult != null) break;
    }
    expect(lateResult, isNull, reason: '延迟未结束前不应返回');

    await logoutFromMine(tester);
    expect(AccountScope.owner, isNull);
    expect(lateResult, isNull, reason: '已退出但 A 的响应仍应挂着');

    await agreeAndLogin(
      tester,
      username: other['username']!,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('布置'));

    final waitSteps = (slowMs + 4000) ~/ 120;
    for (var i = 0; i < waitSteps && lateResult == null; i++) {
      await pumpCycle(tester);
    }
    expect(lateResult, isNotNull, reason: 'A 的迟到请求应已结束（服务端 token 未因本机退出作废）');
    expect(lateResult, isFalse, reason: '迟到的词集结果应被丢弃');
    await setApiDelay('/books', 0);
    await setApiDelay('/teacher/word-sets', 0);
    await _expectNoPreviousTeacherSets(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('名册有缓存时后台刷新失败：学生和勾选都留着，不报错不转圈', (tester) async {
    final studentId = await _studentId(studentUser);
    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await searchRoster(tester, studentNickname);
    await tapVisible(tester, find.text('全选学生'));
    await pumpUntil(tester, find.textContaining('已选'));

    addTearDown(() => setApiDelay('/users/directory', 0));
    addTearDown(() => setApiFailure('/users/directory', 0));
    await setApiDelay('/users/directory', 1500);
    await setApiFailure('/users/directory', 503);
    await _tapRosterAssign(tester);
    await pumpUntil(tester, find.text('选择学生'));
    await pumpUntil(
      tester,
      _studentCell(studentId),
      timeout: const Duration(seconds: 2),
    );
    expect(_studentCellSelected(tester, studentId), isTrue);

    // 等注入失败的那次后台刷新返回。
    for (var i = 0; i < 3000 ~/ 120; i++) {
      await pumpCycle(tester);
    }
    expect(_studentCell(studentId), findsWidgets, reason: '刷新失败把已显示的学生清掉了');
    expect(_studentCellSelected(tester, studentId), isTrue,
        reason: '刷新失败把勾选清掉了');
    expect(find.text('学生列表加载失败'), findsNothing);
    expect(_inAssign(find.byType(CircularProgressIndicator)), findsNothing);

    await setApiFailure('/users/directory', 0);
    await setApiDelay('/users/directory', 0);
    await goBack(tester);
    await pumpUntil(tester, find.text('全选学生'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('用户页改名分组后进布置页立刻显示新名字', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final oldName = 'UI改名前-$stamp';
    final newName = 'UI改名后-$stamp';
    final studentId = await _studentId(studentUser);
    await _createTeacherGroup(oldName);
    addTearDown(() => _deleteTeacherGroup(teacherUser, oldName));
    addTearDown(() => _deleteTeacherGroup(teacherUser, newName));
    addTearDown(() => setApiDelay('/teacher/groups', 0));

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await _openGroupAction(tester, oldName, '重命名');
    await pumpUntil(tester, find.text('重命名分组'));
    await tester.enterText(find.byType(TextField).last, newName);
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '确定'));
    await pumpUntil(tester, find.text('已重命名'));

    await _openAssignWhileGroupsSlow(tester, studentId);
    expect(_inAssign(find.text('$newName · 0')), findsOneWidget,
        reason: '布置页没显示改名后的分组');
    expect(_inAssign(find.textContaining('$oldName ·')), findsNothing,
        reason: '布置页还显示旧分组名');
    await _leaveAssignWhileGroupsSlow(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('用户页删除分组后进布置页立刻不显示该分组', (tester) async {
    final name = 'UI删组-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final studentId = await _studentId(studentUser);
    await _createTeacherGroup(name);
    addTearDown(() => _deleteTeacherGroup(teacherUser, name));
    addTearDown(() => setApiDelay('/teacher/groups', 0));

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await _openGroupAction(tester, name, '删除分组');
    await pumpUntil(tester, find.textContaining('确定删除「$name」'));
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '删除'));
    await pumpUntil(tester, find.text('已删除分组'));

    await _openAssignWhileGroupsSlow(tester, studentId);
    for (var i = 0; i < 8; i++) {
      await pumpCycle(tester);
      expect(_inAssign(find.textContaining('$name ·')), findsNothing,
          reason: '删掉的分组还显示在布置页');
    }
    await _leaveAssignWhileGroupsSlow(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('用户页改组员后进布置页立刻显示新人数', (tester) async {
    final name = 'UI改组员-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final studentId = await _studentId(studentUser);
    await _createTeacherGroup(name);
    addTearDown(() => _deleteTeacherGroup(teacherUser, name));
    addTearDown(() => setApiDelay('/teacher/groups', 0));

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await _openGroupAction(tester, name, '管理组员');
    await pumpUntil(tester, find.text('管理「$name」组员'));
    final sheet = find.byType(DraggableScrollableSheet);
    await tester.enterText(
      find.descendant(of: sheet, matching: find.byType(TextField)),
      studentNickname,
    );
    await tester.pump();
    await tapVisible(
      tester,
      find.descendant(of: sheet, matching: rosterName(studentNickname)),
    );
    await tapVisible(tester, find.widgetWithText(FilledButton, '完成(1)'));
    await pumpUntil(tester, find.text('组员已更新'));

    await _openAssignWhileGroupsSlow(tester, studentId);
    expect(_inAssign(find.text('$name · 1')), findsOneWidget,
        reason: '布置页分组人数没变成新人数');
    expect(_inAssign(find.text('$name · 0')), findsNothing);
    await _leaveAssignWhileGroupsSlow(tester);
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

bool _hasSeedTeacherSet() => TeacherHomeworkService.instance
    .assignableWordSets()
    .any((s) => s.title == seedTeacherWordSet);

/// 新老师刷新词集失败时只看到错误；重试成功后列表里也没有上一个老师的词集。
Future<void> _expectNoPreviousTeacherSets(WidgetTester tester) async {
  addTearDown(() => setApiFailure('/books', 0));
  await setApiFailure('/books', 503);
  await tapVisible(tester, find.text('布置'));
  await pumpUntil(tester, _inAssign(find.text('词集加载失败')));
  expect(_inAssign(find.text('点此选择词集')), findsNothing);
  expect(TeacherHomeworkService.instance.assignableWordSets(), isEmpty);

  await setApiFailure('/books', 0);
  await tapVisible(tester, find.byKey(const ValueKey('assign-word-sets-retry')));
  await pumpUntil(tester, _inAssign(find.text('点此选择词集')));
  expect(_hasSeedTeacherSet(), isFalse);
  await goBack(tester);
  await pumpUntil(tester, find.text('布置'));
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

/// 用户页分组标题右侧「更多」→ 分组操作里的 [action]。
Future<void> _openGroupAction(
  WidgetTester tester,
  String name,
  String action,
) async {
  final title = find.textContaining('$name ·');
  await pumpUntil(tester, find.text('搜索昵称 / 手机号'));
  await pumpUntilGone(tester, find.byType(LinearProgressIndicator));
  await scrollTo(tester, title);
  await pumpUntil(tester, title);
  final titleY = tester.getCenter(title.first).dy;
  final icons = find.byIcon(Icons.more_horiz_rounded);
  expect(icons, findsWidgets);
  var chosen = 0;
  var best = double.infinity;
  for (var i = 0; i < icons.evaluate().length; i++) {
    final dy = (tester.getCenter(icons.at(i)).dy - titleY).abs();
    if (dy < best) {
      best = dy;
      chosen = i;
    }
  }
  expect(best, lessThan(40), reason: '找不到分组 $name 的更多按钮');
  await tester.tap(icons.at(chosen));
  await tester.pump();
  await pumpUntil(tester, find.text('分组操作'));
  await tapVisible(tester, find.text(action));
}

/// 用户页勾上测试学生，把分组接口拖慢后进布置页：此时布置页的分组只能来自缓存。
Future<void> _openAssignWhileGroupsSlow(
  WidgetTester tester,
  String studentId,
) async {
  await searchRoster(tester, studentNickname);
  await tapVisible(tester, find.text('全选学生'));
  await pumpUntil(tester, find.textContaining('已选'));
  await setApiDelay('/teacher/groups', _slowMs);
  await _tapRosterAssign(tester);
  await pumpUntil(tester, find.text('选择学生'));
  await pumpUntil(
    tester,
    _studentCell(studentId),
    timeout: const Duration(seconds: 2),
  );
}

Future<void> _leaveAssignWhileGroupsSlow(WidgetTester tester) async {
  await setApiDelay('/teacher/groups', 0);
  await _waitSlowRequest(tester);
  await goBack(tester);
  await pumpUntil(tester, find.text('全选学生'));
}

Future<void> _createTeacherGroup(String name) async {
  final teacher = await apiLogin(teacherUser);
  await apiPost(
    '/teacher/groups',
    teacher['access_token'] as String,
    {'name': name, 'member_ids': <int>[]},
    expectStatus: 201,
  );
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
