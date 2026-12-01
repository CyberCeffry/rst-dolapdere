<#
.SYNOPSIS
  RST Dolapdere - Tüm kullanıcıların logları tek yerde, kullanıcı bazlı (6. yama).

.DESCRIPTION
  Önce yama_online_oturum.ps1 uygulanmış olmalıdır.
  * Loglar artık bilgisayar bazlı DEĞİL: hangi bilgisayardan hangi kullanıcı işlem yaparsa yapsın
    kayıt Firestore üzerinden tüm bilgisayarlarla paylaşılır ve her bilgisayar gerçek zamanlı alır.
  * Başka kullanıcının yaptığı işlemler "Kayıt bilgisi"nde çıkış-giriş yapmadan, pencere açıkken
    bile canlı görünür.
  * Admin, Yönetim Paneli > İşlem Logları'nda TÜM kullanıcıların (tüm bilgisayarların) işlemlerini görür.
  * Her bilgisayarın kök dizinindeki loglar klasörüne tüm işlemler yazılır:
        loglar\islem_loglari.txt          (tüm kullanıcılar, okunabilir)
        loglar\islem_loglari.jsonl        (uygulamanın kullandığı kayıt)
        loglar\kullanicilar\<ad>.txt      (kullanıcı bazlı dosyalar)
  * Her kayıtta işlemin yapıldığı bilgisayar adı da tutulur (bilgi amaçlı).
  * Bu bilgisayarda önceden birikmiş loglar ilk açılışta (bir kez) buluta yüklenir.
    İnternet yokken yapılan işlemler kuyruğa alınır ve bağlantı gelince gönderilir.

.USAGE
  powershell -ExecutionPolicy Bypass -File .\yama_tum_loglar.ps1
  Geri almak için: ... -GeriAl
#>
param(
    [string]$ProjeKoku = (Get-Location).Path,
    [switch]$GeriAl
)

$ErrorActionPreference = 'Stop'
$ProjeKoku = (Resolve-Path -LiteralPath $ProjeKoku).Path
$YedekKoku = Join-Path $ProjeKoku '_yedek_tum_loglar'

function Read-Source([string]$Rel, [string]$Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($bom) { $text = $text.Substring(1) }
    $crlf = $text.Contains("`r`n")
    if ($crlf) { $text = $text.Replace("`r`n", "`n") }
    return [pscustomobject]@{ Rel = $Rel; Path = $Path; Text = $text; Crlf = $crlf; Bom = $bom }
}

function Write-Source($Src) {
    $text = $Src.Text
    if ($Src.Crlf) { $text = $text.Replace("`n", "`r`n") }
    [System.IO.File]::WriteAllText($Src.Path, $text, (New-Object System.Text.UTF8Encoding($Src.Bom)))
}

function Count-Occurrences([string]$Text, [string]$Needle) {
    $count = 0
    $index = 0
    while (($index = $Text.IndexOf($Needle, $index, [System.StringComparison]::Ordinal)) -ge 0) {
        $count++
        $index += $Needle.Length
    }
    return $count
}

function Edit-Literal($Src, [string]$Old, [string]$New, [int]$Expected = 1) {
    $Old = $Old.Replace("`r`n", "`n")
    $New = $New.Replace("`r`n", "`n")
    $count = Count-Occurrences $Src.Text $Old
    if ($count -ne $Expected) {
        throw "[$($Src.Rel)] Beklenen kod parçası $Expected kez bulunmalıydı, $count kez bulundu:`n    $Old`n(Dosya beklenen sürümden farklı olabilir; önce yama_admin_paneli.ps1 uygulanmış olmalı.)"
    }
    $Src.Text = $Src.Text.Replace($Old, $New)
}

function Edit-Regex($Src, [string]$Pattern, [scriptblock]$Build) {
    $found = [regex]::Matches($Src.Text, $Pattern)
    if ($found.Count -ne 1) {
        throw "[$($Src.Rel)] Desen 1 kez bulunmalıydı, $($found.Count) kez bulundu: $Pattern"
    }
    $m = $found[0]
    $replacement = (& $Build $m).Replace("`r`n", "`n")
    $Src.Text = $Src.Text.Substring(0, $m.Index) + $replacement + $Src.Text.Substring($m.Index + $m.Length)
}

# Eşleşen kodun önüne bir ön ek (ör. "if (yetki)") ekler.
function Edit-Prefix($Src, [string]$Pattern, [string]$Prefix) {
    $pre = $Prefix
    Edit-Regex $Src $Pattern { param($m) $pre + $m.Value }
}

# Eşleşen kodu verilen metinle değiştirir.
function Edit-Sub($Src, [string]$Pattern, [string]$Replacement) {
    $rep = $Replacement
    Edit-Regex $Src $Pattern { param($m) $rep }
}

function Edit-After($Src, [string]$Pattern, [string]$Text) {
    $txt = $Text
    Edit-Regex $Src $Pattern { param($m) $m.Value + $txt }
}

if ($GeriAl) {
    if (-not (Test-Path -LiteralPath $YedekKoku)) { throw 'Yedek klasörü bulunamadı.' }
    $son = Get-ChildItem -LiteralPath $YedekKoku -Directory | Sort-Object Name | Select-Object -Last 1
    if (-not $son) { throw 'Geri alınacak yedek yok.' }
    $manifest = Join-Path $son.FullName 'yeni_dosyalar.txt'
    Get-ChildItem -LiteralPath $son.FullName -Recurse -File | Where-Object { $_.FullName -ne $manifest } | ForEach-Object {
        $rel = $_.FullName.Substring($son.FullName.Length).TrimStart('\', '/')
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $ProjeKoku $rel) -Force
        Write-Host "  geri yüklendi : $rel"
    }
    if (Test-Path -LiteralPath $manifest) {
        foreach ($rel in (Get-Content -LiteralPath $manifest)) {
            if ([string]::IsNullOrWhiteSpace($rel)) { continue }
            $yol = Join-Path $ProjeKoku $rel
            if (Test-Path -LiteralPath $yol) { Remove-Item -LiteralPath $yol -Force; Write-Host "  silindi       : $rel" }
        }
    }
    Write-Host 'Geri alma tamam. (Oluşmuş log dosyalarına dokunulmaz.)' -ForegroundColor Green
    exit 0
}

$script:Files = @{}
function Get-Src([string]$Rel) {
    if (-not $script:Files.ContainsKey($Rel)) {
        $full = Join-Path $ProjeKoku $Rel
        if (-not (Test-Path -LiteralPath $full)) { throw "Dosya bulunamadı: $Rel" }
        $script:Files[$Rel] = Read-Source $Rel $full
    }
    return $script:Files[$Rel]
}

if (-not (Test-Path -LiteralPath (Join-Path $ProjeKoku 'lib\core\services\user_file_store.dart'))) {
    throw 'Önce yama_online_oturum.ps1 uygulanmalı (user_file_store.dart bulunamadı).'
}
$authDart = Join-Path $ProjeKoku 'lib\core\services\auth_service.dart'
if (-not (Test-Path -LiteralPath $authDart)) { throw 'auth_service.dart bulunamadı.' }
if ([System.IO.File]::ReadAllText($authDart).Contains('auth_logs')) {
    Write-Host 'Bu yama zaten uygulanmış görünüyor. Çıkılıyor.' -ForegroundColor Yellow
    exit 0
}

Write-Host 'Tüm kullanıcı logları yaması hazırlanıyor...' -ForegroundColor Cyan

