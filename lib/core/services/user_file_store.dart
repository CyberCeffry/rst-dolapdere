import 'dart:convert'; // JsonEncoder
import 'dart:io'; // Dosya ve klasör işlemleri

import 'package:flutter/foundation.dart'; // kIsWeb, debugPrint

/// Kullanıcı hesaplarını uygulamanın kurulu olduğu kök dizine
/// ("hesaplar\kullanicilar.json") yazar. Dosya her değişiklikte yenilenir.
/// Uygulama klasörüne yazılamazsa %LOCALAPPDATA%\RST Dolapdere\hesaplar kullanılır.
class UserFileStore {
  UserFileStore._(this.directory, this.isFallback);

  final Directory directory;
  final bool isFallback;

  static String get _sep => Platform.pathSeparator;

  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  File get _file => File('${directory.path}${_sep}kullanicilar.json');

  /// Hesap dosyasının tam yolu.
  String get path => _file.path;

  static Future<UserFileStore?> open() async {
    if (!supported) return null;
    final candidates = <(Directory, bool)>[];
    try {
      final root = File(Platform.resolvedExecutable).parent.path;
      candidates.add((Directory('$root${_sep}hesaplar'), false));
    } catch (_) {}
    final base =
        Platform.environment['LOCALAPPDATA'] ?? Platform.environment['HOME'];
    if (base != null && base.isNotEmpty) {
      candidates.add((
        Directory('$base${_sep}RST Dolapdere${_sep}hesaplar'),
        true,
      ));
    }
    for (final (directory, fallback) in candidates) {
      try {
        directory.createSync(recursive: true);
        final probe = File('${directory.path}$_sep.yazma_testi');
        probe.writeAsStringSync('ok', flush: true);
        probe.deleteSync();
        return UserFileStore._(directory, fallback);
      } catch (_) {
        // Bu klasöre yazılamıyor; sıradakini dene.
      }
    }
    return null;
  }

  /// Dosyadaki JSON metni (yoksa null).
  String? read() {
    try {
      if (!_file.existsSync()) return null;
      return _file.readAsStringSync();
    } catch (error) {
      debugPrint('Hesap dosyası okunamadı: $error');
      return null;
    }
  }

  /// Önce geçici dosyaya yazıp sonra yerine koyar (yarım kalan yazmayı önler).
  void write(Object jsonData) {
    try {
      final text = const JsonEncoder.withIndent('  ').convert(jsonData);
      final temp = File('${_file.path}.tmp');
      temp.writeAsStringSync(text, flush: true);
      temp.renameSync(_file.path);
    } catch (error) {
      debugPrint('Hesap dosyası yazılamadı: $error');
    }
  }
}
