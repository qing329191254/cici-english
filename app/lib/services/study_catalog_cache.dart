import 'dart:convert';
import 'dart:io';

import '../models/user_session.dart';
import 'account_scope.dart';

/// 学习目录三个接口的原文。课本约 2MB，存文件不存 SharedPreferences：
/// 后者每次保存学习进度都会整份重写。
class StudyCatalogSnapshot {
  const StudyCatalogSnapshot({
    required this.role,
    required this.books,
    this.homework,
    this.mine,
  });

  final UserRole role;
  final String books;
  final String? homework;
  final String? mine;

  bool sameAs(StudyCatalogSnapshot other) =>
      role == other.role &&
      books == other.books &&
      homework == other.homework &&
      mine == other.mine;
}

/// 按账号存在本机的学习目录，冷启动先用它出首屏，再后台拉最新。
class StudyCatalogCache {
  StudyCatalogCache._();

  static const _version = 1;
  static const _metaName = 'meta.json';

  static Future<Directory> _dir(String owner) async {
    final base = await AccountScope.filesDirFor(owner);
    return Directory('${base.path}${Platform.pathSeparator}study_catalog');
  }

  static File _file(Directory dir, String name) =>
      File('${dir.path}${Platform.pathSeparator}$name');

  /// 没有缓存、缓存不完整或读坏了都返回 null，调用方按无缓存处理。
  static Future<StudyCatalogSnapshot?> read(String owner) async {
    try {
      final dir = await _dir(owner);
      final metaFile = _file(dir, _metaName);
      if (!await metaFile.exists()) return null;
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map || meta['v'] != _version) return null;
      final role = UserRole.values.where((r) => r.name == meta['role']);
      if (role.isEmpty) return null;
      final parts = (meta['parts'] as List?)?.cast<String>() ?? const [];
      Future<String?> part(String name) async {
        if (!parts.contains(name)) return null;
        return _file(dir, '$name.json').readAsString();
      }

      final books = await part('books');
      if (books == null) return null;
      return StudyCatalogSnapshot(
        role: role.first,
        books: books,
        homework: await part('homework'),
        mine: await part('mine'),
      );
    } catch (_) {
      return null;
    }
  }

  /// [stillCurrent] 返回 false（已退出 / 换号）时放弃写入并清掉写了一半的文件。
  static Future<void> write(
    String owner,
    StudyCatalogSnapshot snapshot, {
    required bool Function() stillCurrent,
  }) async {
    bool current() => stillCurrent() && !AccountScope.isPurged(owner);
    if (!current()) return;
    final dir = await _dir(owner);
    await dir.create(recursive: true);
    // 先删 meta：中途被杀时读到的是「无缓存」，不会拼出新旧混合的目录。
    final metaFile = _file(dir, _metaName);
    if (await metaFile.exists()) await metaFile.delete();
    final parts = <String, String>{
      'books': snapshot.books,
      if (snapshot.homework != null) 'homework': snapshot.homework!,
      if (snapshot.mine != null) 'mine': snapshot.mine!,
    };
    for (final entry in parts.entries) {
      await _replace(_file(dir, '${entry.key}.json'), entry.value);
    }
    if (!current()) {
      await clear(owner);
      return;
    }
    await _replace(
      metaFile,
      jsonEncode({
        'v': _version,
        'role': snapshot.role.name,
        'parts': parts.keys.toList(),
      }),
    );
  }

  static Future<void> clear(String owner) async {
    final dir = await _dir(owner);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  static Future<void> _replace(File target, String contents) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(contents, flush: true);
    await tmp.rename(target.path);
  }
}