try {
$metin0 = @'
import 'dart:async'; // unawaited, Timer, StreamSubscription
import 'dart:convert'; // jsonEncode / jsonDecode / utf8
import 'dart:io' show Platform; // Bilgisayar adı
import 'dart:math'; // Random.secure

import 'package:cloud_firestore/cloud_firestore.dart'; // Çevrimiçi oturum kilidi + hesap paylaşımı
import 'package:flutter/foundation.dart'; // ChangeNotifier, ValueNotifier, debugPrint, kIsWeb
import 'package:shared_preferences/shared_preferences.dart'; // Yerel hafıza

import '../utils/turkish_text.dart'; // Türkçe harf duyarlı karşılaştırma
import 'audit_file_store.dart'; // Logları kök dizine yazar
import 'user_file_store.dart'; // Hesapları kök dizine yazar

/// Kullanıcı rolleri. Admin tektir (Dolapdere) ve silinemez.
enum UserRole { admin, manager, staff, viewer }

/// Rol bazında kontrol edilen işlem türleri.
enum AppPermission { add, edit, delete, end, extend, payment }

extension UserRoleInfo on UserRole {
  String get label => switch (this) {
    UserRole.admin => 'Admin',
    UserRole.manager => 'Yönetici',
    UserRole.staff => 'Personel',
    UserRole.viewer => 'Görüntüleyici',
  };

  String get description => switch (this) {
    UserRole.admin => 'Tüm yetkiler, kullanıcı ve log yönetimi',
    UserRole.manager => 'Ekleme, düzenleme, silme, uzatma ve bitirme',
    UserRole.staff => 'Ekleme, düzenleme, uzatma ve bitirme (silme yok)',
    UserRole.viewer => 'Yalnızca görüntüleme',
  };

  bool can(AppPermission permission) => switch (this) {
    UserRole.admin || UserRole.manager => true,
    UserRole.staff => permission != AppPermission.delete,
    UserRole.viewer => false,
  };
}

/// Log kaydındaki işlem türleri.
enum AuditAction {
  add,
  update,
  delete,
  extend,
  end,
  activate,
  payment,
  login,
  logout,
  loginFailed,
  sessionExpired,
  userAdd,
  userUpdate,
  userDelete,
  passwordChange,
}

extension AuditActionInfo on AuditAction {
  String get label => switch (this) {
    AuditAction.add => 'Eklendi',
    AuditAction.update => 'Düzenlendi',
    AuditAction.delete => 'Silindi',
    AuditAction.extend => 'Uzatıldı',
    AuditAction.end => 'Bitirildi',
    AuditAction.activate => 'Aktifleştirildi',
    AuditAction.payment => 'Tahsilat güncellendi',
    AuditAction.login => 'Giriş yapıldı',
    AuditAction.logout => 'Çıkış yapıldı',
    AuditAction.loginFailed => 'Hatalı giriş denemesi',
    AuditAction.sessionExpired => 'Oturum süresi doldu',
    AuditAction.userAdd => 'Kullanıcı eklendi',
    AuditAction.userUpdate => 'Kullanıcı düzenlendi',
    AuditAction.userDelete => 'Kullanıcı silindi',
    AuditAction.passwordChange => 'Şifre değişti',
  };
}

/// Log kaydının ait olduğu kayıt türü.
enum AuditEntity {
  contract,
  adSpace,
  customer,
  reservation,
  adPrice,
  user,
  session,
}

extension AuditEntityInfo on AuditEntity {
  String get label => switch (this) {
    AuditEntity.contract => 'Sözleşme',
    AuditEntity.adSpace => 'Reklam alanı',
    AuditEntity.customer => 'Müşteri',
    AuditEntity.reservation => 'Rezervasyon',
    AuditEntity.adPrice => 'Reklam fiyatı',
    AuditEntity.user => 'Kullanıcı',
    AuditEntity.session => 'Oturum',
  };
}

/// Tek bir işlem kaydı.
class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.at,
    required this.username,
    required this.action,
    required this.entity,
    this.entityId = '',
    this.entityName = '',
    this.details = '',
    this.refs = const [],
    this.device = '',
  });

  final String id;
  final DateTime at; // İşlem zamanı
  final String username; // İşlemi yapan kullanıcı
  final AuditAction action;
  final AuditEntity entity;
  final String entityId; // İşlem yapılan kaydın kimliği
  final String entityName; // Kaydın görünen adı
  final String details; // Ne değişti
  final List<String> refs; // İlişkili kayıt kimlikleri (alan, müşteri vb.)
  final String device; // İşlemin yapıldığı bilgisayarın adı

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
    id: json['id'] as String? ?? '',
    at:
        DateTime.tryParse(json['at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    username: json['user'] as String? ?? '-',
    action: AuditAction.values.firstWhere(
      (item) => item.name == json['action'],
      orElse: () => AuditAction.update,
    ),
    entity: AuditEntity.values.firstWhere(
      (item) => item.name == json['entity'],
      orElse: () => AuditEntity.session,
    ),
    entityId: json['entityId'] as String? ?? '',
    entityName: json['entityName'] as String? ?? '',
    details: json['details'] as String? ?? '',
    refs: [
      for (final item in (json['refs'] as List<dynamic>? ?? const []))
        item.toString(),
    ],
    device: json['device'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'user': username,
    'action': action.name,
    'entity': entity.name,
    'entityId': entityId,
    'entityName': entityName,
    'details': details,
    'refs': refs,
    'device': device,
  };
}

/// Uygulama kullanıcısı. Şifre düz metin tutulmaz (tuzlu SHA-256).
class AppUser {
  AppUser({
    required this.id,
    required this.username,
    required this.role,
    required this.createdAt,
    this.salt = '',
    this.passwordHash = '',
    this.active = true,
    this.createdBy = '',
    this.lastLoginAt,
  });

  final String id;
  final String username;
  UserRole role;
  String salt;
  String passwordHash; // Boşsa şifre belirlenmemiş (şifresiz giriş)
  bool active;
  final DateTime createdAt;
  final String createdBy;
  DateTime? lastLoginAt;

  bool get hasPassword => passwordHash.isNotEmpty;
  bool get isAdmin => role == UserRole.admin;

  AppUser copy() => AppUser(
    id: id,
    username: username,
    role: role,
    createdAt: createdAt,
    salt: salt,
    passwordHash: passwordHash,
    active: active,
    createdBy: createdBy,
    lastLoginAt: lastLoginAt,
  );

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as String? ?? '',
    username: json['username'] as String? ?? '',
    role: UserRole.values.firstWhere(
      (item) => item.name == json['role'],
      orElse: () => UserRole.viewer,
    ),
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    salt: json['salt'] as String? ?? '',
    passwordHash: json['passwordHash'] as String? ?? '',
    active: json['active'] as bool? ?? true,
    createdBy: json['createdBy'] as String? ?? '',
    lastLoginAt: DateTime.tryParse(json['lastLoginAt'] as String? ?? ''),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'role': role.name,
    'salt': salt,
    'passwordHash': passwordHash,
    'active': active,
    'createdAt': createdAt.toIso8601String(),
    'createdBy': createdBy,
    'lastLoginAt': lastLoginAt?.toIso8601String(),
  };
}

/// Başka bir bilgisayarda açık olan (çevrimiçi) oturum bilgisi.
class OnlineSession {
  const OnlineSession({
    required this.userId,
    required this.username,
    required this.deviceId,
    required this.deviceName,
    required this.heartbeatAt,
  });

  final String userId;
  final String username;
  final String deviceId;
  final String deviceName; // Bilgisayar adı
  final DateTime heartbeatAt; // Son "yaşıyorum" sinyali
}

/// Giriş / oturum / kullanıcı yönetimi / işlem günlüğü / çevrimiçi oturum kilidi.
///
/// * Hesaplar uygulamanın kök dizinindeki "hesaplar\kullanicilar.json" dosyasında
///   tutulur ve (bulut varsa) Firestore ile diğer bilgisayarlarla paylaşılır.
/// * Aynı hesap aynı anda yalnızca BİR bilgisayarda açık olabilir. Kilit
///   Firestore'daki "auth_sessions" kayıtlarıyla tutulur; açık oturum her
///   [heartbeatEvery] sürede "yaşıyorum" sinyali gönderir. Sinyal
///   [sessionStaleAfter] süre kesilirse (uygulama kapandı / bağlantı koptu)
///   kilit kendiliğinden düşer.
/// * İşlem logları kök dizindeki "loglar" klasörüne yazılır.
class AuthService extends ChangeNotifier {
  AuthService._(this._prefs, this._firestore);

  static AuthService? _instance;
  static AuthService? get instance => _instance;

  static const String adminUsername = 'Dolapdere';
  static const String _adminId = 'admin'; // Sabit kimlik: bilgisayarlar arası çift admin olmasın
  static const String _defaultAdminPassword = '123456';

  /// Hareketsiz kalınca oturumun açık kalacağı süre; dolunca giriş ekranına döner.
  /// Uygulama kullanıldıkça ([touch]) süre baştan başlar; simge durumunda / arka
  /// planda süre işlemeye devam eder.
  static const Duration sessionDuration = Duration(hours: 1);

  /// Çevrimiçi oturum sinyalinin gönderilme aralığı.
  static const Duration heartbeatEvery = Duration(seconds: 30);

