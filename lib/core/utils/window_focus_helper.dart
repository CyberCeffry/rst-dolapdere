import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef _FindWindowWNative =
    IntPtr Function(Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);
typedef _FindWindowWDart =
    int Function(Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);

typedef _IsIconicNative = Int32 Function(IntPtr hWnd);
typedef _IsIconicDart = int Function(int hWnd);

typedef _ShowWindowNative = Int32 Function(IntPtr hWnd, Int32 nCmdShow);
typedef _ShowWindowDart = int Function(int hWnd, int nCmdShow);

typedef _GetForegroundWindowNative = IntPtr Function();
typedef _GetForegroundWindowDart = int Function();

typedef _GetWindowThreadProcessIdNative =
    Uint32 Function(IntPtr hWnd, Pointer<Uint32> lpdwProcessId);
typedef _GetWindowThreadProcessIdDart =
    int Function(int hWnd, Pointer<Uint32> lpdwProcessId);

typedef _GetCurrentThreadIdNative = Uint32 Function();
typedef _GetCurrentThreadIdDart = int Function();

typedef _AttachThreadInputNative =
    Int32 Function(Uint32 idAttach, Uint32 idAttachTo, Int32 fAttach);
typedef _AttachThreadInputDart =
    int Function(int idAttach, int idAttachTo, int fAttach);

typedef _SetForegroundWindowNative = Int32 Function(IntPtr hWnd);
typedef _SetForegroundWindowDart = int Function(int hWnd);

typedef _BringWindowToTopNative = Int32 Function(IntPtr hWnd);
typedef _BringWindowToTopDart = int Function(int hWnd);

typedef _FindWindowExWNative =
    IntPtr Function(
      IntPtr hWndParent,
      IntPtr hWndChildAfter,
      Pointer<Utf16> lpszClass,
      Pointer<Utf16> lpszWindow,
    );
typedef _FindWindowExWDart =
    int Function(
      int hWndParent,
      int hWndChildAfter,
      Pointer<Utf16> lpszClass,
      Pointer<Utf16> lpszWindow,
    );

typedef _IsWindowVisibleNative = Int32 Function(IntPtr hWnd);
typedef _IsWindowVisibleDart = int Function(int hWnd);

typedef _IsZoomedNative = Int32 Function(IntPtr hWnd);
typedef _IsZoomedDart = int Function(int hWnd);

typedef _GetCurrentProcessIdNative = Uint32 Function();
typedef _GetCurrentProcessIdDart = int Function();

class WindowFocusHelper {
  /// Uygulama penceresini her koşulda Maksimum (maximized) ekran modunda açar
  /// ve açılış sırasında durum oturana kadar korur.
  ///
  /// Flutter'ın Windows başlatıcısı pencereyi ilk karede "normal boyutta"
  /// gösterir ve bu, erken verilen büyütme komutunu eski boyuta döndürür.
  /// Bu yüzden pencere görünür olana kadar beklenir, sonra büyütülür; açılışta
  /// pencere eski boyuta dönerse yaklaşık 2,5 sn kararlı kalana kadar tekrar
  /// büyütülür. Sonraki tekrar açılışlar [keepMaximizedOnReopen] ile izlenir.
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

