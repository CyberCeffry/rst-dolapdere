# =====================================================================
#  yama_maksimum_kalici.ps1   (8. yama)
#  - Pencere maximized acilir ve ACILISTA ESKI BOYUTA DONMEZ.
#    Neden donuyordu: Flutter'in Windows baslaticisi pencereyi ilk karede
#    "normal boyutta" gosterir; bu, erken verilen buyutme komutunu geri alir.
#    Cozum: pencere gorunur olana kadar beklenir, sonra buyutulur ve acilista
#    eski boyuta donerse (~2,5 sn kararli kalana kadar) tekrar buyutulur.
#    Bundan sonra pencereye karisilmaz; kullanici boyutu serbestce degistirir.
#  - windows/runner/win32_window.cpp varsa ilk gosterim de SW_SHOWMAXIMIZED olur
#    (titreme olmaz). Dosya yoksa/kalip uymazsa sadece uyari verilir.
#
#  ON KOSUL: yama_maksimum_ekran.ps1 uygulanmis olmali.
#
#  KULLANIM (proje kokunden):
#     powershell -ExecutionPolicy Bypass -File .\yama_maksimum_kalici.ps1
#
#  KODLAMA GUVENLIGI:
#   * Bu dosya SADECE ASCII karakter icerir; Turkce karakterler \uXXXX
#     olarak yazilidir ve calisirken gercek karaktere cevrilir.
#   * Dart dosyalari .NET ile UTF-8 okunur/yazilir (Get-Content / Set-Content yok).
#   * CRLF/LF ve BOM durumu aynen korunur.
#   * Once tum yamalar bellekte dogrulanir; biri uymazsa HICBIR dosya yazilmaz.
# =====================================================================
param(
    [string]$Root = (Get-Location).Path
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Un([string]$s) {
    $s = $s.Replace("`r`n", "`n")
    $ev = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        [string][char][Convert]::ToInt32($m.Groups[1].Value, 16)
    }
    return [regex]::Replace($s, '\\u([0-9A-Fa-f]{4})', $ev)
}

$patches = New-Object System.Collections.ArrayList

function Add-Replace([string]$file, [string]$anchor, [string]$text) {
    [void]$patches.Add([pscustomobject]@{ File = $file; Anchor = (Un $anchor); Text = (Un $text) })
}

# ---------------------------------------------------------------------
# YAMA TANIMLARI
# ---------------------------------------------------------------------
$a = @'
typedef _IsZoomedNative = Int32 Function(IntPtr hWnd);
'@
$r = @'
typedef _IsWindowVisibleNative = Int32 Function(IntPtr hWnd);
typedef _IsWindowVisibleDart = int Function(int hWnd);

typedef _IsZoomedNative = Int32 Function(IntPtr hWnd);
'@
Add-Replace 'lib/core/utils/window_focus_helper.dart' $a $r