  /// Bu süre sinyal gelmezse başka bilgisayardaki oturum "kapanmış" sayılır.
  /// (Bilgisayar saatlerinin doğru olması gerekir; Windows bunu kendisi ayarlar.)
  static const Duration sessionStaleAfter = Duration(seconds: 150);

  /// Uygulama içindeki listede tutulan en fazla işlem sayısı. Log DOSYASINDA
  /// hiçbir kayıt silinmez; bu sınır yalnızca bellekteki listeyi sınırlar.
  static const int maxLogEntries = 20000;

  static const String _workspaceId = 'rst_dolapdere';
  static const String _usersKey = 'auth_users_v1'; // Eski sürüm (dosyaya taşınır)
  static const String _logKey = 'audit_log_v1'; // Eski sürüm (dosyaya taşınır)
  static const String _lastUserKey = 'auth_last_username';
  static const String _deviceKey = 'auth_device_id';
  static const String _cloudSyncedKey = 'auth_cloud_synced_v1';
  static const String _pendingKey = 'audit_pending_upload_v1'; // Buluta henüz gitmemiş loglar
  static const String _logSeededKey = 'audit_cloud_seeded_v1';

  final SharedPreferences _prefs;
  final FirebaseFirestore? _firestore; // Null ise çevrimiçi kontrol yok (tek cihaz)
  final Random _random = Random.secure();

  // İşlem logları: tüm kullanıcıların, tüm bilgisayarlardaki işlemleri.
  final Set<String> _logIds = {};
  final Map<String, AuditEntry> _pendingUploads = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _logsSub;
  Timer? _uploadRetry;

  /// Loglar uygulamanın kök dizinindeki "loglar" klasörüne yazılır (masaüstü).
  AuditFileStore? _fileStore;

  /// Hesaplar uygulamanın kök dizinindeki "hesaplar" klasörüne yazılır (masaüstü).
  UserFileStore? _userStore;

  /// Bu bilgisayarın kimliği ve adı (oturum kilidinde görünür).
  String deviceId = '';
  String deviceName = '';

  List<AppUser> _users = [];
  List<AuditEntry> _log = []; // En yeni başta
  AppUser? _current;
  DateTime? _loginAt;
  DateTime? _expiresAt;

  // Çevrimiçi oturum
  bool _hasCloudSession = false;
  Timer? _heartbeat;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _mySessionSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _allSessionsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _usersSub;
  Map<String, OnlineSession> _sessions = {};
  final Completer<void> _firstUsersSync = Completer<void>();

  /// Giriş ekranında gösterilen bilgi (ör. oturum süresi doldu).
  String? notice;

  /// Her girişte artar; arayüzü yeniden kurmak için kullanılır.
  int sessionSerial = 0;

  /// Log listesi değişince artar (yönetim paneli dinler).
  final ValueNotifier<int> logChanged = ValueNotifier<int>(0);

  /// Çevrimiçi oturum listesi değişince artar (yönetim paneli dinler).
  final ValueNotifier<int> sessionsChanged = ValueNotifier<int>(0);

  static Future<AuthService> initialize({FirebaseFirestore? firestore}) async {
    final prefs = await SharedPreferences.getInstance();
    final service = AuthService._(prefs, firestore);
    service.deviceName = _readDeviceName();
    var id = prefs.getString(_deviceKey) ?? '';
    if (id.isEmpty) {
      id = service._randomHex(12);
      await prefs.setString(_deviceKey, id);
    }
    service.deviceId = id;
    service._fileStore = await AuditFileStore.open();
    service._userStore = await UserFileStore.open();
    service._users = service._readUsers();
    service._log = service._readLog();
    service._logIds.addAll(service._log.map((entry) => entry.id));
    service._loadPending();
    service._ensureAdminLocal();
    await service._saveUsersLocal();
    _instance = service;
    if (firestore != null) {
      service._startUsersSync();
      service._startLogsSync();
    } else {
      service._firstUsersSync.complete();
    }
    return service;
  }

  static String _readDeviceName() {
    if (kIsWeb) return 'Web';
    try {
      final name = Platform.localHostname;
      return name.isEmpty ? 'Bilinmeyen bilgisayar' : name;
    } catch (_) {
      return 'Bilinmeyen bilgisayar';
    }
  }

  // ------------------------------------------------------------ bulut yolları

  CollectionReference<Map<String, dynamic>> get _usersCol => _firestore!
      .collection('workspaces')
      .doc(_workspaceId)
      .collection('auth_users');

  CollectionReference<Map<String, dynamic>> get _logsCol => _firestore!
      .collection('workspaces')
      .doc(_workspaceId)
      .collection('auth_logs');

  CollectionReference<Map<String, dynamic>> get _sessionsCol => _firestore!
      .collection('workspaces')
      .doc(_workspaceId)
      .collection('auth_sessions');

  // ---------------------------------------------------------------- durum

  bool get isLoggedIn => _current != null;
  AppUser? get currentUser => _current;
  DateTime? get loginAt => _loginAt;
  DateTime? get expiresAt => _expiresAt;
  List<AppUser> get users => List.unmodifiable(_users);
  List<AuditEntry> get logs => List.unmodifiable(_log);
  String get lastUsername => _prefs.getString(_lastUserKey) ?? '';

  /// Log dosyalarının bulunduğu klasör (dosya kaydı yoksa null).
  String? get logDirectory => _fileStore?.path;
  AuditFileStore? get logStore => _fileStore;

  /// Hesap dosyasının tam yolu (dosya kaydı yoksa null).
  String? get usersFilePath => _userStore?.path;

  /// Çevrimiçi oturum kontrolü açık mı (bulut bağlantısı var mı)?
  bool get onlineControlEnabled => _firestore != null;

  Duration get remaining {
    final end = _expiresAt;
    if (end == null) return Duration.zero;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Kullanıcının başka (veya bu) bilgisayarda açık oturumu varsa döner.
  /// Yalnızca admin girişinde izlenir.
  OnlineSession? sessionOf(String userId) {
    final session = _sessions[userId];
    if (session == null) return null;
    final age = DateTime.now().difference(session.heartbeatAt);
    return age < sessionStaleAfter ? session : null;
  }

  static String? get currentUid => _instance?._current?.id;
  static String? get currentUsername => _instance?._current?.username;
  static bool get isAdmin => _instance?._current?.role == UserRole.admin;

  /// Giriş yapan kullanıcının bu işlem için yetkisi var mı? Arayüzde buton /
  /// menü öğelerini göstermek ya da gizlemek için kullanılır.
  /// (Kimlik servisi yoksa — test / arka plan — her şey açık sayılır.)
  static bool can(AppPermission permission) {
    final service = _instance;
    if (service == null) return true;
    final user = service._current;
    return user != null && user.role.can(permission);
  }

  /// Menü / sayfa erişimi. Kimlik servisi yoksa (test) admin sayfaları hariç açık.
  static bool canAccessModule(String module) {
    final service = _instance;
    if (service == null) return module != 'account' && module != 'admin';
    final user = service._current;
    if (user == null) return false;
    if (module == 'admin') return user.role == UserRole.admin;
    return true;
  }

  /// Rol yetkisi yoksa [StateError] fırlatır (ekranlar zaten StateError yakalar).
  static void guard(AppPermission permission) {
    final service = _instance;
    if (service == null) return; // Kimlik servisi yok (test / arka plan)
    final user = service._current;
    if (user == null) {
      throw StateError('Bu işlem için giriş yapmalısınız.');
    }
    if (!user.role.can(permission)) {
      throw StateError(
        'Bu işlem için yetkiniz yok (rol: ${user.role.label}).',
      );
    }
  }

  // ------------------------------------------------------------- giriş/çıkış

  Future<String?> login(String username, String password) async {
    final name = username.trim();
    if (name.isEmpty) return 'Kullanıcı adını girin.';
    if (_firestore != null) {
      // Başka bilgisayarda eklenen / değiştirilen hesapların gelmesi için kısa bekle.
      await _firstUsersSync.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () {},
      );
    }
    final user = _findByName(name);
    if (user == null ||
        (user.hasPassword && _hash(user.salt, password) != user.passwordHash)) {
      _addEntry(
        username: name,
        action: AuditAction.loginFailed,
        entity: AuditEntity.session,
        details: user == null ? 'Bilinmeyen kullanıcı adı.' : 'Hatalı şifre.',
      );
      return 'Kullanıcı adı veya şifre hatalı.';
    }
    if (!user.active) {
      _addEntry(
        username: user.username,
        action: AuditAction.loginFailed,
        entity: AuditEntity.session,
        details: 'Devre dışı hesap ile giriş denendi.',
      );
      return 'Bu hesap devre dışı bırakılmış.';
    }

    // Çevrimiçi kontrol: hesap başka bir bilgisayarda açık mı?
    final blocked = await _acquireSession(user);
    if (blocked != null) {
      _addEntry(
        username: user.username,
        action: AuditAction.loginFailed,
        entity: AuditEntity.session,
        details: blocked.log,
      );
      return blocked.message;
    }

    final now = DateTime.now();
    user.lastLoginAt = now;
    _current = user;
    _loginAt = now;
    _expiresAt = now.add(sessionDuration);
    notice = null;
    sessionSerial++;
    await _prefs.setString(_lastUserKey, user.username);
    unawaited(_stampLogin(user));
    _addEntry(
      username: user.username,
      action: AuditAction.login,
      entity: AuditEntity.session,
      details:
          'Oturum açıldı ($deviceName • ${sessionDuration.inMinutes} dakika hareketsizlikte sonlanır).',
    );
    _startOnlineSession(user);
    notifyListeners();
    return null;
  }

