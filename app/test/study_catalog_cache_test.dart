import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cici_english_app/models/user_session.dart';
import 'package:cici_english_app/services/account_local_state.dart';
import 'package:cici_english_app/services/account_scope.dart';
import 'package:cici_english_app/services/study_catalog_cache.dart';
import 'package:cici_english_app/services/study_catalog_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _homework = '/homework';
const _books = '/books';
const _mine = '/teacher/word-sets';

/// 假后端：每个接口可以单独卡住（[hold]）或断网（[offline]）。
class _FakeApi {
  final bodies = <String, String>{};
  final requests = <String>[];
  final offline = <String>{};
  final _gates = <String, Completer<void>>{};

  void hold(String path) => _gates[path] = Completer<void>();
  void release(String path) => _gates.remove(path)?.complete();
  void releaseAll() {
    for (final path in _gates.keys.toList()) {
      release(path);
    }
  }

  MockClient get client => MockClient((req) async {
        final path = [_homework, _books, _mine]
            .firstWhere((p) => req.url.path.endsWith(p));
        requests.add(path);
        final gate = _gates[path];
        if (gate != null) await gate.future;
        if (offline.contains(path)) {
          throw const SocketException('offline');
        }
        return http.Response.bytes(
          utf8.encode(bodies[path]!),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

  void serve({
    required List<String> homework,
    required String unit,
    List<String> mine = const [],
  }) {
    bodies[_homework] = jsonEncode([
      for (var i = 0; i < homework.length; i++)
        {
          'id': 100 + i,
          'title': homework[i],
          'done': false,
          'words': [
            {'en': 'cat', 'zh': '猫'},
          ],
        },
    ]);
    bodies[_books] = jsonEncode([
      {
        'id': 1,
        'title': '测试教材',
        'units': [
          {
            'id': 11,
            'title': unit,
            'entries': [
              {'en': 'apple', 'zh': '苹果'},
            ],
          },
        ],
      },
    ]);
    bodies[_mine] = jsonEncode([
      for (var i = 0; i < mine.length; i++)
        {
          'id': 200 + i,
          'title': mine[i],
          'entries': [
            {'en': 'dog', 'zh': '狗'},
          ],
        },
    ]);
  }
}

final _catalog = StudyCatalogService.instance;

List<String> get _homeworkTitles =>
    _catalog.homeworkSets.map((s) => s.title).toList();
List<String> get _textbookTitles =>
    _catalog.textbookSets.map((s) => s.title).toList();

Future<T> _with<T>(_FakeApi api, Future<T> Function() body) =>
    http.runWithClient(body, () => api.client);

/// 登录态写进本机（和 App 登录后一样），内存里的目录清空。
Future<void> _signIn(String username, {UserRole role = UserRole.student}) async {
  leaveAccountLocalState();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('auth_username', username);
  await prefs.setString('auth_role', role.name);
  await prefs.setString('auth_token', 'token-$username');
  await prefs.setString('auth_nickname', role == UserRole.teacher ? '老师' : '同学');
  enterAccountLocalState(
    UserSession(username: username, role: role, token: 'token-$username'),
  );
}

/// 模拟杀进程重开：内存清空，磁盘上的会话和缓存保留。
Future<void> _coldStart(String username, {UserRole role = UserRole.student}) =>
    _signIn(username, role: role);

Future<void> _until(
  FutureOr<bool> Function() check, {
  String reason = '',
  Duration timeout = const Duration(seconds: 3),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (await check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('超时：$reason');
}

Future<StudyCatalogSnapshot?> _cached(String username) =>
    StudyCatalogCache.read(username);

Future<void> _untilCached(String username, String homeworkTitle) => _until(
      () async => (await _cached(username))?.homework?.contains(homeworkTitle) ?? false,
      reason: '$username 的缓存里没有「$homeworkTitle」',
    );

/// 返回一个标记，future 完成后变 true。
bool Function() _tracks(Future<void> future) {
  var done = false;
  future.then((_) => done = true, onError: (_) => done = true);
  return () => done;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('catalog_cache_test.');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => root.path,
    );
    SharedPreferences.setMockInitialValues({});
    leaveAccountLocalState();
  });

  tearDown(() async {
    leaveAccountLocalState();
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  test('冷启动有本机缓存：不等网络先出上次的目录，网络回来后换成最新并写回', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000001');
      await _catalog.ensureLoaded();
      await _untilCached('13900000001', '作业一');

      await _coldStart('13900000001');
      api.serve(homework: ['作业二', '作业一'], unit: 'Unit 2');
      api.hold(_homework);
      api.hold(_books);
      await _catalog.ensureLoaded().timeout(const Duration(seconds: 2));
      expect(_catalog.isLoaded, isTrue);
      expect(_catalog.isShowingCache, isTrue);
      expect(_homeworkTitles, ['作业一']);
      expect(_textbookTitles, ['测试教材 · Unit 1']);

      api.releaseAll();
      await _until(() => _homeworkTitles.length == 2, reason: '网络结果没替换缓存');
      expect(_homeworkTitles, ['作业二', '作业一']);
      expect(_textbookTitles, ['测试教材 · Unit 2']);
      expect(_catalog.isShowingCache, isFalse);
      expect(_catalog.loadError, isNull);
      await _untilCached('13900000001', '作业二');
    });
  });

  test('没有缓存时等网络，作业和课本同时发出请求', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000002');
      api.hold(_homework);
      final done = _tracks(_catalog.ensureLoaded());
      await _until(
        () => api.requests.contains(_books),
        reason: '作业还没回来时课本请求就该发出',
      );
      expect(done(), isFalse, reason: '没缓存时必须等网络');
      expect(_catalog.isLoaded, isFalse);

      api.release(_homework);
      await _until(done, reason: '网络回来后应加载完成');
      expect(_homeworkTitles, ['作业一']);
      expect(api.requests.where((p) => p == _mine), isEmpty, reason: '学生不拉老师词集');
      await _untilCached('13900000002', '作业一');
    });
  });

  test('有缓存时下拉刷新（force）仍等网络结果', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000003');
      await _catalog.ensureLoaded();
      await _untilCached('13900000003', '作业一');
      await _coldStart('13900000003');
      await _catalog.ensureLoaded();

      api.serve(homework: ['新作业'], unit: 'Unit 1');
      api.hold(_books);
      final done = _tracks(_catalog.ensureLoaded(force: true));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(done(), isFalse);
      api.release(_books);
      await _until(done);
      expect(_homeworkTitles, ['新作业']);
    });
  });

  test('刷新失败：有缓存保留缓存并给出错误，缓存文件不被改坏；没缓存清空并报错', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000004');
      await _catalog.ensureLoaded();
      await _untilCached('13900000004', '作业一');

      await _coldStart('13900000004');
      api.offline.add(_books);
      await _catalog.ensureLoaded();
      await _until(() => _catalog.loadError != null, reason: '后台刷新失败应留下错误');
      expect(_homeworkTitles, ['作业一']);
      expect(_textbookTitles, ['测试教材 · Unit 1']);
      expect(_catalog.isShowingCache, isTrue);

      await expectLater(_catalog.ensureLoaded(force: true), throwsA(anything));
      expect(_homeworkTitles, ['作业一'], reason: '下拉刷新失败也不该清空页面');
      expect((await _cached('13900000004'))?.homework, contains('作业一'));

      await _signIn('13900000005');
      await expectLater(_catalog.ensureLoaded(), throwsA(anything));
      expect(_catalog.isLoaded, isFalse);
      expect(_catalog.homeworkSets, isEmpty);
      expect(_catalog.textbookSets, isEmpty);
      expect(_catalog.loadError, isNotNull);
    });
  });

  test('换号后看不到上一个账号的缓存，新号没缓存要等网络；换回来仍是自己的缓存', () async {
    final api = _FakeApi()..serve(homework: ['A的作业'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000011');
      await _catalog.ensureLoaded();
      await _untilCached('13900000011', 'A的作业');

      await _signIn('13900000012');
      api.serve(homework: ['B的作业'], unit: 'Unit 1');
      api.hold(_homework);
      api.hold(_books);
      final done = _tracks(_catalog.ensureLoaded());
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(done(), isFalse, reason: 'B 没有缓存，不能拿 A 的顶上');
      expect(_homeworkTitles, isNot(contains('A的作业')));
      api.releaseAll();
      await _until(done);
      expect(_homeworkTitles, ['B的作业']);
      await _untilCached('13900000012', 'B的作业');
      expect((await _cached('13900000011'))?.homework, isNot(contains('B的作业')));

      await _signIn('13900000011');
      api.hold(_homework);
      api.hold(_books);
      await _catalog.ensureLoaded().timeout(const Duration(seconds: 2));
      expect(_homeworkTitles, ['A的作业']);
      api.releaseAll();
    });
  });

  test('老师的缓存带「我的词集」，不请求学生作业', () async {
    final api = _FakeApi()
      ..serve(homework: const [], unit: 'Unit 1', mine: ['日常口语小词本']);
    await _with(api, () async {
      await _signIn('13900000021', role: UserRole.teacher);
      await _catalog.ensureLoaded();
      expect(api.requests, isNot(contains(_homework)));
      await _until(
        () async => (await _cached('13900000021'))?.mine?.contains('日常口语小词本') ?? false,
        reason: '老师缓存没有我的词集',
      );

      await _coldStart('13900000021', role: UserRole.teacher);
      api.hold(_books);
      api.hold(_mine);
      await _catalog.ensureLoaded().timeout(const Duration(seconds: 2));
      expect(_catalog.mineSets.map((s) => s.title), ['日常口语小词本']);
      expect(_catalog.homeworkSets, isEmpty);
      api.releaseAll();
    });
  });

  test('同一账号缓存的角色和当前登录角色不一致时不用', () async {
    final api = _FakeApi()
      ..serve(homework: const [], unit: 'Unit 1', mine: ['老师词集']);
    await _with(api, () async {
      await _signIn('13900000022', role: UserRole.teacher);
      await _catalog.ensureLoaded();
      await _until(() async => await _cached('13900000022') != null);

      await _coldStart('13900000022');
      api.hold(_homework);
      final done = _tracks(_catalog.ensureLoaded());
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(done(), isFalse);
      expect(_catalog.mineSets, isEmpty);
      api.releaseAll();
      await _until(done);
    });
  });

  test('注销清掉本账号的目录缓存，不影响别的账号；注销前在途的刷新也不会写回来', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000031');
      await _catalog.ensureLoaded();
      await _untilCached('13900000031', '作业一');
      await _signIn('13900000032');
      await _catalog.ensureLoaded();
      await _untilCached('13900000032', '作业一');

      await _signIn('13900000031');
      await _catalog.ensureLoaded();
      // 内容要和缓存不同，否则本来就跳过写盘，测不到注销后的拦截。
      api.serve(homework: ['注销前新作业'], unit: 'Unit 1');
      api.hold(_books);
      final done = _tracks(_catalog.ensureLoaded(force: true));
      await AccountScope.purge('13900000031');
      api.release(_books);
      await _until(done);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(await _cached('13900000031'), isNull);
      expect(
        await (await AccountScope.filesDirFor('13900000031')).exists(),
        isFalse,
        reason: '注销后本机不应留下该账号的目录文件',
      );
      expect((await _cached('13900000032'))?.homework, contains('作业一'));
    });
  });

  test('缓存文件坏了按没缓存处理：等网络，成功后重写', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000041');
      await _catalog.ensureLoaded();
      await _untilCached('13900000041', '作业一');
      final dir = await AccountScope.filesDirFor('13900000041');
      final books = File(
        '${dir.path}${Platform.pathSeparator}study_catalog${Platform.pathSeparator}books.json',
      );
      expect(await books.exists(), isTrue);
      await books.writeAsString('{坏掉的');

      await _coldStart('13900000041');
      api.hold(_books);
      final done = _tracks(_catalog.ensureLoaded());
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(done(), isFalse, reason: '坏缓存不能当成功');
      expect(_catalog.isLoaded, isFalse);
      api.release(_books);
      await _until(done);
      expect(_textbookTitles, ['测试教材 · Unit 1']);
      await _until(
        () async => (await _cached('13900000041'))?.books.startsWith('[') ?? false,
        reason: '联网成功后应重写缓存',
      );
    });
  });

  test('清理缓存删掉目录文件，内容没变的下一次刷新也会重新写回', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000051');
      await _catalog.ensureLoaded();
      await _untilCached('13900000051', '作业一');

      await _catalog.clearDiskCache();
      expect(await _cached('13900000051'), isNull);
      expect(_homeworkTitles, ['作业一'], reason: '清缓存不影响当前页面');

      await _catalog.ensureLoaded(force: true);
      await _untilCached('13900000051', '作业一');
    });
  });

  test('退出时还在拉的目录不会写进缓存，也不会出现在下一个账号', () async {
    final api = _FakeApi()..serve(homework: ['作业一'], unit: 'Unit 1');
    await _with(api, () async {
      await _signIn('13900000061');
      api.hold(_books);
      final done = _tracks(_catalog.ensureLoaded());
      await _until(() => api.requests.contains(_books));
      leaveAccountLocalState();
      api.release(_books);
      await _until(done);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await _cached('13900000061'), isNull);
      expect(_catalog.isLoaded, isFalse);
      expect(_catalog.homeworkSets, isEmpty);
    });
  });
}
