import 'dart:async'; // unawaited() gibi asenkron yardımcılar için

import 'package:cloud_firestore/cloud_firestore.dart'; // Firestore (bulut veritabanı) sınıfları
import 'package:firebase_core/firebase_core.dart'; // Firebase'i başlatan çekirdek paket
import 'package:flutter/foundation.dart'; // kIsWeb ve defaultTargetPlatform için
import 'package:flutter/material.dart'; // Material arayüz bileşenleri (MaterialApp, Widget vb.)
import 'package:flutter_localizations/flutter_localizations.dart'; // Türkçe tarih/metin yerelleştirmesi

import 'core/services/auth_service.dart'; // Giriş, rol ve işlem günlüğü servisi
import 'features/auth/screens/login_screen.dart'; // Giriş ekranı + saatlik oturum kapısı
import 'core/services/app_store.dart'; // Uygulamanın tüm verisini tutan merkezi sınıf
import 'core/services/background_sync.dart'; // Android arka plan eşitleme planlayıcısı
// ignore: unused_import
import 'core/theme/app_theme.dart';
import 'core/theme/space_theme.dart'; // Açık/koyu tema tanımları
import 'core/utils/window_focus_helper.dart';
import 'firebase_options.dart'; // Firebase proje ayarları (platform bazlı)
import 'shared/layouts/main_layout.dart'; // Ana iskelet: menü + sayfa alanı

final mainLayoutKey =
    GlobalKey<
      MainLayoutState
    >(); // Ana iskelete dışarıdan erişmek için anahtar (bildirimleri başlatmakta kullanılır)

Future<void> main() async {
  // Uygulamanın giriş noktası; asenkron çünkü Firebase beklenecek
  WidgetsFlutterBinding.ensureInitialized(); // runApp'ten önce Flutter motorunu hazırlar (eklentiler için şart)
  FirebaseFirestore?
  firestore; // Firestore nesnesi; desteklenmeyen platformda null kalır
  String?
  cloudError; // Bulut başlatma hatası metni (varsa ayarlarda gösterilir)
  final firebaseSupported = // Bu platformda Firebase kullanılabilir mi?
      kIsWeb || // Web ise destekli
      defaultTargetPlatform == TargetPlatform.android || // Android ise destekli
      defaultTargetPlatform == TargetPlatform.iOS || // iOS ise destekli
      defaultTargetPlatform == TargetPlatform.macOS || // macOS ise destekli
      defaultTargetPlatform ==
          TargetPlatform.windows; // Windows ise destekli (Linux hariç)
  if (firebaseSupported) {
    // Platform destekliyorsa Firebase'i kurmayı dene
    try {
      // Hata olursa uygulama çökmesin diye korumalı blok
      await Firebase.initializeApp(
        // Firebase'i başlat ve bitmesini bekle
        options: DefaultFirebaseOptions
            .currentPlatform, // Çalışılan platforma uygun proje anahtarlarını ver
      );
      firestore = FirebaseFirestore.instance; // Hazır Firestore örneğini al
      // Veriler zaten cihazda (SharedPreferences) tutuluyor; Firestore'un ikinci
      // bir yerel önbelleği gereksiz iş yükü yaratıyordu.
      firestore.settings = const Settings(
        persistenceEnabled: false,
      ); // Firestore'un kendi yerel önbelleğini kapat
    } catch (error) {
      // Başlatma başarısızsa buraya düşer
      cloudError =
          'Firebase başlatılamadı: $error'; // Hatayı metin olarak sakla
    }
  } else {
    // Platform desteklenmiyorsa
    cloudError =
        'Bu platformda kayıtlar cihazda tutuluyor.'; // Kullanıcıya bilgi mesajı: veri yalnız cihazda
  }
  final auth = await AuthService.initialize(firestore: firestore); // Kullanıcılar ve işlem logu (yerel hafıza)
  final store = await AppStore.initialize(
    // Merkezi veri deposunu oluştur ve kayıtları cihazdan yükle
    firestore: firestore, // Bulut bağlantısını depoya ver (null olabilir)
    initialSyncError: cloudError, // Başlangıç hatasını depoya ilet
  );
  if (firestore != null) {
    // Yalnızca bulut varsa arka plan eşitlemesi planla
    unawaited(
      BackgroundSync.schedule(store.syncIntervalMinutes),
    ); // Seçili dakika aralığında periyodik görevi kur (beklemeden)
  }
  // İlk çizimden sonra pencere her koşulda Maksimum (maximized) moda geçsin.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(WindowFocusHelper.maximize());
    WindowFocusHelper.keepMaximizedOnReopen(); // Tekrar açılışlarda da büyüt
  });
  runApp(
    RSTDolapdereApp(store: store, auth: auth),
  ); // Arayüzü ekrana basar; uygulama burada başlar
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // İlk çizim bittikten sonra çalışacak işi kaydet
    mainLayoutKey.currentState
        ?.initializeReminders(); // Ana iskele hazır olunca hatırlatma bildirimlerini kur
  });
}

class RSTDolapdereApp extends StatelessWidget {
  // Kök widget; kendi içinde değişen durumu yok
  const RSTDolapdereApp({
    super.key,
    required this.store,
    required this.auth,
  }); // Yapıcı: veri deposu zorunlu parametre

  final AuthService auth; // Giriş, rol ve işlem günlüğü servisi
  final AppStore store; // Tüm ekranlara dağıtılacak veri deposu

  @override // Üst sınıftaki metodu ezdiğimizi belirtir
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RST Dolapdere',
      debugShowCheckedModeBanner: false,
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,

      theme: SpaceTheme.dark,
      builder: (context, child) =>
          SpaceBackground(child: child ?? const SizedBox.shrink()),
      themeMode: ThemeMode.dark,

      home: AuthGate(
        auth: auth,
        // Her girişten sonra hatırlatma bildirimlerini (yeniden) başlat.
        onAuthenticated: () => mainLayoutKey.currentState?.initializeReminders(),
        builder: (context) => MainLayout(key: mainLayoutKey, store: store),
      ),
    );
  }
}