  void logout({bool expired = false}) {
    final user = _current;
    if (user == null) return;
    _addEntry(
      username: user.username,
      action: expired ? AuditAction.sessionExpired : AuditAction.logout,
      entity: AuditEntity.session,
      details: expired
          ? '${sessionDuration.inMinutes} dakika hareketsiz kalındı (uygulama simge durumunda / arka planda olsa da süre işler); giriş ekranına yönlendirildi.'
          : 'Oturum kapatıldı.',
    );
    _releaseSession(user.id);
    _stopOnlineSession();
    _current = null;
    _loginAt = null;
    _expiresAt = null;
    notice = expired
        ? 'Oturum süreniz doldu. Güvenlik için lütfen yeniden giriş yapın.'
        : null;
    notifyListeners();
  }

  /// Oturumu dışarıdan (başka bilgisayar / admin / hesap değişikliği) kapatır.
  void _forceLogout(String reason) {
    final user = _current;
    if (user == null) return;
    _addEntry(
      username: user.username,
      action: AuditAction.logout,
      entity: AuditEntity.session,
      details: reason,
    );
    _stopOnlineSession();
    _current = null;
    _loginAt = null;
    _expiresAt = null;
    notice = reason;
    notifyListeners();
  }

  /// Kullanıcı uygulamayı kullanırken (fare / klavye / dokunma) çağrılır: oturum
  /// süresi baştan başlar. Süre zaten dolmuşsa uzatmaz, çıkış yaptırır.
  void touch() {
    final end = _expiresAt;
    if (_current == null || end == null) return;
    final now = DateTime.now();
    if (!now.isBefore(end)) {
      logout(expired: true);
      return;
    }
    _expiresAt = now.add(sessionDuration);
  }

  /// Süre dolduysa kullanıcıyı giriş ekranına atar.
  void checkSession() {
    final end = _expiresAt;
    if (_current != null && end != null && !DateTime.now().isBefore(end)) {
      logout(expired: true);
    }
  }

  // ------------------------------------------------- çevrimiçi oturum kilidi

  /// Hesabı bu bilgisayar için kilitler. Başka bilgisayarda açıksa engel döner.
  Future<({String message, String log})?> _acquireSession(AppUser user) async {
    final firestore = _firestore;
    _hasCloudSession = false;
    if (firestore == null) return null; // Çevrimiçi kontrol yok (tek cihaz)
    String? busyOn;
    try {
      final ref = _sessionsCol.doc(user.id);
      await firestore.runTransaction((transaction) async {
        busyOn = null;
        final snapshot = await transaction.get(ref);
        final data = snapshot.data();
        if (snapshot.exists && data != null) {
          final other = data['deviceId'] as String? ?? '';
          final beat = (data['heartbeatAt'] as Timestamp?)?.toDate();
          final fresh =
              beat != null &&
              DateTime.now().difference(beat) < sessionStaleAfter;
          if (other != deviceId && fresh) {
            busyOn = data['deviceName'] as String? ?? 'başka bir bilgisayar';
            return;
          }
        }
        transaction.set(ref, {
          'userId': user.id,
          'username': user.username,
          'deviceId': deviceId,
          'deviceName': deviceName,
          'startedAt': FieldValue.serverTimestamp(),
          'heartbeatAt': FieldValue.serverTimestamp(),
        });
      }).timeout(const Duration(seconds: 12));
    } catch (error) {
      debugPrint('Çevrimiçi oturum kontrolü yapılamadı: $error');
      if (user.isAdmin) {
        // Acil durum: sunucuya ulaşılamasa da admin girebilir.
        return null;
      }
      return (
        message:
            'Sunucuya ulaşılamadığı için çevrimiçi oturum kontrolü yapılamadı ve giriş engellendi. İnternet bağlantınızı kontrol edip tekrar deneyin.',
        log: 'Sunucuya ulaşılamadı; çevrimiçi oturum kontrolü yapılamadığı için giriş engellendi.',
      );
    }
    final other = busyOn;
    if (other != null) {
      return (
        message:
            'Bu hesap şu anda "$other" bilgisayarında açık. Aynı hesapla aynı anda yalnızca bir bilgisayarda oturum açılabilir; önce o bilgisayardan çıkış yapılmalı.',
        log: 'Hesap başka bir bilgisayarda açık olduğu için giriş engellendi ($other).',
      );
    }
    _hasCloudSession = true;
    return null;
  }

  void _startOnlineSession(AppUser user) {
    _stopOnlineSession(keepFlag: true);
    if (_firestore == null || !_hasCloudSession) return;
    _heartbeat = Timer.periodic(heartbeatEvery, (_) => unawaited(_beat()));
    _mySessionSub = _sessionsCol
        .doc(user.id)
        .snapshots()
        .listen(
          (snapshot) {
            if (_current?.id != user.id) return;
            if (snapshot.metadata.hasPendingWrites) return;
            if (snapshot.metadata.isFromCache && !snapshot.exists) return;
            final data = snapshot.data();
            if (!snapshot.exists || data == null) {
              _forceLogout('Oturumunuz yönetici tarafından sonlandırıldı.');
            } else if (data['deviceId'] != deviceId) {
              _forceLogout(
                'Hesabınız başka bir bilgisayarda açıldığı için bu oturum kapatıldı.',
              );
            }
          },
          onError: (Object error) =>
              debugPrint('Oturum dinlenemedi: $error'),
        );
    if (user.isAdmin) _watchAllSessions();
  }

  void _watchAllSessions() {
    _allSessionsSub = _sessionsCol.snapshots().listen(
      (snapshot) {
        final map = <String, OnlineSession>{};
        for (final doc in snapshot.docs) {
          final data = doc.data();
          map[doc.id] = OnlineSession(
            userId: doc.id,
            username: data['username'] as String? ?? '',
            deviceId: data['deviceId'] as String? ?? '',
            deviceName: data['deviceName'] as String? ?? '-',
            heartbeatAt:
                (data['heartbeatAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
          );
        }
        _sessions = map;
        sessionsChanged.value++;
      },
      onError: (Object error) => debugPrint('Oturumlar dinlenemedi: $error'),
    );
  }

  void _stopOnlineSession({bool keepFlag = false}) {
    _heartbeat?.cancel();
    _heartbeat = null;
    _mySessionSub?.cancel();
    _mySessionSub = null;
    _allSessionsSub?.cancel();
    _allSessionsSub = null;
    if (_sessions.isNotEmpty) {
      _sessions = {};
      sessionsChanged.value++;
    }
    if (!keepFlag) _hasCloudSession = false;
  }

  /// "Yaşıyorum" sinyali: kilit hâlâ bu bilgisayardaysa tazelenir.
  Future<void> _beat() async {
    final user = _current;
    final firestore = _firestore;
    if (user == null || firestore == null || !_hasCloudSession) return;
    try {
      final ref = _sessionsCol.doc(user.id);
      await firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(ref);
        if (snapshot.exists && snapshot.data()?['deviceId'] == deviceId) {
          transaction.update(ref, {'heartbeatAt': FieldValue.serverTimestamp()});
        }
      }).timeout(const Duration(seconds: 12));
    } catch (error) {
      debugPrint('Oturum sinyali gönderilemedi: $error');
    }
  }