      // Flutter Windows uygulamasının standart pencere sınıfı adı
      final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
      final processIdPtr = calloc<Uint32>();
      try {
        final ownProcessId = getCurrentProcessId();
        final startedAt = DateTime.now();
        DateTime? stableSince;
        while (DateTime.now().difference(startedAt) <
            const Duration(seconds: 15)) {
          // Aynı sınıftaki pencereler arasında BU sürece ait olanı bul.
          var hwnd = findWindowEx(0, 0, className, nullptr);
          while (hwnd != 0) {
            getWindowThreadProcessId(hwnd, processIdPtr);
            if (processIdPtr.value == ownProcessId) break;
            hwnd = findWindowEx(0, hwnd, className, nullptr);
          }
          if (hwnd != 0) {
            // Simge durumundaysa (kullanıcı/kısayol küçülttüyse) karışma.
            if (isIconic(hwnd) != 0) return;
            final waited = DateTime.now().difference(startedAt);
            // Başlatıcı pencereyi görünür yapana kadar bekle (en fazla 3 sn).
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
      // Pencere büyütme başarısız olsa bile uygulama normal açılsın.
    }
  }

  static Timer? _reopenWatcher;

  /// Pencere gizliyken veya simge durumundayken tekrar açılırsa büyütür.
  /// Geri açılıştan sonraki 2 sn dışında kullanıcının boyutlandırmasına
  /// karışmaz.
  static void keepMaximizedOnReopen() {
    if (!Platform.isWindows || _reopenWatcher != null) return;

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
    final isWindowVisible = user32
        .lookupFunction<_IsWindowVisibleNative, _IsWindowVisibleDart>(
          'IsWindowVisible',
        );
    final isIconic = user32.lookupFunction<_IsIconicNative, _IsIconicDart>(
      'IsIconic',
    );
    final isZoomed = user32.lookupFunction<_IsZoomedNative, _IsZoomedDart>(
      'IsZoomed',
    );
    final showWindow = user32
        .lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');

    // İzleyici uygulama boyunca çalıştığı için bu bellek bir kez ayrılır.
    final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final processIdPtr = calloc<Uint32>();
    final ownProcessId = getCurrentProcessId();

    var wasAway = false;
    DateTime? enforceUntil;

    _reopenWatcher = Timer.periodic(const Duration(milliseconds: 200), (_) {
      // Bu sürece ait Flutter penceresini bul.
      var hwnd = findWindowEx(0, 0, className, nullptr);
      while (hwnd != 0) {
        getWindowThreadProcessId(hwnd, processIdPtr);
        if (processIdPtr.value == ownProcessId) break;
        hwnd = findWindowEx(0, hwnd, className, nullptr);
      }
      if (hwnd == 0) return;

      final isAway = isWindowVisible(hwnd) == 0 || isIconic(hwnd) != 0;
      if (isAway) {
        wasAway = true;
        enforceUntil = null;
        return;
      }

      if (wasAway) {
        wasAway = false;
        // Açan kod hemen ardından eski boyuta döndürebilir; 2 sn boyunca koru.
        enforceUntil = DateTime.now().add(const Duration(seconds: 2));
      }

      final until = enforceUntil;
      if (until != null &&
          DateTime.now().isBefore(until) &&
          isZoomed(hwnd) == 0) {
        showWindow(hwnd, 3); // SW_MAXIMIZE
      }
    });
  }

  static void bringToFront() {
    if (!Platform.isWindows) return;

    final user32 = DynamicLibrary.open('user32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');

    final findWindow = user32
        .lookupFunction<_FindWindowWNative, _FindWindowWDart>('FindWindowW');
    final showWindow = user32
        .lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');
    final getForegroundWindow = user32
        .lookupFunction<_GetForegroundWindowNative, _GetForegroundWindowDart>(
          'GetForegroundWindow',
        );
    final getWindowThreadProcessId = user32
        .lookupFunction<
          _GetWindowThreadProcessIdNative,
          _GetWindowThreadProcessIdDart
        >('GetWindowThreadProcessId');
    final getCurrentThreadId = kernel32
        .lookupFunction<_GetCurrentThreadIdNative, _GetCurrentThreadIdDart>(
          'GetCurrentThreadId',
        );
    final attachThreadInput = user32
        .lookupFunction<_AttachThreadInputNative, _AttachThreadInputDart>(
          'AttachThreadInput',
        );
    final setForegroundWindow = user32
        .lookupFunction<_SetForegroundWindowNative, _SetForegroundWindowDart>(
          'SetForegroundWindow',
        );
    final bringWindowToTop = user32
        .lookupFunction<_BringWindowToTopNative, _BringWindowToTopDart>(
          'BringWindowToTop',
        );

    // Flutter Windows uygulamasının standart pencere sınıfı adı
    final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final hwnd = findWindow(className, nullptr);
    calloc.free(className);

    if (hwnd == 0) return;

    // 1. Gizli, küçültülmüş veya normal boyutta olsa da büyütülmüş aç.
    showWindow(hwnd, 3); // SW_MAXIMIZE = 3

    // 2. Windows'un odak çalma engelini aşarak pencereyi en öne zorla
    final fgHwnd = getForegroundWindow();
    final fgThreadId = fgHwnd != 0
        ? getWindowThreadProcessId(fgHwnd, nullptr)
        : 0;
    final currentThreadId = getCurrentThreadId();

    if (fgThreadId != 0 && fgThreadId != currentThreadId) {
      attachThreadInput(currentThreadId, fgThreadId, 1);
      setForegroundWindow(hwnd);
      bringWindowToTop(hwnd);
      attachThreadInput(currentThreadId, fgThreadId, 0);
    } else {
      setForegroundWindow(hwnd);
      bringWindowToTop(hwnd);
    }
  }
}
