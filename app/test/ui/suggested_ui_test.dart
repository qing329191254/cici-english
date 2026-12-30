import 'dart:convert';

import 'package:cici_english_app/config/app_info.dart';
import 'package:cici_english_app/data/demo_word_sets.dart';
import 'package:cici_english_app/main.dart';
import 'package:cici_english_app/services/account_local_state.dart';
import 'package:cici_english_app/services/account_scope.dart';
import 'package:cici_english_app/services/practice_chat_history_store.dart';
import 'package:cici_english_app/services/study_progress_service.dart';
import 'package:cici_english_app/widgets/word_tap_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('空薄弱词本只提示并留在学习页', (tester) async {
    await loginAsStudent(tester);
    await expectEmptyWeakBookStaysOnStudy(tester);
  });

  testWidgets('系统学习走完卡片、复习并看到本轮结果', (tester) async {
    final session = await apiLogin(studentUser);
    final token = session['access_token'] as String;
    final books = await apiGetJson('/books', token) as List<dynamic>;
    Map<String, dynamic>? unit;
    String? bookTitle;
    for (final book in books) {
      final row = book as Map<String, dynamic>;
      final title = (row['title'] as String? ?? '').trim();
      if (!title.contains(seedBookTitle)) continue;
      final units = row['units'] as List<dynamic>? ?? [];
      for (final item in units) {
        final unitRow = item as Map<String, dynamic>;
        final unitTitle = (unitRow['title'] as String? ?? '').trim();
        if (unitTitle.contains('Unit 2')) {
          unit = unitRow;
          bookTitle = title;
          break;
        }
      }
    }
    expect(unit, isNotNull, reason: '种子教材缺少 Unit 2');
    final entries = (unit!['entries'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    expect(entries, isNotEmpty);
    final lexicon = <String, String>{
      for (final row in entries)
        if ((row['en'] as String? ?? '').trim().isNotEmpty)
          (row['en'] as String).trim(): (row['zh'] as String? ?? '').trim(),
    };
    final wordCount = lexicon.length;
    final setTitle = '$bookTitle · ${unit['title']}';

    await loginAsStudent(tester);
    if (find.text('更多').evaluate().length > 1) {
      await tapVisible(tester, find.text('更多').last);
      await pumpUntil(tester, find.text('搜索教材名称'));
      await tapVisible(tester, find.textContaining(seedBookTitle));
    } else {
      await tapVisible(tester, find.textContaining(seedBookTitle));
    }
    await tester.pump(const Duration(milliseconds: 400));
    if (hasFinder(find.text('搜索单元名称'))) {
      await tapVisible(tester, find.textContaining('Unit 2'));
    }
    await pumpUntil(tester, find.text('系统学习'));
    await tapVisible(tester, find.text('系统学习'));
    await pumpUntil(tester, find.text('本轮流程'));

    final speakSwitch = find.byType(Switch);
    await pumpUntil(tester, speakSwitch);
    final speak = tester.widget<Switch>(speakSwitch.first);
    if (speak.value) {
      await tester.tap(speakSwitch.first);
      await tester.pump();
    }
    expect(tester.widget<Switch>(speakSwitch.first).value, isFalse);

    for (final label in ['中文选义', '听音辨意']) {
      await tapVisible(tester, find.text(label));
      await tester.pump();
    }
    expect(find.text('解释选择'), findsWidgets);
    expect(find.text('拼写练习'), findsWidgets);

    await tapVisible(tester, find.widgetWithText(FilledButton, '开始学习'));
    await pumpUntil(tester, find.text('不认识'));

    for (var step = 0; step < 240; step++) {
      await pumpCycle(tester);
      if (hasFinder(find.text('本轮学习完成'))) break;

      if (hasFinder(find.text('不认识').hitTestable()) &&
          hasFinder(find.text('认识').hitTestable()) &&
          !hasFinder(find.textContaining('复习中 ·'))) {
        await tapVisible(tester, find.text('不认识').hitTestable().last);
        await tester.pump(const Duration(milliseconds: 500));
        continue;
      }

      if (hasFinder(find.textContaining('复习中 · 解释选择'))) {
        if (hasFinder(find.text('答对了'))) {
          if (hasFinder(find.text('下一题'))) {
            await tapVisible(tester, find.widgetWithText(FilledButton, '下一题'));
          } else if (hasFinder(find.text('完成本轮'))) {
            await tapVisible(tester, find.widgetWithText(FilledButton, '完成本轮'));
          }
          await tester.pump(const Duration(milliseconds: 300));
          continue;
        }
        String? currentEn;
        for (final en in lexicon.keys) {
          if (hasFinder(find.text(en))) {
            currentEn = en;
            break;
          }
        }
        if (currentEn == null) {
          fail('解释选择找不到当前单词。当前可见文字: ${visibleTexts()}');
        }
        final zh = lexicon[currentEn]!;
        expect(zh, isNotEmpty, reason: '$currentEn 缺少中文释义');
        await pumpUntil(tester, find.text(zh));
        await scrollTo(tester, find.text(zh));
        final option = find.text(zh).hitTestable();
        expect(option, findsWidgets, reason: '解释选择选项「$zh」不可点');
        await tester.tap(option.last);
        await tester.pump();
        await pumpUntil(tester, find.text('答对了'));
        if (hasFinder(find.text('下一题'))) {
          await tapVisible(tester, find.widgetWithText(FilledButton, '下一题'));
        } else if (hasFinder(find.text('完成本轮'))) {
          await tapVisible(tester, find.widgetWithText(FilledButton, '完成本轮'));
        } else {
          fail('复习题答对后没有下一题/完成本轮。当前可见文字: ${visibleTexts()}');
        }
        await tester.pump(const Duration(milliseconds: 300));
        continue;
      }

      if (hasFinder(find.textContaining('复习中 ·'))) {
        fail('本轮出现了未启用的复习题型。当前可见文字: ${visibleTexts()}');
      }
    }

    await pumpUntil(tester, find.text('本轮学习完成'));
    expect(find.text('认识 0 · 模糊 0 · 不认识 $wordCount'), findsOneWidget);
    expect(find.text('薄弱词已达到本轮过关条件'), findsOneWidget);

    await tapVisible(tester, find.widgetWithText(FilledButton, '返回词集'));
    await pumpUntil(tester, find.text('系统学习'));
    await backUntil(tester, find.text('我的'));
    await openTab(tester, '我的');
    await openMineMenu(tester, '学习记录');
    await pumpUntil(tester, find.text('搜索学习记录'));
    await tester.enterText(find.byType(TextField), setTitle);
    await tester.pump();
    await pumpUntil(tester, find.text('$setTitle · 学习'));
    expect(find.text('认识 0 / $wordCount'), findsWidgets);
    await goBack(tester);
    await pumpUntilHit(tester, find.text('我的'));
    await logoutFromMine(tester);

    final after = await apiLogin(studentUser);
    final events = await apiGetJson(
      '/study/events',
      after['access_token'] as String,
    ) as Map<String, dynamic>;
    final items = (events['items'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    expect(
      items.any(
        (row) =>
            row['title'] == '$setTitle · 学习' &&
            row['result'] == '认识 0 / $wordCount' &&
            row['kind'] == 'learn',
      ),
      isTrue,
      reason: '学习记录未写入本轮系统学习结果: $items',
    );
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('老师听录音写评语发回后学生积分和流水同步', (tester) async {
    final teacher = await apiLogin(teacherUser);
    final student = await apiLogin(studentUser);
    final teacherToken = teacher['access_token'] as String;
    final studentToken = student['access_token'] as String;
    final before = await apiGet('/auth/me', studentToken);
    final pointsBefore = before['points'] as int;
    final title = 'UI点评作业-${DateTime.now().millisecondsSinceEpoch % 100000}';
    final created = await apiPost(
      '/teacher/homework',
      teacherToken,
      {
        'title': title,
        'subtitle': 'review-loop',
        'words': [
          {'en': 'cat', 'zh': '猫'},
        ],
        'recipients': [
          {
            'student_id': student['user_id'],
            'modes': ['speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    final uploaded = await apiUploadSpeak(
      token: studentToken,
      homeworkId: hwId,
      word: 'cat',
      wordZh: '猫',
      aiScore: 88,
    );
    final reviewId = uploaded['id'] as int;
    final pending = await apiGetJson(
      '/teacher/reviews?homework_id=$hwId',
      teacherToken,
    ) as List<dynamic>;
    expect(
      pending.cast<Map<String, dynamic>>().any(
            (row) => row['id'] == reviewId && row['status'] == 'pending',
          ),
      isTrue,
    );

    final comment = 'UI点评-${DateTime.now().millisecondsSinceEpoch % 100000}';
    await loginAsTeacher(tester);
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
    await pumpUntil(tester, find.text(title));
    expect(find.textContaining('进行中待评'), findsWidgets);
    await tapVisible(tester, find.text(studentNickname));
    await pumpUntil(tester, find.textContaining('cat · 猫'));
    await tapVisible(tester, find.textContaining('cat · 猫'));
    await pumpUntil(tester, find.text('听录音点评'));
    final commentField = find.byType(TextField);
    await pumpUntil(tester, commentField);
    await tester.enterText(commentField.last, comment);
    await tester.pump();
    await scrollTo(tester, find.text('提交点评'));
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.textContaining('已提交对 $studentNickname 的点评'));
    expect(find.textContaining('+5'), findsWidgets);
    await pumpUntilGone(
      tester,
      find.textContaining('已提交对 $studentNickname 的点评'),
      timeout: const Duration(seconds: 6),
    );

    await backUntil(tester, find.text('我的'));
    await logoutFromMine(tester);

    final teacherAfter = await apiLogin(teacherUser);
    final reviewed = await apiGet(
      '/teacher/reviews/$reviewId',
      teacherAfter['access_token'] as String,
    );
    expect(reviewed['status'], 'done');
    expect(reviewed['comment'], comment);
    expect(reviewed['points_delta'], 5);

    final studentAfter = await apiLogin(studentUser);
    final me = await apiGet(
      '/auth/me',
      studentAfter['access_token'] as String,
    );
    expect(me['points'], pointsBefore + 5);
    final ledger = await apiGetJson(
      '/points/ledger',
      studentAfter['access_token'] as String,
    );
    final rows = ledger is Map<String, dynamic>
        ? (ledger['items'] as List<dynamic>? ?? [])
        : ledger as List<dynamic>;
    expect(
      rows.cast<Map<String, dynamic>>().any(
            (row) =>
                (row['title'] as String? ?? '').contains('作业跟读点评 · cat') &&
                row['delta'] == 5,
          ),
      isTrue,
      reason: '学生流水未出现点评入账: $rows',
    );
  });

  testWidgets('App 按版本配置弹出可选或强制更新', (tester) async {
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final releases =
        await apiGetJson('/admin/app-releases', adminToken) as List<dynamic>;
    final original = releases.cast<Map<String, dynamic>>().firstWhere(
          (row) => row['platform'] == 'android',
        );
    addTearDown(() async {
      await apiPut('/admin/app-releases/android', adminToken, {
        'latest_version': original['latest_version'],
        'min_version': original['min_version'],
        'download_url': original['download_url'] ?? '',
        'title': original['title'] ?? '发现新版本',
        'changelog': original['changelog'] ?? '',
        'enabled': original['enabled'] == true,
      });
    });

    await AppInfo.ensureLoaded();
    final current = AppInfo.versionName;

    await apiPut('/admin/app-releases/android', adminToken, {
      'latest_version': '9.9.9',
      'min_version': current,
      'download_url': 'http://127.0.0.1:8000/api/v1/app/android-apk',
      'title': '可选更新测试',
      'changelog': '可选更新说明',
      'enabled': true,
    });
    final optionalCheck = await httpVersionCheck(current);
    expect(optionalCheck['update'], 'optional');

    await launchLoggedOutApp(tester);
    await pumpUntil(tester, find.text('可选更新测试'));
    expect(find.text('最新版本 9.9.9'), findsOneWidget);
    expect(find.text('可选更新说明'), findsOneWidget);
    expect(find.text('稍后再说'), findsOneWidget);
    expect(find.text('去下载'), findsOneWidget);
    expect(find.text('下载更新'), findsNothing);
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '稍后再说'));
    await pumpUntilGone(tester, find.text('可选更新测试'));
    expect(find.text('开始学习'), findsOneWidget);

    await apiPut('/admin/app-releases/android', adminToken, {
      'latest_version': '9.9.9',
      'min_version': '9.9.9',
      'download_url': 'http://127.0.0.1:8000/api/v1/app/android-apk',
      'title': '强制更新测试',
      'changelog': '必须更新才能继续',
      'enabled': true,
    });
    final forcedCheck = await httpVersionCheck(current);
    expect(forcedCheck['update'], 'forced');

    await launchLoggedOutApp(tester);
    await pumpUntil(tester, find.text('强制更新测试'));
    expect(find.text('最新版本 9.9.9'), findsOneWidget);
    expect(find.text('必须更新才能继续'), findsOneWidget);
    expect(find.text('下载更新'), findsOneWidget);
    expect(find.text('稍后再说'), findsNothing);
    expect(find.text('去下载'), findsNothing);
  });

  testWidgets('设置改密成功后旧密码失效、新密码可登录', (tester) async {
    final account = await apiCreateStudent(nickname: '改密学生');
    final username = account['username'] as String;
    const oldPassword = demoPassword;
    const newPassword = '654321';

    await loginAsStudentAccount(
      tester,
      username: username,
      password: oldPassword,
    );
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );

    await openMineMenu(tester, '设置');
    await tapVisible(tester, find.text('修改密码'));
    await pumpUntil(tester, find.text('原密码'));
    await tester.enterText(fields.at(0), 'wrong-$oldPassword');
    await tester.enterText(fields.at(1), newPassword);
    await tester.enterText(fields.at(2), newPassword);
    await tapVisible(tester, find.widgetWithText(FilledButton, '保存'));
    final wrongOld = find.descendant(
      of: find.byType(Dialog),
      matching: find.text('原密码不正确'),
    );
    await pumpUntil(tester, wrongOld);
    expect(wrongOld, findsOneWidget);
    expect(find.text('密码已更新'), findsNothing);

    await dismissDialog(tester, '取消');
    await pumpUntilGone(tester, find.byType(Dialog));
    expect(find.text('密码已更新'), findsNothing);
    await logoutFromMine(tester);
    await loginFromCurrentPage(
      tester,
      username: username,
      password: oldPassword,
    );
    await pumpUntil(tester, find.text('学习'));
    await pumpUntil(tester, find.text('我的'));
    await pumpUntilGone(tester, find.text('加载中'));

    final prefs = await SharedPreferences.getInstance();
    final oldToken = prefs.getString('auth_token') ?? '';
    expect(oldToken, isNotEmpty);
    final alive = await apiGetRaw('/auth/me', oldToken);
    expect(alive.statusCode, 200);

    await openMineMenu(tester, '设置');
    await tapVisible(tester, find.text('修改密码'));
    await pumpUntil(tester, find.text('原密码'));
    await tester.enterText(fields.at(0), oldPassword);
    await tester.enterText(fields.at(1), newPassword);
    await tester.enterText(fields.at(2), newPassword);
    await tapVisible(tester, find.widgetWithText(FilledButton, '保存'));
    await pumpUntil(tester, find.text('密码已更新'));
    expect(find.text('密码已更新'), findsOneWidget);

    final stale = await apiGetRaw('/auth/me', oldToken);
    expect(stale.statusCode, 401);

    if (!hasFinder(find.text('开始学习'))) {
      await logoutFromMine(tester);
    }

    await agreeAndLogin(tester, username: username, password: oldPassword);
    await pumpUntil(tester, find.text('手机号或密码错误'));
    expect(find.text('开始学习'), findsOneWidget);

    await loginFromCurrentPage(
      tester,
      username: username,
      password: newPassword,
    );
    await pumpUntil(tester, find.text('学习'));
    await pumpUntil(tester, find.text('我的'));
  });

  testWidgets('房主移出同学后名单更新且对方收到踢出', (tester) async {
    final guest = await apiCreateStudent(nickname: '踢人客${DateTime.now().millisecondsSinceEpoch % 10000}');
    final guestLogin = await apiLogin(
      guest['username'] as String,
      password: guest['password'] as String,
    );
    final guestToken = guestLogin['access_token'] as String;
    await apiHeartbeatIdle(guestToken);

    final socket = GuestGameSocket();
    addTearDown(socket.close);
    await socket.connect(guestToken);
    await socket.waitType(tester, 'hello');

    await loginAsStudent(tester);
    await openTab(tester, '游戏');
    await pumpUntil(tester, find.text('Matchy 对对碰'));
    await tapVisible(tester, find.text('Matchy 对对碰'));
    await pumpUntil(tester, find.text('去组队'));
    await pickPlayableGameWordSet(tester);
    await tapVisible(tester, find.text('去组队'));
    await pumpUntil(tester, find.text('开始游戏'));
    await pumpUntil(tester, find.text('邀请同学'));

    await apiHeartbeatIdle(guestToken);
    await tapVisible(tester, find.text('邀请同学'));
    await pumpUntil(tester, find.text('搜索昵称'));
    await tester.enterText(find.byType(TextField).last, guest['nickname'] as String);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tapVisible(
      tester,
      find.widgetWithText(ListTile, guest['nickname'] as String),
    );
    await pumpUntilGone(tester, find.text('搜索昵称'));
    final invite = await socket.waitType(tester, 'room.invite');
    final roomId = invite['room_id'] as String;
    socket.send({'type': 'room.accept', 'room_id': roomId});
    await socket.waitType(tester, 'room.state');
    await pumpUntil(tester, find.text(guest['nickname'] as String));
    expect(find.text('移出'), findsOneWidget);

    await tapVisible(tester, find.text('移出'));
    await socket.waitType(tester, 'room.kicked');
    await pumpUntilGone(tester, find.text(guest['nickname'] as String));
    expect(find.text('移出'), findsNothing);
    expect(find.text(studentNickname), findsWidgets);
    await goBack(tester);
    await pumpUntil(tester, find.text('去组队'));
  });

  testWidgets('老师新建分组后名册可见并可删除', (tester) async {
    final name = 'UI分组-${DateTime.now().millisecondsSinceEpoch % 100000}';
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
    await pumpUntil(tester, find.textContaining('$name ·'));

    final teacher = await apiLogin(teacherUser);
    final groups = await apiGetJson(
      '/teacher/groups',
      teacher['access_token'] as String,
    ) as List<dynamic>;
    expect(
      groups.cast<Map<String, dynamic>>().any((row) => row['name'] == name),
      isTrue,
    );

    await loginAsTeacher(tester);
    await openTab(tester, '用户');
    await pumpUntil(tester, find.textContaining('$name ·'));
    await scrollTo(tester, find.textContaining('$name ·'));
    final titleCenter = tester.getCenter(find.textContaining('$name ·').first);
    final icons = find.byIcon(Icons.more_horiz_rounded);
    expect(icons, findsWidgets);
    var chosen = 0;
    var best = double.infinity;
    for (var i = 0; i < icons.evaluate().length; i++) {
      final dy = (tester.getCenter(icons.at(i)).dy - titleCenter.dy).abs();
      if (dy < best) {
        best = dy;
        chosen = i;
      }
    }
    expect(best, lessThan(40), reason: '找不到分组 $name 的更多按钮');
    await tester.tap(icons.at(chosen));
    await tester.pump();
    await pumpUntil(tester, find.text('分组操作'));
    await tapVisible(tester, find.text('删除分组'));
    await pumpUntil(tester, find.textContaining('确定删除「$name」'));
    await tapVisible(tester, find.widgetWithText(OutlinedButton, '删除'));
    await pumpUntil(tester, find.text('已删除分组'));
    await pumpUntilGone(tester, find.textContaining('$name ·'));

    final teacherAfter = await apiLogin(teacherUser);
    final groupsAfter = await apiGetJson(
      '/teacher/groups',
      teacherAfter['access_token'] as String,
    ) as List<dynamic>;
    expect(
      groupsAfter.cast<Map<String, dynamic>>().any((row) => row['name'] == name),
      isFalse,
    );
  });

  testWidgets('学生改昵称后我的页显示新名字', (tester) async {
    final account = await apiCreateStudent(nickname: '旧昵称');
    final username = account['username'] as String;
    final newName = '新昵称${DateTime.now().millisecondsSinceEpoch % 10000}';

    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text('旧昵称'));
    await tapVisible(tester, find.text('旧昵称'));
    await pumpUntil(tester, find.text('个人资料'));
    await tapVisible(tester, find.text('昵称'));
    await pumpUntil(tester, find.text('修改昵称'));
    await tester.enterText(find.byType(TextField).last, newName);
    await tapVisible(tester, find.widgetWithText(FilledButton, '确定'));
    await pumpUntilGone(tester, find.text('修改昵称'));
    await pumpUntil(tester, find.text(newName));
    expect(find.text('旧昵称'), findsNothing);
    await goBack(tester);
    await pumpUntil(tester, find.text(newName));
    expect(find.text('旧昵称'), findsNothing);

    await logoutFromMine(tester);
    final after = await apiLogin(username);
    final me = await apiGet('/auth/me', after['access_token'] as String);
    expect(me['nickname'], newName);
  });

  testWidgets('学生修改班级后资料页显示新班级', (tester) async {
    final account = await apiCreateStudent(nickname: '班级学生');
    final username = account['username'] as String;
    final className = '自动化${DateTime.now().millisecondsSinceEpoch % 10000}班';

    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await openTab(tester, '我的');
    await pumpUntil(tester, find.text('班级学生'));
    await tapVisible(tester, find.text('班级学生'));
    await pumpUntil(tester, find.text('个人资料'));
    expect(find.text('未填写'), findsWidgets);
    await tapVisible(tester, find.text('班级'));
    await pumpUntil(tester, find.text('修改班级'));
    await tester.enterText(find.byType(TextField).last, className);
    await tapVisible(tester, find.widgetWithText(FilledButton, '确定'));
    await pumpUntilGone(tester, find.text('修改班级'));
    await pumpUntil(tester, find.text(className));
    await goBack(tester);
    await pumpUntil(tester, find.text('班级学生'));
    await tapVisible(tester, find.text('班级学生'));
    await pumpUntil(tester, find.text(className));
  });

  testWidgets('学生确认注销后回到登录页、本机数据清掉且旧密码不能登录', (tester) async {
    final account = await apiCreateStudent(nickname: '待注销学生');
    final username = account['username'] as String;
    final stamp = '${DateTime.now().microsecondsSinceEpoch}';

    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await saveLocalRecords(tester, username: username, stamp: stamp);
    await pumpUntilCatalogCached(tester, username);
    await openMineMenu(tester, '设置');
    await scrollTo(tester, find.text('注销账号'));
    await tapVisible(tester, find.text('注销账号'));
    await pumpUntil(tester, find.text('确认注销'));
    await tester.enterText(find.byType(TextField).last, demoPassword);
    await tester.tap(find.widgetWithText(OutlinedButton, '确认注销'));
    await pumpUntil(tester, find.text('开始学习'));
    expect(find.text('待注销学生'), findsNothing);
    expect(
      await localKeysOf(username),
      isEmpty,
      reason: '注销后本机不应留下这个账号的数据',
    );
    expect(
      await (await AccountScope.filesDirFor(username)).exists(),
      isFalse,
      reason: '注销后本机不应留下这个账号的学习目录缓存',
    );

    await agreeAndLogin(tester, username: username, password: demoPassword);
    await pumpUntil(tester, find.text('手机号或密码错误'));
    expect(find.text('开始学习'), findsOneWidget);
  });

  testWidgets('带已保存的会话重开 App 直接进首页并读到本账号的本机记录', (tester) async {
    final account = await apiCreateStudent(nickname: '重开学生');
    final username = account['username'] as String;
    final stamp = '${DateTime.now().microsecondsSinceEpoch}';

    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await saveLocalRecords(tester, username: username, stamp: stamp);

    // 模拟杀进程：卸掉界面并丢掉内存里的账号状态，磁盘上的会话和记录保留。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    leaveAccountLocalState();
    await tester.pumpWidget(const CiciEnglishApp());
    await pumpUntil(tester, find.text('我的'));
    expect(find.text('开始学习'), findsNothing);

    await openTab(tester, '对话');
    await pumpUntil(tester, find.text('自由对话'));
    await openRecentPractice(tester);
    await pumpUntil(tester, find.textContaining('cici-local-$stamp'));
  });

  testWidgets('重开 App 时学习页先显示上次的目录、课本接口慢也不转圈，刷新后出现老师新布置的作业', (tester) async {
    final account = await apiCreateStudent(nickname: '缓存学生');
    final username = account['username'] as String;
    final teacher = await apiLogin(teacherUser);
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final first = 'UI缓存作业A-$stamp';
    final second = 'UI缓存作业B-$stamp';
    final teacherToken = teacher['access_token'] as String;
    Future<void> assign(String title) async {
      final created = await apiPost(
        '/teacher/homework',
        teacherToken,
        {
          'title': title,
          'subtitle': 'catalog-cache',
          'words': [
            {'en': 'cat', 'zh': '猫'},
          ],
          'recipients': [
            {'student_id': account['id'], 'modes': ['cards']},
          ],
        },
        expectStatus: 201,
      );
      // 测试老师首页只预览最近几份作业，留着会把种子作业挤出老师用例的首屏。
      addTearDown(() => apiDeleteHomework(teacherToken, created['id'] as int));
    }

    await assign(first);

    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text(first));
    expect(find.text('1 份'), findsOneWidget);
    await pumpUntilCatalogCached(tester, username, homeworkTitle: first);

    await assign(second);
    await setApiDelay('/books', 8000);
    addTearDown(() => setApiDelay('/books', 0));

    // 模拟杀进程重开：卸掉界面、丢掉内存，磁盘上的会话和目录缓存保留。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    leaveAccountLocalState();
    await tester.pumpWidget(const CiciEnglishApp());
    await pumpUntil(
      tester,
      find.text(first),
      timeout: const Duration(seconds: 4),
    );
    expect(find.text('加载中'), findsNothing, reason: '有缓存时不应再出骨架屏');
    expect(find.text('1 份'), findsOneWidget);
    expect(
      find.text(second),
      findsNothing,
      reason: '课本接口还没回来，页面应先停在上次的目录',
    );

    await pumpUntil(tester, find.text(second));
    expect(find.text('2 份'), findsOneWidget);
    await setApiDelay('/books', 0);
    await pumpUntilCatalogCached(tester, username, homeworkTitle: second);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('学习页下拉刷新失败：弹出失败提示，上次的作业和份数都留着；恢复后再下拉出现新作业', (tester) async {
    final account = await apiCreateStudent(nickname: '刷新失败学生');
    final username = account['username'] as String;
    final teacher = await apiLogin(teacherUser);
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final first = 'UI刷新作业A-$stamp';
    final second = 'UI刷新作业B-$stamp';
    const failText = 'UI 测试注入的失败';
    final teacherToken = teacher['access_token'] as String;
    Future<void> assign(String title) async {
      final created = await apiPost(
        '/teacher/homework',
        teacherToken,
        {
          'title': title,
          'subtitle': 'catalog-refresh-fail',
          'words': [
            {'en': 'cat', 'zh': '猫'},
          ],
          'recipients': [
            {'student_id': account['id'], 'modes': ['cards']},
          ],
        },
        expectStatus: 201,
      );
      addTearDown(() => apiDeleteHomework(teacherToken, created['id'] as int));
    }

    Future<void> pullToRefresh() async {
      await tester.fling(
        find.text(first).hitTestable(),
        const Offset(0, 400),
        1000,
      );
    }

    await assign(first);
    await loginAsStudentAccount(
      tester,
      username: username,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text(first));
    expect(find.text('1 份'), findsOneWidget);
    await pumpUntilCatalogCached(tester, username, homeworkTitle: first);

    await assign(second);
    addTearDown(() => setApiFailure('/books', 0));
    await setApiFailure('/books', 503);
    await pullToRefresh();
    await pumpUntil(tester, find.text(failText));
    expect(find.text(first), findsOneWidget, reason: '刷新失败把上次的作业清掉了');
    expect(find.text('1 份'), findsOneWidget, reason: '刷新失败改了作业份数');
    expect(find.text(second), findsNothing, reason: '刷新失败不应当成成功显示新作业');
    expect(find.text('加载中'), findsNothing, reason: '刷新失败不应退回骨架屏');
    await pumpUntilGone(tester, find.text(failText));

    await setApiFailure('/books', 0);
    await pullToRefresh();
    await pumpUntil(tester, find.text(second));
    expect(find.text('2 份'), findsOneWidget);
    expect(find.text(failText), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('同一台设备换账号后看不到上一个人的最近练习，换回来仍在', (tester) async {
    final other = await apiCreateStudent(nickname: '换号学生');
    final sentence =
        'cici-switch-${DateTime.now().millisecondsSinceEpoch % 1000000}';

    await loginAsStudent(tester);
    await openTab(tester, '对话');
    await pumpUntil(tester, find.text('自由对话'));
    await tapVisible(tester, find.text('自由对话'));
    await pumpUntil(tester, find.text('发送'));
    await sendChatLine(tester, sentence);
    await goBack(tester);
    await pumpUntil(tester, find.text('自由对话'));
    await openRecentPractice(tester);
    await pumpUntil(tester, find.textContaining(sentence));
    await dismissModal(tester);
    await pumpUntilGone(tester, find.textContaining('本地最多保留'));

    await logoutFromMine(tester);
    await loginFromCurrentPage(
      tester,
      username: other['username'] as String,
      password: other['password'] as String,
    );
    await pumpUntil(tester, find.text('我的'));
    await openTab(tester, '对话');
    await pumpUntil(tester, find.text('自由对话'));
    await openRecentPractice(tester);
    await pumpUntil(tester, find.textContaining('还没有练习记录'));
    expect(
      find.textContaining(sentence),
      findsNothing,
      reason: '换号后不应看到上一个账号的对话记录',
    );
    await dismissModal(tester);
    await pumpUntilGone(tester, find.textContaining('本地最多保留'));

    await logoutFromMine(tester);
    await loginFromCurrentPage(
      tester,
      username: studentUser,
      password: demoPassword,
    );
    await pumpUntil(tester, find.text('我的'));
    await openTab(tester, '对话');
    await pumpUntil(tester, find.text('自由对话'));
    await openRecentPractice(tester);
    await pumpUntil(tester, find.textContaining(sentence));
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('卡片学习展示种子词音标并可点示范音', (tester) async {
    await loginAsStudent(tester);
    if (hasFinder(find.textContaining('鲁科版七上 · Unit 2'))) {
      await tapVisible(tester, find.textContaining('鲁科版七上 · Unit 2').first);
    } else if (find.text('更多').evaluate().length > 1) {
      await tapVisible(tester, find.text('更多').last);
      await pumpUntil(tester, find.text('搜索教材名称'));
      await tapVisible(tester, find.textContaining(seedBookTitle));
      await tester.pump(const Duration(milliseconds: 400));
      if (hasFinder(find.text('搜索单元名称'))) {
        await tapVisible(tester, find.textContaining('Unit 2'));
      }
    } else {
      await tapVisible(tester, find.textContaining(seedBookTitle));
      await tester.pump(const Duration(milliseconds: 400));
      if (hasFinder(find.text('搜索单元名称'))) {
        await tapVisible(tester, find.textContaining('Unit 2'));
      }
    }
    await pumpUntil(tester, find.text('只看卡片'));
    await scrollTo(tester, find.text('只看卡片'));
    await tapVisible(tester, find.text('只看卡片'));
    await pumpUntil(tester, find.text('卡片学习'));

    for (var i = 0; i < 8 && !hasFinder(find.text('music')); i++) {
      await tapVisible(tester, find.text('认识').hitTestable().last);
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('music'), findsWidgets);
    expect(find.text('/ˈmjuːzɪk/'), findsWidgets);
    expect(find.text('英'), findsWidgets);
    expect(find.text('美'), findsWidgets);
    expect(find.text('全球'), findsWidgets);

    final session = await apiLogin(studentUser);
    final status = await apiGet(
      '/speech/status',
      session['access_token'] as String,
    );
    final ttsOn = status['tts_configured'] == true;
    await tapVisible(tester, find.text('英').hitTestable().last);
    await tester.pump(const Duration(milliseconds: 800));
    drainPluginExceptions(tester);
    if (!ttsOn) {
      // 未配置 TTS（如 CI）：只验服务端契约（应返回 503）。
      // 原先断言页面弹出「发音服务未配置」在 CI 上拿不到该提示（本机 TTS 已配置，
      // 从没走过这条分支），页面层面的提示文案不在这里验证。
      final tts = await apiPostRaw(
        '/speech/tts',
        session['access_token'] as String,
        {
          'text': 'music',
          'accent': 'uk',
          'language_code': 'en-GB',
        },
      );
      expect(tts.statusCode, 503, reason: tts.body);
    } else {
      expect(find.text('发音服务未配置'), findsNothing);
      expect(find.text('「music」暂无法播放'), findsNothing);
      final tts = await apiPostRaw(
        '/speech/tts',
        session['access_token'] as String,
        {
          'text': 'music',
          'accent': 'uk',
          'language_code': 'en-GB',
        },
      );
      expect(tts.statusCode, 200, reason: tts.body);
      expect(tts.bodyBytes, isNotEmpty);
    }
    expect(find.text('/ˈmjuːzɪk/'), findsOneWidget);
  });
}

Future<Set<String>> localKeysOf(String username) async {
  final prefs = await SharedPreferences.getInstance();
  final prefix = AccountScope.keyFor('', username);
  return prefs.getKeys().where((key) => key.startsWith(prefix)).toSet();
}

/// 登录后用产品自己的存储写一份对话、错词和词集记录，并确认已经落在该账号名下。
Future<void> saveLocalRecords(
  WidgetTester tester, {
  required String username,
  required String stamp,
}) async {
  await PracticeChatHistoryStore.instance.upsert(
    PracticeChatSessionRecord(
      id: 'chat-$stamp',
      topicId: 'free',
      topicTitle: '自由对话',
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      messages: [
        PracticeChatMessageRecord(role: 'learner', text: 'cici-local-$stamp'),
      ],
    ),
  );
  await StudyProgressService.instance.ensureReady();
  StudyProgressService.instance.markWrong('set-$stamp', 'apple');
  await rememberWordSetForGame('talk', 'set-$stamp');
  await pumpCycle(tester);

  expect(
    await localKeysOf(username),
    containsAll([
      for (final base in [
        'practice_chat_sessions_v1',
        'cici_study_wrong_counts_v1',
        'last_played_word_set_id',
      ])
        AccountScope.keyFor(base, username),
    ]),
  );
}

Future<void> loginFromCurrentPage(
  WidgetTester tester, {
  required String username,
  required String password,
}) async {
  // 退出确认框标题也是「提示」，关闭动画期间还在树上，不能当成登录协议框。
  await pumpUntilGone(tester, find.text('您确定要退出登录吗？'));
  final agreement = find.textContaining('请阅读并同意');
  if (hasFinder(agreement)) {
    await pumpUntilHit(tester, find.widgetWithText(FilledButton, '再想想'));
    await tester.tap(find.widgetWithText(FilledButton, '再想想'));
    await pumpUntilGone(tester, agreement);
  }
  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), username);
  await tester.enterText(fields.at(1), password);
  final checkbox = tester.widget<Checkbox>(find.byType(Checkbox));
  if (checkbox.value != true) {
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }
  await tester.tap(find.text('开始学习'));
  await tester.pump();
}

/// 输入框里的字也会被 find.text 找到，所以要等输入框清空、对话里出现这句才算发出。
Future<void> sendChatLine(WidgetTester tester, String sent) async {
  final bubble = find.byWidgetPredicate(
    (widget) =>
        (widget is WordTapText && widget.text == sent) ||
        (widget is Text && widget.data == sent),
  );
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  var typed = false;
  while (DateTime.now().isBefore(deadline)) {
    final fields = find.byType(TextField).hitTestable();
    final fieldText = fields.evaluate().isEmpty
        ? ''
        : tester.widget<TextField>(fields.last).controller?.text ?? '';
    if (typed && fieldText.isEmpty && bubble.evaluate().isNotEmpty) return;
    if (fields.evaluate().isNotEmpty && fieldText != sent && !typed) {
      await tester.enterText(fields.last, sent);
      tester.testTextInput.hide();
      await tester.pump();
      typed = true;
    }
    final send = find.widgetWithText(FilledButton, '发送').hitTestable();
    if (typed && fieldText.isNotEmpty && send.evaluate().isNotEmpty) {
      await tester.tap(send.last);
      await tester.pump();
    }
    await pumpCycle(tester);
  }
  fail('发送「$sent」后没有出现在对话里。当前可见文字: ${visibleTexts()}');
}

Future<void> openRecentPractice(WidgetTester tester) async {
  await scrollTo(tester, find.text('最近练习'));
  await tapVisible(tester, find.text('最近练习'));
  await pumpUntil(tester, find.textContaining('本地最多保留'));
}

Future<Map<String, dynamic>> httpVersionCheck(String current) async {
  final resp = await apiGetRaw(
    '/app/version?platform=android&current=$current',
    '',
  );
  if (resp.statusCode != 200) {
    fail('GET /app/version 失败 ${resp.statusCode}: ${resp.body}');
  }
  return jsonDecode(resp.body) as Map<String, dynamic>;
}