$a = @'
  /// Uygulama penceresini her ko\u015Fulda Maksimum (maximized) ekran modunda a\u00E7ar.
  /// Pencere hen\u00FCz olu\u015Fmad\u0131ysa k\u0131sa aral\u0131klarla birka\u00E7 kez dener; zaten
  /// b\u00FCy\u00FCt\u00FClm\u00FC\u015Fse dokunmaz. Hata olsa bile uygulama normal \u015Fekilde a\u00E7\u0131l\u0131r.
  static Future<void> maximize() async {
    if (!Platform.isWindows) return;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final findWindowEx = user32
          .lookupFunction<_FindWindowExWNative, _FindWindowExWDart>(
            'FindWindowExW',
          );
      final getWindowThreadProcessId = user32
          .lookupFunction<
            _GetWindowThreadProcessIdNative,
            _GetWindowThreadProcessIdDart
          >('GetWindowThreadProcessId');
      final getCurrentProcessId = kernel32
          .lookupFunction<_GetCurrentProcessIdNative, _GetCurrentProcessIdDart>(
            'GetCurrentProcessId',
          );
      final isZoomed = user32.lookupFunction<_IsZoomedNative, _IsZoomedDart>(
        'IsZoomed',
      );
      final showWindow = user32
          .lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');

      // Flutter Windows uygulamas\u0131n\u0131n standart pencere s\u0131n\u0131f\u0131 ad\u0131
      final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
      final processIdPtr = calloc<Uint32>();
      try {
        final ownProcessId = getCurrentProcessId();
        for (var attempt = 0; attempt < 25; attempt++) {
          // Ayn\u0131 s\u0131n\u0131ftaki pencereler aras\u0131nda BU s\u00FCrece ait olan\u0131 bul.
          var hwnd = findWindowEx(0, 0, className, nullptr);
          while (hwnd != 0) {
            getWindowThreadProcessId(hwnd, processIdPtr);
            if (processIdPtr.value == ownProcessId) break;
            hwnd = findWindowEx(0, hwnd, className, nullptr);
          }
          if (hwnd != 0) {
            if (isZoomed(hwnd) == 0) showWindow(hwnd, 3); // SW_MAXIMIZE = 3
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      } finally {
        calloc.free(className);
        calloc.free(processIdPtr);
      }
    } catch (_) {
      // Pencere b\u00FCy\u00FCtme ba\u015Far\u0131s\u0131z olsa bile uygulama normal a\u00E7\u0131ls\u0131n.
    }
  }


'@
$r = @'
  /// Uygulama penceresini her ko\u015Fulda Maksimum (maximized) ekran modunda a\u00E7ar
  /// ve a\u00E7\u0131l\u0131\u015F s\u0131ras\u0131nda durum oturana kadar korur.
  ///
  /// Flutter'\u0131n Windows ba\u015Flat\u0131c\u0131s\u0131 pencereyi ilk karede "normal boyutta"
  /// g\u00F6sterir ve bu, erken verilen b\u00FCy\u00FCtme komutunu eski boyuta d\u00F6nd\u00FCr\u00FCr.
  /// Bu y\u00FCzden pencere g\u00F6r\u00FCn\u00FCr olana kadar beklenir, sonra b\u00FCy\u00FCt\u00FCl\u00FCr; a\u00E7\u0131l\u0131\u015Fta
  /// pencere eski boyuta d\u00F6nerse yakla\u015F\u0131k 2,5 sn kararl\u0131 kalana kadar tekrar
  /// b\u00FCy\u00FCt\u00FCl\u00FCr. Ondan sonra pencereye kar\u0131\u015F\u0131lmaz: kullan\u0131c\u0131 boyutu istedi\u011Fi
  /// gibi de\u011Fi\u015Ftirebilir, de\u011Fi\u015Ftirmezse pencere b\u00FCy\u00FCt\u00FClm\u00FC\u015F kal\u0131r.
  static Future<void> maximize() async {
    if (!Platform.isWindows) return;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final findWindowEx = user32
          .lookupFunction<_FindWindowExWNative, _FindWindowExWDart>(
            'FindWindowExW',
          );
      final getWindowThreadProcessId = user32
          .lookupFunction<
            _GetWindowThreadProcessIdNative,
            _GetWindowThreadProcessIdDart
          >('GetWindowThreadProcessId');
      final getCurrentProcessId = kernel32
          .lookupFunction<_GetCurrentProcessIdNative, _GetCurrentProcessIdDart>(
            'GetCurrentProcessId',
          );
      final isZoomed = user32.lookupFunction<_IsZoomedNative, _IsZoomedDart>(
        'IsZoomed',
      );
      final isIconic = user32.lookupFunction<_IsIconicNative, _IsIconicDart>(
        'IsIconic',
      );
      final isWindowVisible = user32
          .lookupFunction<_IsWindowVisibleNative, _IsWindowVisibleDart>(
            'IsWindowVisible',
          );
      final showWindow = user32
          .lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');

      // Flutter Windows uygulamas\u0131n\u0131n standart pencere s\u0131n\u0131f\u0131 ad\u0131
      final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
      final processIdPtr = calloc<Uint32>();
      try {
        final ownProcessId = getCurrentProcessId();
        final startedAt = DateTime.now();
        DateTime? stableSince;
        while (DateTime.now().difference(startedAt) <
            const Duration(seconds: 15)) {
          // Ayn\u0131 s\u0131n\u0131ftaki pencereler aras\u0131nda BU s\u00FCrece ait olan\u0131 bul.
          var hwnd = findWindowEx(0, 0, className, nullptr);
          while (hwnd != 0) {
            getWindowThreadProcessId(hwnd, processIdPtr);
            if (processIdPtr.value == ownProcessId) break;
            hwnd = findWindowEx(0, hwnd, className, nullptr);
          }
          if (hwnd != 0) {
            // Simge durumundaysa (kullan\u0131c\u0131/k\u0131sayol k\u00FC\u00E7\u00FCltt\u00FCyse) kar\u0131\u015Fma.
            if (isIconic(hwnd) != 0) return;
            final waited = DateTime.now().difference(startedAt);
            // Ba\u015Flat\u0131c\u0131 pencereyi g\u00F6r\u00FCn\u00FCr yapana kadar bekle (en fazla 3 sn).
            final ready =
                isWindowVisible(hwnd) != 0 ||
                waited > const Duration(seconds: 3);
            if (ready) {
              if (isZoomed(hwnd) == 0) {
                showWindow(hwnd, 3); // SW_MAXIMIZE = 3
                stableSince = null;
              } else {
                final since = stableSince ??= DateTime.now();
                if (DateTime.now().difference(since) >=
                    const Duration(milliseconds: 2500)) {
                  return;
                }
              }
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      } finally {
        calloc.free(className);
        calloc.free(processIdPtr);
      }
    } catch (_) {
      // Pencere b\u00FCy\u00FCtme ba\u015Far\u0131s\u0131z olsa bile uygulama normal a\u00E7\u0131ls\u0131n.
    }
  }


'@
Add-Replace 'lib/core/utils/window_focus_helper.dart' $a $r


# ---------------------------------------------------------------------
# UYGULAMA
# ---------------------------------------------------------------------
Write-Host ''
Write-Host '=== Maksimum kalici yama ===' -ForegroundColor Cyan
Write-Host ('Proje koku: ' + $Root)

$state = [ordered]@{}
foreach ($p in $patches) {
    if (-not $state.Contains($p.File)) {
        $path = Join-Path $Root ($p.File.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        if (-not (Test-Path -LiteralPath $path)) {
            throw ('Dosya bulunamadi: ' + $path + '  (Scripti proje kokunden calistirin veya -Root verin)')
        }
        $bytes = [System.IO.File]::ReadAllBytes($path)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $raw = $Utf8NoBom.GetString($bytes)
        if ($hasBom) { $raw = $raw.Substring(1) }
        $state[$p.File] = [pscustomobject]@{
            Path     = $path
            Bom      = $hasBom
            Crlf     = $raw.Contains("`r`n")
            Text     = $raw.Replace("`r`n", "`n")
            Original = $bytes
        }
    }
}

$fh = $state['lib/core/utils/window_focus_helper.dart'].Text

# On kosul: 7. yama (maximize) uygulanmis olmali
if (-not $fh.Contains('maximize()')) {
    throw 'Once yama_maksimum_ekran.ps1 uygulanmalidir (window_focus_helper.dart icinde maximize() yok).'
}

# Bu yama daha once uygulandi mi?
if ($fh.Contains('isWindowVisible')) {
    Write-Host 'ATLANDI: Bu yama zaten uygulanmis gorunuyor. Hicbir degisiklik yapilmadi.' -ForegroundColor Yellow
    return
}

$sira = 0
foreach ($p in $patches) {
    $sira++
    $s = $state[$p.File]
    $first = $s.Text.IndexOf($p.Anchor, [System.StringComparison]::Ordinal)
    if ($first -lt 0) {
        throw ('Yama #' + $sira + ' icin aranan kod ' + $p.File + ' icinde BULUNAMADI. Dosya degismis olabilir. Hicbir dosya yazilmadi.')
    }
    $second = $s.Text.IndexOf($p.Anchor, $first + 1, [System.StringComparison]::Ordinal)
    if ($second -ge 0) {
        throw ('Yama #' + $sira + ' icin aranan kod ' + $p.File + ' icinde BIRDEN FAZLA yerde var. Hicbir dosya yazilmadi.')
    }
    $s.Text = $s.Text.Substring(0, $first) + $p.Text + $s.Text.Substring($first + $p.Anchor.Length)
}

foreach ($key in $state.Keys) {
    $s = $state[$key]
    $bak = $s.Path + '.bak_kalici'
    if (-not (Test-Path -LiteralPath $bak)) {
        [System.IO.File]::WriteAllBytes($bak, $s.Original)
    }
    $out = $s.Text
    if ($s.Crlf) { $out = $out.Replace("`n", "`r`n") }
    $enc = New-Object System.Text.UTF8Encoding($s.Bom)
    [System.IO.File]::WriteAllText($s.Path, $out, $enc)
    Write-Host ('YAZILDI : ' + $key) -ForegroundColor Green
}

# ---------------------------------------------------------------------
# 3) Windows runner (yerel): pencere ilk gosterimde maximized olsun
#    Bu adim ISTEGE BAGLIDIR; dosya/kalip bulunamazsa sadece uyari verir.
# ---------------------------------------------------------------------
$nativeRel = 'windows/runner/win32_window.cpp'
$nativePath = Join-Path $Root ($nativeRel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
if (-not (Test-Path -LiteralPath $nativePath)) {
    Write-Host ('UYARI   : ' + $nativeRel + ' bulunamadi; yerel adim atlandi (Dart tarafi yine de pencereyi buyutur).') -ForegroundColor Yellow
}
else {
    $nBytes = [System.IO.File]::ReadAllBytes($nativePath)
    $nBom = ($nBytes.Length -ge 3 -and $nBytes[0] -eq 0xEF -and $nBytes[1] -eq 0xBB -and $nBytes[2] -eq 0xBF)
    $nRaw = $Utf8NoBom.GetString($nBytes)
    if ($nBom) { $nRaw = $nRaw.Substring(1) }
    $pattern = 'ShowWindow\(\s*window_handle_\s*,\s*SW_SHOWNORMAL\s*\)'
    $hits = [regex]::Matches($nRaw, $pattern)
    if ($hits.Count -eq 1) {
        $nBak = $nativePath + '.bak_kalici'
        if (-not (Test-Path -LiteralPath $nBak)) { [System.IO.File]::WriteAllBytes($nBak, $nBytes) }
        $nNew = [regex]::Replace($nRaw, $pattern, 'ShowWindow(window_handle_, SW_SHOWMAXIMIZED)')
        [System.IO.File]::WriteAllText($nativePath, $nNew, (New-Object System.Text.UTF8Encoding($nBom)))
        Write-Host ('YAZILDI : ' + $nativeRel) -ForegroundColor Green
    }
    elseif ($nRaw.Contains('SW_SHOWMAXIMIZED')) {
        Write-Host ('ATLANDI : ' + $nativeRel + ' zaten SW_SHOWMAXIMIZED kullaniyor.') -ForegroundColor Yellow
    }
    else {
        Write-Host ('UYARI   : ' + $nativeRel + ' icinde beklenen kalip bulunamadi; yerel adim atlandi (Dart tarafi yine de pencereyi buyutur).') -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host 'Tamamlandi. Sonraki adimlar:' -ForegroundColor Cyan
Write-Host '  1) flutter analyze'
Write-Host '  2) Calisan uygulamayi kapatip yeniden derleyin: flutter run'
Write-Host 'Geri almak icin: her dosyanin yanindaki .bak_kalici yedegini geri kopyalayin.'