  /// Çıkışta kilidi bırakır (kilit hâlâ bu bilgisayardaysa).
  void _releaseSession(String userId) {
    final firestore = _firestore;
    if (firestore == null || !_hasCloudSession) return;
    final ref = _sessionsCol.doc(userId);
    unawaited(
      firestore
          .runTransaction((transaction) async {
            final snapshot = await transaction.get(ref);
            if (snapshot.exists && snapshot.data()?['deviceId'] == deviceId) {
              transaction.delete(ref);
            }
          })
          .catchError((Object error) {
            debugPrint('Oturum kilidi bırakılamadı: $error');
          }),
    );
  }

  /// Admin: bir kullanıcının açık oturumunu (hangi bilgisayarda olursa olsun) sonlandırır.
  Future<String?> endSession(String userId) async {
    final denied = _adminError();
    if (denied != null) return denied;
    if (_firestore == null) return 'Çevrimiçi oturum kontrolü bu platformda kapalı.';
    final session = _sessions[userId];
    final user = _findById(userId);
    try {
      await _sessionsCol.doc(userId).delete().timeout(const Duration(seconds: 10));
    } catch (error) {
      return 'Oturum sonlandırılamadı: $error';
    }
    _addEntry(
      action: AuditAction.userUpdate,
      entity: AuditEntity.user,
      entityId: userId,
      entityName: user?.username ?? session?.username ?? '',
      details:
          'Açık oturum yönetici tarafından sonlandırıldı${session == null ? '' : ' (bilgisayar: ${session.deviceName})'}.',
      refs: [userId],
    );
    return null;
  }

  // ------------------------------------------------------ kullanıcı yönetimi

  String? _adminError() => _current?.role == UserRole.admin
      ? null
      : 'Bu işlem yalnızca admin içindir.';

  static String? _passwordError(String password) {
    if (password.isNotEmpty && password.length < 4) {
      return 'Şifre en az 4 karakter olmalı.';
    }
    return null;
  }

  Future<String?> addUser({
    required String username,
    required UserRole role,
    String password = '',
  }) async {
    final denied = _adminError();
    if (denied != null) return denied;
    final name = username.trim();
    if (name.length < 2) return 'Kullanıcı adı en az 2 karakter olmalı.';
    if (name.length > 32) return 'Kullanıcı adı en fazla 32 karakter olabilir.';
    if (role == UserRole.admin) return 'Yeni admin hesabı oluşturulamaz.';
    if (_findByName(name) != null) return 'Bu kullanıcı adı zaten kullanılıyor.';
    final passwordError = _passwordError(password);
    if (passwordError != null) return passwordError;
    final user = _newUser(
      username: name,
      role: role,
      password: password,
      createdBy: _current?.username ?? '',
    );
    final error = await _commitUser(user);
    if (error != null) return error;
    _addEntry(
      action: AuditAction.userAdd,
      entity: AuditEntity.user,
      entityId: user.id,
      entityName: user.username,
      details:
          'Rol: ${role.label} • Şifre: ${user.hasPassword ? 'belirlendi' : 'yok (şifresiz giriş)'}',
      refs: [user.id],
    );
    notifyListeners();
    return null;
  }

  Future<String?> updateUser(String id, {UserRole? role, bool? active}) async {
    final denied = _adminError();
    if (denied != null) return denied;
    final user = _findById(id);
    if (user == null) return 'Kullanıcı bulunamadı.';
    if (user.isAdmin) return 'Admin hesabının rolü ve durumu değiştirilemez.';
    if (role == UserRole.admin) return 'Admin rolü atanamaz.';
    final draft = user.copy();
    final changes = <String>[];
    if (role != null && role != draft.role) {
      changes.add('Rol: ${draft.role.label} → ${role.label}');
      draft.role = role;
    }
    if (active != null && active != draft.active) {
      changes.add(
        'Durum: ${draft.active ? 'Aktif' : 'Pasif'} → ${active ? 'Aktif' : 'Pasif'}',
      );
      draft.active = active;
    }
    if (changes.isEmpty) return null;
    final error = await _commitUser(draft);
    if (error != null) return error;
    _addEntry(
      action: AuditAction.userUpdate,
      entity: AuditEntity.user,
      entityId: draft.id,
      entityName: draft.username,
      details: changes.join(' • '),
      refs: [draft.id],
    );
    notifyListeners();
    return null;
  }

  /// Admin başka bir kullanıcının şifresini belirler / kaldırır (boş = kaldır).
  Future<String?> setUserPassword(String id, String password) async {
    final denied = _adminError();
    if (denied != null) return denied;
    final user = _findById(id);
    if (user == null) return 'Kullanıcı bulunamadı.';
    if (user.isAdmin && password.isEmpty) {
      return 'Admin hesabının şifresi boş bırakılamaz.';
    }
    final passwordError = _passwordError(password);
    if (passwordError != null) return passwordError;
    final draft = user.copy();
    _applyPassword(draft, password);
    final error = await _commitUser(draft);
    if (error != null) return error;
    _addEntry(
      action: AuditAction.passwordChange,
      entity: AuditEntity.user,
      entityId: draft.id,
      entityName: draft.username,
      details: password.isEmpty
          ? 'Şifre kaldırıldı (admin tarafından).'
          : 'Şifre yeniden belirlendi (admin tarafından).',
      refs: [draft.id],
    );
    notifyListeners();
    return null;
  }

  Future<String?> deleteUser(String id) async {
    final denied = _adminError();
    if (denied != null) return denied;
    final user = _findById(id);
    if (user == null) return 'Kullanıcı bulunamadı.';
    if (user.isAdmin) return 'Admin hesabı silinemez.';
    if (user.id == _current?.id) return 'Kendi hesabınızı silemezsiniz.';
    if (_firestore != null) {
      try {
        await _usersCol.doc(id).delete().timeout(const Duration(seconds: 10));
        await _sessionsCol.doc(id).delete().timeout(const Duration(seconds: 10));
      } catch (error) {
        return 'Buluttan silinemedi: $error';
      }
    }
    _users.removeWhere((item) => item.id == id);
    await _saveUsersLocal();
    _addEntry(
      action: AuditAction.userDelete,
      entity: AuditEntity.user,
      entityId: user.id,
      entityName: user.username,
      details: 'Kullanıcı silindi (rol: ${user.role.label}).',
      refs: [user.id],
    );
    notifyListeners();
    return null;
  }

  /// Giriş yapmış kullanıcının kendi şifresini değiştirmesi (boş = kaldır).
  Future<String?> changeOwnPassword({
    required String current,
    required String next,
  }) async {
    final user = _current;
    if (user == null) return 'Oturum açık değil.';
    if (user.hasPassword && _hash(user.salt, current) != user.passwordHash) {
      return 'Mevcut şifre hatalı.';
    }
    if (user.isAdmin && next.isEmpty) {
      return 'Admin hesabının şifresi boş bırakılamaz.';
    }
    final passwordError = _passwordError(next);
    if (passwordError != null) return passwordError;
    final draft = user.copy();
    _applyPassword(draft, next);
    final error = await _commitUser(draft);
    if (error != null) return error;
    _addEntry(
      action: AuditAction.passwordChange,
      entity: AuditEntity.user,
      entityId: draft.id,
      entityName: draft.username,
      details: next.isEmpty
          ? 'Kullanıcı kendi şifresini kaldırdı.'
          : 'Kullanıcı kendi şifresini değiştirdi.',
      refs: [draft.id],
    );
    notifyListeners();
    return null;
  }

  // ------------------------------------------- hesapların bulut ile paylaşımı

  void _startUsersSync() {
    _usersSub?.cancel();
    _usersSub = _usersCol.snapshots().listen(
      (snapshot) => unawaited(_onUsersSnapshot(snapshot)),
      onError: (Object error) {
        debugPrint('Hesaplar eşitlenemedi: $error');
        if (!_firstUsersSync.isCompleted) _firstUsersSync.complete();
      },
    );
  }

