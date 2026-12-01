import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/theme/app_colors.dart';
import '../widgets/record_info_dialog.dart';

/// Kenar menüde, Ayarlar'ın altında hesap adıyla görünen buton bu ekranı açar.
/// Kullanıcıya ait ayarlar (şifre, oturum, son işlemler) burada tutulur.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.auth});

  final AuthService auth;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  String? _success;
  Timer? _clock;

  AuthService get auth => widget.auth;

  @override
  void initState() {
    super.initState();
    // Kalan oturum süresi göstergesini tazele.
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _savePassword({bool remove = false}) async {
    final user = auth.currentUser;
    if (user == null) return;
    if (!remove && _next.text.isEmpty) {
      setState(() {
        _error = user.isAdmin
            ? 'Admin hesabının şifresi boş bırakılamaz.'
            : 'Yeni şifreyi girin (kaldırmak için "Şifreyi kaldır" düğmesini kullanın).';
        _success = null;
      });
      return;
    }
    if (!remove && _next.text != _repeat.text) {
      setState(() {
        _error = 'Yeni şifre ile tekrarı aynı olmalı.';
        _success = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    final error = await auth.changeOwnPassword(
      current: _current.text,
      next: remove ? '' : _next.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) {
        _success = remove
            ? 'Şifre kaldırıldı. Bu hesapla şifresiz giriş yapılabilir.'
            : 'Şifre güncellendi.';
        _current.clear();
        _next.clear();
        _repeat.clear();
      }
    });
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Çıkış yap'),
        content: const Text(
          'Oturumunuz kapatılacak ve giriş ekranına döneceksiniz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Çıkış yap'),
          ),
        ],
      ),
    );
    if (confirmed == true) auth.logout();
  }

  String _remainingText() {
    final left = auth.remaining;
    final minutes = left.inMinutes;
    if (minutes >= 1) return '$minutes dakika';
    return '1 dakikadan az';
  }

  Widget _infoRow(IconData icon, String label, String value) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([auth, auth.logChanged]),
      builder: (context, _) {
        final user = auth.currentUser;
        if (user == null) return const SizedBox.shrink();
        final recent = auth.logsByUser(user.username, limit: 8);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hesabım',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Giriş yaptığınız hesabın bilgileri ve kullanıcı ayarları',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 26,
                                backgroundColor: AppColors.soft(
                                  AppColors.primary,
                                  0.2,
                                ),
                                child: Text(
                                  user.username.isEmpty
                                      ? '?'
                                      : user.username.substring(0, 1).toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.username,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      user.role.label,
                                      style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.danger,
                                ),
                                onPressed: _logout,
                                icon: const Icon(Icons.logout),
                                label: const Text('Çıkış yap'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          _infoRow(
                            Icons.badge_outlined,
                            'Yetki',
                            user.role.description,
                          ),
                          _infoRow(
                            Icons.login,
                            'Oturum başlangıcı',
                            auth.loginAt == null
                                ? '-'
                                : AuthService.formatTime(auth.loginAt!),
                          ),
                          _infoRow(
                            Icons.timer_outlined,
                            'Kalan oturum süresi',
                            '${_remainingText()} (uygulamayı kullandıkça süre baştan başlar)',
                          ),
                          _infoRow(
                            Icons.key_outlined,
                            'Şifre',
                            user.hasPassword ? 'Belirlenmiş' : 'Belirlenmemiş',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Şifre ayarı',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            user.isAdmin
                                ? 'Admin hesabı için şifre zorunludur.'
                                : 'Şifre isteğe bağlıdır; boş bırakırsanız şifresiz giriş yapılır.',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (user.hasPassword) ...[
                            TextField(
                              controller: _current,
                              obscureText: _obscure,
                              decoration: const InputDecoration(
                                labelText: 'Mevcut şifre',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                            controller: _next,
                            obscureText: _obscure,
                            decoration: InputDecoration(
                              labelText: 'Yeni şifre',
                              prefixIcon: const Icon(Icons.key_outlined),
                              suffixIcon: IconButton(
                                tooltip: _obscure ? 'Göster' : 'Gizle',
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure),
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _repeat,
                            obscureText: _obscure,
                            decoration: const InputDecoration(
                              labelText: 'Yeni şifre (tekrar)',
                              prefixIcon: Icon(Icons.key_outlined),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (_success != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _success!,
                              style: const TextStyle(
                                color: AppColors.success,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              FilledButton.icon(
                                onPressed: _busy ? null : () => _savePassword(),
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('Şifreyi kaydet'),
                              ),
                              if (!user.isAdmin && user.hasPassword)
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _savePassword(remove: true),
                                  icon: const Icon(Icons.key_off_outlined),
                                  label: const Text('Şifreyi kaldır'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Son işlemlerim',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (recent.isEmpty)
                            Text(
                              'Henüz işlem yok.',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            )
                          else
                            for (final entry in recent)
                              AuditEntryTile(entry: entry),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
