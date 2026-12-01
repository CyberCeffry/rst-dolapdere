import 'dart:io'; // Dosya ve klasör işlemleri

import 'package:flutter/foundation.dart'; // kIsWeb, debugPrint

/// İşlem loglarını uygulamanın kurulu olduğu kök dizine (exe'nin yanındaki
/// "loglar" klasörüne) yazar. Böylece loglara uygulamanın içinden de, dışından
/// da (Dosya Gezgini / Not Defteri) erişilebilir.
///
/// Tüm kullanıcıların işlemleri (hangi bilgisayardan yapılırsa yapılsın) burada toplanır.
/// Klasörde şu dosyalar tutulur (hepsi her işlemde sona eklenir, hiçbir zaman silinmez):
///  * islem_loglari.txt        : TÜM kullanıcıların okunabilir kaydı (Not Defteri / Excel ile açılır)
///  * islem_loglari.jsonl      : uygulamanın yönetim panelinde listelemek için kullandığı kayıt
///                               (elle düzenlemeyin / silmeyin)
///  * kullanicilar\<ad>.txt    : her kullanıcının kendi işlemleri (kullanıcı bazlı)
class AuditFileStore {
  AuditFileStore._(this.directory, this.isFallback) {
    if (!_textFile.existsSync()) {
      // Başındaki BOM, Türkçe karakterlerin Not Defteri'nde doğru görünmesini sağlar.
      _textFile.writeAsStringSync(
        '\uFEFF$_header\r\n',
        flush: true,
      );
    }
  }

  static const String _header =
      'Tarih | Kullanıcı | İşlem | Kayıt türü | Kayıt | Ayrıntı | Bilgisayar';

  /// Logların tutulduğu klasör.
  final Directory directory;

  /// Uygulama klasörüne yazılamadığı için yedek klasör kullanılıyorsa true.
  final bool isFallback;

  static String get _sep => Platform.pathSeparator;

  /// Dosya kaydı yalnızca masaüstü platformlarında desteklenir.
  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  File get _jsonFile => File('${directory.path}${_sep}islem_loglari.jsonl');
  File get _textFile => File('${directory.path}${_sep}islem_loglari.txt');

  String get path => directory.path;
  String get textLogPath => _textFile.path;

  /// Önce uygulamanın kök dizinini, olmazsa yazılabilir yedek bir klasörü dener.
  static Future<AuditFileStore?> open() async {
    if (!supported) return null;
    final candidates = <(Directory, bool)>[];
    try {
      final root = File(Platform.resolvedExecutable).parent.path;
      candidates.add((Directory('$root${_sep}loglar'), false));
    } catch (_) {}
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['HOME'];
    if (base != null && base.isNotEmpty) {
      candidates.add((Directory('$base${_sep}RST Dolapdere${_sep}loglar'), true));
    }
    for (final (directory, fallback) in candidates) {
      try {
        directory.createSync(recursive: true);
        final probe = File('${directory.path}$_sep.yazma_testi');
        probe.writeAsStringSync('ok', flush: true);
        probe.deleteSync();
        return AuditFileStore._(directory, fallback);
      } catch (_) {
        // Bu klasöre yazılamıyor; sıradakini dene.
      }
    }
    return null;
  }

  /// Kullanıcı adından güvenli bir dosya adı üretir.
  static String _safeName(String user) {
    final cleaned = user.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    return cleaned.isEmpty ? '_bilinmeyen' : cleaned;
  }

  Directory get _usersDirectory =>
      Directory('${directory.path}${_sep}kullanicilar');

  /// Bir işlemi genel dosyaların ve ilgili kullanıcının dosyasının sonuna ekler.
  void append(String jsonLine, String textLine, {String user = ''}) {
    try {
      _jsonFile.writeAsStringSync(
        '$jsonLine\n',
        mode: FileMode.append,
        flush: true,
      );
      _textFile.writeAsStringSync(
        '$textLine\r\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (error) {
      debugPrint('Log dosyasına yazılamadı: $error');
    }
    if (user.isEmpty) return;
    try {
      final dir = _usersDirectory;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final file = File('${dir.path}$_sep${_safeName(user)}.txt');
      if (!file.existsSync()) {
        file.writeAsStringSync('\uFEFF$_header\r\n', flush: true);
      }
      file.writeAsStringSync(
        '$textLine\r\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (error) {
      debugPrint('Kullanıcı log dosyasına yazılamadı: $error');
    }
  }

  /// En son [limit] kaydın JSON satırları (eskiden yeniye).
  List<String> readRecentJsonLines(int limit) {
    try {
      if (!_jsonFile.existsSync()) return const [];
      final lines = _jsonFile
          .readAsLinesSync()
          .where((line) => line.trim().isNotEmpty)
          .toList();
      return lines.length <= limit
          ? lines
          : lines.sublist(lines.length - limit);
    } catch (error) {
      debugPrint('Log dosyası okunamadı: $error');
      return const [];
    }
  }

  Future<void> openFolder() => _open(directory.path);

  Future<void> openTextLog() => _open(_textFile.path);

  /// Kullanıcı bazlı log dosyalarının klasörünü açar.
  Future<void> openUsersFolder() async {
    final dir = _usersDirectory;
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
    } catch (_) {}
    await _open(dir.path);
  }

  Future<void> _open(String target) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [target]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [target]);
      } else {
        await Process.run('xdg-open', [target]);
      }
    } catch (error) {
      debugPrint('Açılamadı: $error');
    }
  }
}