  Future<void> _onUsersSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) async {
    try {
      if (snapshot.metadata.isFromCache) return;
      final cloud = <AppUser>[];
      for (final doc in snapshot.docs) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        cloud.add(AppUser.fromJson(data));
      }
      final names = {for (final user in cloud) TurkishText.lower(user.username)};
      final synced = _prefs.getBool(_cloudSyncedKey) ?? false;
      if (!synced || cloud.isEmpty) {
        // Bu bilgisayar ilk kez eşitleniyor: yerel hesapları buluta ekle.
        for (final local in _users) {
          if (names.add(TurkishText.lower(local.username))) {
            await _cloudSetUser(local);
            cloud.add(local);
          }
        }
        await _prefs.setBool(_cloudSyncedKey, true);
      }
      _applyCloudUsers(cloud);
    } catch (error) {
      debugPrint('Hesaplar işlenemedi: $error');
    } finally {
      if (!_firstUsersSync.isCompleted) _firstUsersSync.complete();
    }
  }

  /// Buluttaki liste yetkilidir: yerel liste ve dosya buna göre yenilenir.
  void _applyCloudUsers(List<AppUser> cloud) {
    final seen = <String>{};
    final list = <AppUser>[];
    for (final user in cloud) {
      if (seen.add(TurkishText.lower(user.username))) list.add(user);
    }
    _users = list;
    if (_ensureAdminLocal()) {
      final admin = _findByName(adminUsername);
      if (admin != null) unawaited(_cloudSetUser(admin));
    }
    unawaited(_saveUsersLocal());
    final current = _current;
    if (current != null) {
      final fresh = _findById(current.id);
      if (fresh == null) {
        _forceLogout('Hesabınız silindi.');
        return;
      }
      if (!fresh.active) {
        _forceLogout('Hesabınız devre dışı bırakıldı.');
        return;
      }
      _current = fresh; // Rol / şifre değişikliği anında yansır
    }
    notifyListeners();
  }

  /// Bir hesabı önce buluta, sonra yerel listeye ve kök dizindeki dosyaya yazar.
  Future<String?> _commitUser(AppUser user) async {
    final error = await _cloudSetUser(user);
    if (error != null) return error;
    final index = _users.indexWhere((item) => item.id == user.id);
    if (index >= 0) {
      _users[index] = user;
    } else {
      _users.add(user);
    }
    if (_current?.id == user.id) _current = user;
    await _saveUsersLocal();
    return null;
  }

  Future<String?> _cloudSetUser(AppUser user) async {
    if (_firestore == null) return null;
    try {
      final data = user.toJson()..remove('id');
      await _usersCol.doc(user.id).set(data).timeout(const Duration(seconds: 10));
      return null;
    } on TimeoutException {
      return 'Sunucuya ulaşılamadı (zaman aşımı). Hesap değişiklikleri için internet gerekir.';
    } catch (error) {
      return 'Buluta kaydedilemedi: $error';
    }
  }

  /// Son giriş zamanı: yalnızca bu alan buluta yazılır (başka alanları ezmez).
  Future<void> _stampLogin(AppUser user) async {
    await _saveUsersLocal();
    if (_firestore == null) return;
    try {
      await _usersCol
          .doc(user.id)
          .set({
            'lastLoginAt': user.lastLoginAt?.toIso8601String(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 10));
    } catch (error) {
      debugPrint('Son giriş zamanı yazılamadı: $error');
    }
  }

  // ------------------------------------------------------------------- log

  /// Bir kaydın (veya ona bağlı kayıtların) işlem geçmişi; en yeni başta.
  List<AuditEntry> logsFor(String id) => [
    for (final entry in _log)
      if (entry.entityId == id || entry.refs.contains(id)) entry,
  ];

  List<AuditEntry> logsByUser(String username, {int limit = 10}) => [
    for (final entry in _log)
      if (entry.username == username) entry,
  ].take(limit).toList();

  /// Mağaza ve ekranlardan çağrılır; servis yoksa hiçbir şey yapmaz.
  static void record({
    required AuditAction action,
    required AuditEntity entity,
    String entityId = '',
    String entityName = '',
    String details = '',
    List<String> refs = const [],
  }) {
    _instance?._addEntry(
      action: action,
      entity: entity,
      entityId: entityId,
      entityName: entityName,
      details: details,
      refs: refs,
    );
  }

  void _addEntry({
    String? username,
    required AuditAction action,
    required AuditEntity entity,
    String entityId = '',
    String entityName = '',
    String details = '',
    List<String> refs = const [],
  }) {
    final now = DateTime.now();
    final entry = AuditEntry(
      id: '${now.microsecondsSinceEpoch}_${deviceId.length >= 4 ? deviceId.substring(0, 4) : deviceId}',
      at: now,
      username: username ?? _current?.username ?? '-',
      action: action,
      entity: entity,
      entityId: entityId,
      entityName: entityName,
      details: details,
      refs: [
        for (final ref in refs)
          if (ref.isNotEmpty) ref,
      ],
      device: deviceName,
    );
    _logIds.add(entry.id);
    _log.insert(0, entry);
    if (_log.length > maxLogEntries) {
      _log.removeRange(maxLogEntries, _log.length);
    }
    final store = _fileStore;
    if (store != null) {
      store.append(
        jsonEncode(entry.toJson()),
        _textLine(entry),
        user: entry.username,
      );
    } else {
      unawaited(_saveLog());
    }
    if (_firestore != null) {
      // Buluta gönder; gitmezse kuyruğa alınır ve yeniden denenir.
      _pendingUploads[entry.id] = entry;
      _savePending();
      unawaited(_uploadEntry(entry));
    }
    logChanged.value++;
    debugPrint(
      '[LOG] ${formatTime(now, seconds: true)} • ${entry.username} • '
      '${action.label} • ${entity.label} • $entityName • $details',
    );
  }

  /// "Alan: eski → yeni" biçiminde yalnızca değişen alanları özetler.
  static String changes(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) {
    final parts = <String>[];
    for (final key in after.keys) {
      final oldText = (before[key] ?? '').toString().trim();
      final newText = (after[key] ?? '').toString().trim();
      if (oldText != newText) {
        parts.add('$key: ${_shown(oldText)} → ${_shown(newText)}');
      }
    }
    return parts.isEmpty ? 'Değişiklik yapılmadı.' : parts.join(' • ');
  }

  static String _shown(String text) {
    if (text.isEmpty) return '-';
    return text.length > 60 ? '${text.substring(0, 57)}...' : text;
  }

  static String formatTime(DateTime time, {bool seconds = false}) {
    String two(int value) => value.toString().padLeft(2, '0');
    final date = '${two(time.day)}.${two(time.month)}.${time.year}';
    final clock = '${two(time.hour)}:${two(time.minute)}';
    return seconds ? '$date $clock:${two(time.second)}' : '$date $clock';
  }

  // ------------------------------------------------------------- yardımcılar

  AppUser? _findByName(String name) {
    final key = TurkishText.lower(name.trim());
    for (final user in _users) {
      if (TurkishText.lower(user.username) == key) return user;
    }
    return null;
  }

  AppUser? _findById(String id) {
    for (final user in _users) {
      if (user.id == id) return user;
    }
    return null;
  }

  AppUser _newUser({
    required String username,
    required UserRole role,
    String password = '',
    String createdBy = '',
    String? id,
  }) {
    final user = AppUser(
      id: id ?? _newId(),
      username: username.trim(),
      role: role,
      createdAt: DateTime.now(),
      createdBy: createdBy,
    );
    _applyPassword(user, password);
    return user;
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch}'
      '${_random.nextInt(9000) + 1000}';

  void _applyPassword(AppUser user, String password) {
    if (password.isEmpty) {
      user.salt = '';
      user.passwordHash = '';
      return;
    }
    user.salt = _randomHex(16);
    user.passwordHash = _hash(user.salt, password);
  }

  String _randomHex(int bytes) => List.generate(
    bytes,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  String _hash(String salt, String password) =>
      _sha256Hex(utf8.encode('$salt:$password'));

  /// Admin hesabı yoksa oluşturur; varsa rolünü/durumunu/şifre varlığını korur.
  /// Bir değişiklik yaptıysa true döner.
  bool _ensureAdminLocal() {
    var changed = false;
    final admin = _findByName(adminUsername);
    if (admin == null) {
      _users.insert(
        0,
        _newUser(
          id: _adminId,
          username: adminUsername,
          role: UserRole.admin,
          password: _defaultAdminPassword,
          createdBy: 'Sistem',
        ),
      );
      changed = true;
    } else {
      if (admin.role != UserRole.admin) {
        admin.role = UserRole.admin;
        changed = true;
      }
      if (!admin.active) {
        admin.active = true;
        changed = true;
      }
      if (!admin.hasPassword) {
        _applyPassword(admin, _defaultAdminPassword);
        changed = true;
      }
    }
    return changed;
  }

  // Hesaplar: önce kök dizindeki dosya; yoksa eski sürümün yerel hafızası.
  List<AppUser> _readUsers() {
    var raw = _userStore?.read();
    if (raw == null) {
      raw = _prefs.getString(_usersKey);
      if (raw != null && _userStore != null) {
        // Eski sürümde yerel hafızada tutulan hesapları kök dizindeki dosyaya taşı.
        try {
          _userStore!.write(jsonDecode(raw) as Object);
          unawaited(_prefs.remove(_usersKey));
        } catch (_) {}
      }
    }
    if (raw == null) return [];
    try {
      return [
        for (final item in jsonDecode(raw) as List<dynamic>)
          AppUser.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  Future<void> _saveUsersLocal() async {
    final data = [for (final user in _users) user.toJson()];
    final store = _userStore;
    if (store != null) {
      store.write(data);
    } else {
      await _prefs.setString(_usersKey, jsonEncode(data));
    }
  }

  // ------------------------------- logların bilgisayarlar arası paylaşımı

  /// Diğer bilgisayarlardaki kullanıcıların işlemlerini gerçek zamanlı alır;
  /// gelen her kayıt bu bilgisayarın kök dizinindeki log dosyalarına da yazılır.
  void _startLogsSync() {
    _logsSub?.cancel();
    final newest = _log.isEmpty ? null : _log.first.at;
    // Saat farkları için 10 dakika geriden başla; tekrarlar kimliğe göre elenir.
    final since = newest == null
        ? DateTime.fromMillisecondsSinceEpoch(0)
        : newest.subtract(const Duration(minutes: 10));
    _logsSub = _logsCol
        .where('ts', isGreaterThan: Timestamp.fromDate(since))
        .orderBy('ts')
        .snapshots()
        .listen(
          _onLogsSnapshot,
          onError: (Object error) =>
              debugPrint('Loglar eşitlenemedi: $error'),
        );
    _uploadRetry?.cancel();
    _uploadRetry = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_retryPending()),
    );
    unawaited(_retryPending());
    unawaited(_seedLogsToCloud());
  }

  void _onLogsSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    var added = false;
    for (final change in snapshot.docChanges) {
      if (change.type != DocumentChangeType.added) continue;
      final data = change.doc.data();
      if (data == null) continue;
      try {
        final map = Map<String, dynamic>.from(data);
        map['id'] = (map['id'] as String?) ?? change.doc.id;
        final entry = AuditEntry.fromJson(map);
        if (!_logIds.add(entry.id)) continue; // Zaten var (kendi işlemimiz vb.)
        _log.add(entry);
        _fileStore?.append(
          jsonEncode(entry.toJson()),
          _textLine(entry),
          user: entry.username,
        );
        added = true;
      } catch (error) {
        debugPrint('Log kaydı işlenemedi: $error');
      }
    }
    if (!added) return;
    _log.sort((a, b) => b.at.compareTo(a.at));
    if (_log.length > maxLogEntries) {
      _log.removeRange(maxLogEntries, _log.length);
    }
    if (_fileStore == null) unawaited(_saveLog());
    logChanged.value++;
  }

  Future<void> _uploadEntry(AuditEntry entry) async {
    if (_firestore == null) return;
    try {
      final data = entry.toJson();
      data['ts'] = Timestamp.fromDate(entry.at);
      await _logsCol
          .doc(entry.id)
          .set(data)
          .timeout(const Duration(seconds: 10));
      if (_pendingUploads.remove(entry.id) != null) _savePending();
    } catch (error) {
      debugPrint('Log buluta gönderilemedi (sonra yeniden denenecek): $error');
    }
  }

  Future<void> _retryPending() async {
    if (_firestore == null || _pendingUploads.isEmpty) return;
    for (final entry in List<AuditEntry>.of(_pendingUploads.values)) {
      await _uploadEntry(entry);
    }
  }

  void _loadPending() {
    final raw = _prefs.getString(_pendingKey);
    if (raw == null) return;
    try {
      for (final item in jsonDecode(raw) as List<dynamic>) {
        final entry = AuditEntry.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        _pendingUploads[entry.id] = entry;
      }
    } catch (_) {}
  }

  void _savePending() {
    if (_pendingUploads.isEmpty) {
      unawaited(_prefs.remove(_pendingKey));
      return;
    }
    unawaited(
      _prefs.setString(
        _pendingKey,
        jsonEncode([for (final e in _pendingUploads.values) e.toJson()]),
      ),
    );
  }

  /// Bu bilgisayarda önceden birikmiş logları (bir kez) buluta yükler; böylece
  /// admin ve diğer bilgisayarlar geçmiş işlemleri de görür.
  Future<void> _seedLogsToCloud() async {
    final firestore = _firestore;
    if (firestore == null || (_prefs.getBool(_logSeededKey) ?? false)) return;
    try {
      final entries = <AuditEntry>[];
      final store = _fileStore;
      if (store != null) {
        for (final line in store.readRecentJsonLines(1000000)) {
          try {
            entries.add(
              AuditEntry.fromJson(
                Map<String, dynamic>.from(jsonDecode(line) as Map),
              ),
            );
          } catch (_) {}
        }
      } else {
        entries.addAll(_log);
      }
      for (var start = 0; start < entries.length; start += 400) {
        final end = start + 400 > entries.length ? entries.length : start + 400;
        final batch = firestore.batch();
        for (final entry in entries.sublist(start, end)) {
          final data = entry.toJson();
          data['ts'] = Timestamp.fromDate(entry.at);
          batch.set(_logsCol.doc(entry.id), data);
        }
        await batch.commit().timeout(const Duration(seconds: 30));
      }
      await _prefs.setBool(_logSeededKey, true);
    } catch (error) {
      debugPrint('Eski loglar buluta yüklenemedi (sonra denenecek): $error');
    }
  }

  /// Okunabilir (txt) log satırı.
  String _textLine(AuditEntry entry) {
    String clean(String value) =>
        value.replaceAll(RegExp(r'[\r\n|]+'), ' ').trim();
    return '${formatTime(entry.at, seconds: true)} | ${clean(entry.username)} | '
        '${entry.action.label} | ${entry.entity.label} | '
        '${clean(entry.entityName)} | ${clean(entry.details)} | ${clean(entry.device)}';
  }

  List<AuditEntry> _readLog() {
    final store = _fileStore;
    if (store == null) return _readLegacyPrefsLog();
    // Önceki sürümde yerel hafızada tutulan loglar varsa dosyaya taşı.
    final legacy = _readLegacyPrefsLog();
    if (legacy.isNotEmpty) {
      for (final entry in legacy.reversed) {
        store.append(
          jsonEncode(entry.toJson()),
          _textLine(entry),
          user: entry.username,
        );
      }
      unawaited(_prefs.remove(_logKey));
    }
    final loaded = <AuditEntry>[];
    for (final line in store.readRecentJsonLines(maxLogEntries).reversed) {
      try {
        loaded.add(
          AuditEntry.fromJson(
            Map<String, dynamic>.from(jsonDecode(line) as Map),
          ),
        );
      } catch (_) {
        // Bozuk satırı atla.
      }
    }
    // Bilgisayarlardan gelen kayıtlar farklı sırada eklenmiş olabilir.
    loaded.sort((a, b) => b.at.compareTo(a.at));
    return loaded;
  }

  List<AuditEntry> _readLegacyPrefsLog() {
    final raw = _prefs.getString(_logKey);
    if (raw == null) return [];
    try {
      return [
        for (final item in jsonDecode(raw) as List<dynamic>)
          AuditEntry.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  Future<void> _saveLog() async {
    try {
      await _prefs.setString(
        _logKey,
        jsonEncode([for (final entry in _log) entry.toJson()]),
      );
    } catch (error) {
      debugPrint('İşlem logu kaydedilemedi: $error');
    }
  }
}

// ------------------------------------------------------------------ SHA-256

const List<int> _sha256K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, //
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int value, int count) =>
    ((value >>> count) | (value << (32 - count))) & 0xffffffff;

String _sha256Hex(List<int> message) {
  final h = <int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];
  final bitLength = message.length * 8;
  final data = <int>[...message, 0x80];
  while (data.length % 64 != 56) {
    data.add(0);
  }
  for (var i = 7; i >= 0; i--) {
    data.add((bitLength >>> (i * 8)) & 0xff);
  }
  final w = List<int>.filled(64, 0);
  for (var offset = 0; offset < data.length; offset += 64) {
    for (var i = 0; i < 16; i++) {
      final j = offset + i * 4;
      w[i] =
          ((data[j] << 24) |
              (data[j + 1] << 16) |
              (data[j + 2] << 8) |
              data[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0];
    var b = h[1];
    var c = h[2];
    var d = h[3];
    var e = h[4];
    var f = h[5];
    var g = h[6];
    var hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (hh + s1 + ch + _sha256K[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  return h.map((value) => value.toRadixString(16).padLeft(8, '0')).join();
}
'@
$metin1 = @'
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
'@
$metin2 = @'
import 'package:flutter/material.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/contract_history_entry.dart';
import '../../../models/contract_model.dart';
import '../../../shared/widgets/space_form.dart';

IconData auditActionIcon(AuditAction action) => switch (action) {
  AuditAction.add => Icons.add_circle_outline,
  AuditAction.update => Icons.edit_outlined,
  AuditAction.delete => Icons.delete_outline,
  AuditAction.extend => Icons.autorenew,
  AuditAction.end => Icons.event_available_outlined,
  AuditAction.activate => Icons.play_circle_outline,
  AuditAction.payment => Icons.payments_outlined,
  AuditAction.login => Icons.login,
  AuditAction.logout => Icons.logout,
  AuditAction.loginFailed => Icons.gpp_bad_outlined,
  AuditAction.sessionExpired => Icons.timer_off_outlined,
  AuditAction.userAdd => Icons.person_add_alt_1_outlined,
  AuditAction.userUpdate => Icons.manage_accounts_outlined,
  AuditAction.userDelete => Icons.person_remove_outlined,
  AuditAction.passwordChange => Icons.key_outlined,
};

Color auditActionColor(AuditAction action) => switch (action) {
  AuditAction.add || AuditAction.activate || AuditAction.login => AppColors.success,
  AuditAction.update ||
  AuditAction.userUpdate ||
  AuditAction.passwordChange ||
  AuditAction.payment => AppColors.primary,
  AuditAction.delete ||
  AuditAction.userDelete ||
  AuditAction.loginFailed => AppColors.danger,
  AuditAction.extend ||
  AuditAction.end ||
  AuditAction.sessionExpired => AppColors.warning,
  AuditAction.logout || AuditAction.userAdd => AppColors.textSecondary,
};

/// Tek bir işlem satırı: ne yapıldı, kim yaptı, ne zaman, ne değişti.
class AuditEntryTile extends StatelessWidget {
  const AuditEntryTile({
    super.key,
    required this.entry,
    this.showEntity = true,
  });

  final AuditEntry entry;
  final bool showEntity; // Kayıt türünü ve adını da göster

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = auditActionColor(entry.action);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(auditActionIcon(entry.action), color: color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: entry.action.label,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (showEntity)
                        TextSpan(
                          text: '  •  ${entry.entity.label}',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      if (showEntity && entry.entityName.isNotEmpty)
                        TextSpan(
                          text: '  —  ${entry.entityName}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                if (entry.details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    entry.details,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 14,
                  runSpacing: 2,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_outline,
                          size: 14,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          entry.username,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (entry.device.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.computer_outlined,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            entry.device,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule,
                          size: 14,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          AuthService.formatTime(entry.at, seconds: true),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Kayıt bilgisi": bir sözleşme / rezervasyon / reklam alanı / müşteri için
/// yapılan tüm işlemleri ve işlemi yapan kullanıcıyı liste halinde gösterir.
/// Reklam alanı ve müşteride, ona bağlı sözleşme/rezervasyon işlemleri de görünür.
Future<void> showRecordInfoDialog(
  BuildContext context, {
  required String entityId,
  required String title,
  required String kind,
  ContractModel? contract,
}) {
  final auth = AuthService.instance;

  // Kayıt için yapılan tüm işlemler (TÜM kullanıcılar, TÜM bilgisayarlar).
  // Diğer kullanıcıların yeni işlemleri pencere açıkken bile canlı eklenir.
  List<AuditEntry> collect() {
    final entries = <AuditEntry>[
      ...(auth?.logsFor(entityId) ?? const <AuditEntry>[]),
    ];
    // Günlük özelliğinden önceki sözleşme geçmişi (işlemi yapan bilinmiyor).
    if (contract != null) {
      for (final history in contract.history) {
        if (history.actorUsername != null) continue;
        entries.add(
          AuditEntry(
            id: 'eski-${history.occurredAt.microsecondsSinceEpoch}',
            at: history.occurredAt,
            username: 'Bilinmiyor (eski kayıt)',
            action: switch (history.action) {
              ContractHistoryAction.created => AuditAction.add,
              ContractHistoryAction.renewed => AuditAction.extend,
              ContractHistoryAction.ended => AuditAction.end,
              ContractHistoryAction.activated => AuditAction.activate,
              ContractHistoryAction.assigned => AuditAction.update,
            },
            entity: AuditEntity.contract,
            details: 'Önceki sistem geçmişinden alındı.',
          ),
        );
      }
      entries.sort((a, b) => b.at.compareTo(a.at));
    }
    return entries;
  }

  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colors = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        clipBehavior: Clip.antiAlias,
        titlePadding: EdgeInsets.zero,
        contentPadding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
        title: SpaceDialogHeader(
          icon: Icons.history_edu_outlined,
          title: 'Kayıt bilgisi',
          subtitle: '$kind  •  $title',
        ),
        content: SizedBox(
          width: 580,
          child: ListenableBuilder(
            listenable: Listenable.merge([
              if (auth != null) auth.logChanged,
            ]),
            builder: (context, _) {
              final entries = collect();
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'Bu kayıt için işlem günlüğü bulunamadı. Kayıt, '
                          'günlük tutulmaya başlanmadan önce oluşturulmuş olabilir.',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      )
                    else ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          '${entries.length} işlem • tüm kullanıcılar (en yeni üstte)',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      for (final entry in entries)
                        AuditEntryTile(
                          entry: entry,
                          showEntity: entry.entityId != entityId,
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kapat'),
          ),
        ],
      );
    },
  );
}
'@

    $s = Get-Src 'lib\core\services\auth_service.dart'
    $s.Text = $metin0.Replace("`r`n", "`n") + "`n"

    $s = Get-Src 'lib\core\services\audit_file_store.dart'
    $s.Text = $metin1.Replace("`r`n", "`n") + "`n"

    $s = Get-Src 'lib\features\auth\widgets\record_info_dialog.dart'
    $s.Text = $metin2.Replace("`r`n", "`n") + "`n"

    $s = Get-Src 'lib\features\admin\screens\admin_panel_screen.dart'
    $yedekMetin = $s.Text
    try {
$pat = @'
label: const Text\('Metin logunu aç'\),\s*\),
'@
$txt = @'

            OutlinedButton.icon(
              onPressed: store.openUsersFolder,
              icon: const Icon(Icons.people_outline),
              label: const Text('Kullanıcı logları'),
            ),
'@
Edit-After $s $pat $txt
    } catch {
        $s.Text = $yedekMetin
        Write-Warning "Yönetim Paneli'ne 'Kullanıcı logları' düğmesi eklenemedi (atlandı): $($_.Exception.Message)"
    }

    $damga = Get-Date -Format 'yyyyMMdd_HHmmss'
    $yedekDizin = Join-Path $YedekKoku $damga
    New-Item -ItemType Directory -Force -Path $yedekDizin | Out-Null
    foreach ($src in $script:Files.Values) {
        $hedef = Join-Path $yedekDizin $src.Rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $hedef) | Out-Null
        Copy-Item -LiteralPath $src.Path -Destination $hedef -Force
    }
    [System.IO.File]::WriteAllText((Join-Path $yedekDizin 'yeni_dosyalar.txt'), '', (New-Object System.Text.UTF8Encoding($false)))
    foreach ($src in $script:Files.Values) {
        Write-Source $src
        Write-Host "  güncellendi : $($src.Rel)"
    }
    Write-Host ''
    Write-Host "Yama tamam. Yedek: $yedekDizin" -ForegroundColor Green
    Write-Host 'Loglar: <uygulama klasörü>\loglar\  (islem_loglari.txt + kullanicilar\<ad>.txt)'
    Write-Host 'Sonraki adım: flutter analyze  ->  flutter run -d windows'
    Write-Host 'Geri almak için: .\yama_tum_loglar.ps1 -GeriAl'
}
catch {
    Write-Host ''
    Write-Host 'YAMA UYGULANMADI (hiçbir dosya değiştirilmedi):' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
