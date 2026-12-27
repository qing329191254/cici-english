import 'dart:convert';
import 'dart:io';

import 'package:cici_english_app/data/demo_word_sets.dart';
import 'package:cici_english_app/models/user_session.dart';
import 'package:cici_english_app/services/account_local_state.dart';
import 'package:cici_english_app/services/account_scope.dart';
import 'package:cici_english_app/services/practice_chat_history_store.dart';
import 'package:cici_english_app/services/study_progress_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserSession _student(String username) => UserSession(
      username: username,
      role: UserRole.student,
      token: 'token-$username',
    );

PracticeChatSessionRecord _chat(String id, String learnerText) =>
    PracticeChatSessionRecord(
      id: id,
      topicId: 'free',
      topicTitle: '自由对话',
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      messages: [
        const PracticeChatMessageRecord(role: 'coach', text: 'Hi!'),
        PracticeChatMessageRecord(role: 'learner', text: learnerText),
      ],
    );

Future<void> _switchTo(String username) async {
  leaveAccountLocalState();
  enterAccountLocalState(_student(username));
  await StudyProgressService.instance.ensureReady();
  await ensureWordSetMemoryLoaded();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory storage;

  setUp(() async {
    storage = await Directory.systemTemp.createTemp('account_local_state_test.');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => storage.path,
    );
    SharedPreferences.setMockInitialValues({});
    leaveAccountLocalState();
  });

  tearDown(() async {
    try {
      await storage.delete(recursive: true);
    } catch (_) {}
  });

  test('换号后看不到上一个人的学习进度、薄弱词、记住的词集和对话，换回来仍在', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final setId = 'set-$stamp';
    final word = 'word$stamp';
    final line = 'line-$stamp';
    const a = '13800000001';
    const b = '13800000002';
    final progress = StudyProgressService.instance;
    final chats = PracticeChatHistoryStore.instance;

    await _switchTo(a);
    progress.rate(setId, word, CardFamiliarity.fuzzy);
    progress.markWrong(setId, word);
    progress.markOpened(setId);
    await rememberWordSetForGame('talk', setId);
    await chats.upsert(_chat('chat-$stamp', line));
    await pumpEventQueue();

    await _switchTo(b);
    expect(progress.ratingOf(setId, word), isNull);
    expect(progress.wrongCount(setId, word), 0);
    expect(progress.recentSetIds, isNot(contains(setId)));
    expect(lastWordSetIdForGame('talk'), isNull);
    expect(lastPlayedWordSetId, isNull);
    expect((await chats.listRecent()).map((s) => s.preview), isNot(contains(line)));

    await _switchTo(a);
    expect(progress.ratingOf(setId, word), CardFamiliarity.fuzzy);
    expect(progress.wrongCount(setId, word), 1);
    expect(progress.recentSetIds.first, setId);
    expect(lastWordSetIdForGame('talk'), setId);
    expect((await chats.listRecent()).map((s) => s.preview), contains(line));
  });

  test('没退出就换号时，ensureReady 也会改读新账号', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final setId = 'set-$stamp';
    final progress = StudyProgressService.instance;

    await _switchTo('13800000011');
    progress.markWrong(setId, 'apple');
    await pumpEventQueue();

    enterAccountLocalState(_student('13800000012'));
    await progress.ensureReady();
    expect(progress.wrongCount(setId, 'apple'), 0);
  });

  test('首次读盘前在学习页点开的词集，读盘后仍是默认选中', () async {
    enterAccountLocalState(_student('13800000041'));

    await noteStudiedWordSet('set-studied');
    await ensureWordSetMemoryLoaded();

    expect(lastPlayedWordSetId, 'set-studied');
  });

  test('升级前不分账号存的旧数据不会归给登录的人', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final line = 'legacy-$stamp';
    SharedPreferences.setMockInitialValues({
      'practice_chat_sessions_v1': jsonEncode([_chat('old-$stamp', line).toJson()]),
      'cici_study_wrong_counts_v1': jsonEncode({'legacy::apple': 3}),
      'cici_study_recent_set_ids': <String>['legacy'],
      'last_played_word_set_id': 'legacy',
      'last_played_word_set_by_game_talk': 'legacy',
    });

    await _switchTo('13800000021');
    expect(StudyProgressService.instance.wrongCount('legacy', 'apple'), 0);
    expect(StudyProgressService.instance.recentSetIds, isEmpty);
    expect(lastPlayedWordSetId, isNull);
    expect(lastWordSetIdForGame('talk'), isNull);
    expect(await PracticeChatHistoryStore.instance.listRecent(), isEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('practice_chat_sessions_v1'), isFalse);
    expect(prefs.containsKey('cici_study_wrong_counts_v1'), isFalse);
    expect(prefs.containsKey('last_played_word_set_id'), isFalse);
    expect(prefs.containsKey('last_played_word_set_by_game_talk'), isFalse);
  });

  test('清掉一个账号的本机数据，不影响其他账号', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    const gone = '1380000003';
    const kept = '13800000031';

    await _switchTo(gone);
    await PracticeChatHistoryStore.instance.upsert(_chat('a-$stamp', 'gone-$stamp'));
    await _switchTo(kept);
    await PracticeChatHistoryStore.instance.upsert(_chat('b-$stamp', 'kept-$stamp'));

    await AccountScope.purge(gone);

    await _switchTo(gone);
    expect(await PracticeChatHistoryStore.instance.listRecent(), isEmpty);
    await _switchTo(kept);
    expect(
      (await PracticeChatHistoryStore.instance.listRecent()).map((s) => s.preview),
      contains('kept-$stamp'),
    );
  });
}
