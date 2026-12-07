/// OSS 签名 URL 每次请求 query 都会变，Flutter ImageCache 按完整 URL 键控。
/// 同对象路径复用首次见过的签名，避免列表刷新时头像/商品图闪一下。
class SignedUrlCache {
  SignedUrlCache._();

  static final Map<String, String> _byPath = <String, String>{};

  static String withoutQuery(String url) {
    final i = url.indexOf('?');
    return i < 0 ? url : url.substring(0, i);
  }

  /// 展示用：路径相同则返回已缓存的签名 URL。
  static String? stabilize(String? url) {
    final next = url?.trim() ?? '';
    if (next.isEmpty) return null;
    final path = withoutQuery(next);
    final prev = _byPath[path];
    if (prev != null) return prev;
    _byPath[path] = next;
    return next;
  }

  /// 列表合并用：新旧路径相同则保留 [previous]。
  static String? preferStable(String? previous, String? next) {
    final n = next?.trim() ?? '';
    if (n.isEmpty) return null;
    final p = previous?.trim() ?? '';
    if (p.isNotEmpty && withoutQuery(p) == withoutQuery(n)) {
      _byPath.putIfAbsent(withoutQuery(p), () => p);
      return p;
    }
    return stabilize(n);
  }

  static void clear() => _byPath.clear();
}
