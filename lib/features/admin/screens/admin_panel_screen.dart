import 'package:flutter/material.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/turkish_text.dart';
import '../../../shared/widgets/space_form.dart';
import '../../../shared/widgets/space_hover.dart';
import '../../../shared/widgets/space_menu.dart';
import '../../auth/widgets/record_info_dialog.dart';

/// Yalnızca admin (Dolapdere) görür: kullanıcı ekleme, rol atama, şifre /
/// durum yönetimi ve tüm işlem loglarının izlenmesi.
class AdminPanelScreen extends StatelessWidget {
  const AdminPanelScreen({super.key, required this.auth});

  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Yönetim Paneli',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kullanıcıları ve rollerini yönetin, tüm işlem kayıtlarını izleyin.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(
                  icon: Icon(Icons.people_alt_outlined),
                  text: 'Kullanıcılar',
                ),
                Tab(icon: Icon(Icons.history), text: 'İşlem Logları'),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  _UsersTab(auth: auth),
                  _LogsTab(auth: auth),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================ KULLANICILAR

class _UsersTab extends StatelessWidget {
  const _UsersTab({required this.auth});

  final AuthService auth;

  Future<void> _openUserDialog(BuildContext context, {AppUser? user}) =>
      showDialog<void>(
        context: context,
        builder: (_) => _UserDialog(auth: auth, user: user),
      );

  Future<void> _openPasswordDialog(BuildContext context, AppUser user) =>
      showDialog<void>(
        context: context,
        builder: (_) => _PasswordDialog(auth: auth, user: user),
      );

  Future<void> _confirmDelete(BuildContext context, AppUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kullanıcıyı sil'),
        content: Text(
          '"${user.username}" hesabı silinecek. Geçmiş işlem kayıtları '
          'korunur. Devam etmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await auth.deleteUser(user.id);
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _toggleActive(BuildContext context, AppUser user) async {
    final error = await auth.updateUser(user.id, active: !user.active);
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _endSession(BuildContext context, AppUser user) async {
    final error = await auth.endSession(user.id);
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _tile(BuildContext context, AppUser user) {
    final colors = Theme.of(context).colorScheme;
    final roleColor = switch (user.role) {
      UserRole.admin => AppColors.warning,
      UserRole.manager => AppColors.primary,
      UserRole.staff => AppColors.success,
      UserRole.viewer => AppColors.textSecondary,
    };
    final last = user.lastLoginAt == null
        ? 'Hiç giriş yapmadı'
        : 'Son giriş: ${AuthService.formatTime(user.lastLoginAt!)}';
    return Card(
      child: SpaceHover(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 8,
          ),
          leading: CircleAvatar(
            backgroundColor: colors.surfaceContainerHighest,
            child: Icon(
              user.isAdmin
                  ? Icons.admin_panel_settings_outlined
                  : Icons.person_outline,
              color: roleColor,
            ),
          ),
          title: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                user.username,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              _badge(user.role.label, roleColor),
              if (!user.hasPassword)
                _badge('Şifresiz giriş', AppColors.textSecondary),
              if (auth.sessionOf(user.id) != null)
                _badge(
                  'Çevrimiçi • ${auth.sessionOf(user.id)!.deviceName}',
                  AppColors.success,
                ),
              if (!user.active) _badge('Devre dışı', AppColors.danger),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${user.role.description}\n'
              '$last'
              '${user.createdBy.isEmpty ? '' : ' • Ekleyen: ${user.createdBy}'}',
            ),
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!user.isAdmin)
                Tooltip(
                  message: user.active ? 'Devre dışı bırak' : 'Etkinleştir',
                  child: Switch(
                    value: user.active,
                    onChanged: (_) => _toggleActive(context, user),
                  ),
                ),
              SpaceMenuButton<String>(
                tooltip: 'Kullanıcı işlemleri',
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      _openUserDialog(context, user: user);
                    case 'endsession':
                      _endSession(context, user);
                    case 'password':
                      _openPasswordDialog(context, user);
                    case 'delete':
                      _confirmDelete(context, user);
                  }
                },
                items: [
                  if (!user.isAdmin)
                    const SpaceMenuItem(
                      value: 'edit',
                      label: 'Rolü / durumu düzenle',
                      icon: Icons.manage_accounts_outlined,
                    ),
                  if (auth.sessionOf(user.id) != null)
                    const SpaceMenuItem(
                      value: 'endsession',
                      label: 'Oturumu sonlandır',
                      icon: Icons.power_settings_new,
                    ),
                  const SpaceMenuItem(
                    value: 'password',
                    label: 'Şifre belirle / kaldır',
                    icon: Icons.key_outlined,
                  ),
                  if (!user.isAdmin)
                    const SpaceMenuItem(
                      value: 'delete',
                      label: 'Kullanıcıyı sil',
                      icon: Icons.delete_outline,
                      destructive: true,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([auth, auth.sessionsChanged]),
      builder: (context, _) {
        final users = auth.users;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Text(
                  '${users.length} kullanıcı',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _openUserDialog(context),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Kullanıcı ekle'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [for (final user in users) _tile(context, user)],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UserDialog extends StatefulWidget {
  const _UserDialog({required this.auth, this.user});

  final AuthService auth;
  final AppUser? user; // null = yeni kullanıcı

  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.user?.username ?? '',
  );
  final TextEditingController _password = TextEditingController();
  late UserRole _role = widget.user?.role ?? UserRole.staff;
  late bool _active = widget.user?.active ?? true;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.user != null;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final String? error;
    if (_editing) {
      error = await widget.auth.updateUser(
        widget.user!.id,
        role: _role,
        active: _active,
      );
    } else {
      error = await widget.auth.addUser(
        username: _name.text,
        role: _role,
        password: _password.text,
      );
    }
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const assignable = [UserRole.manager, UserRole.staff, UserRole.viewer];
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      title: SpaceDialogHeader(
        icon: _editing
            ? Icons.manage_accounts_outlined
            : Icons.person_add_alt_1,
        title: _editing ? 'Kullanıcıyı düzenle' : 'Yeni kullanıcı',
        subtitle: _editing
            ? widget.user!.username
            : 'Kullanıcı adı, rol ve isteğe bağlı şifre belirleyin',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                enabled: !_editing,
                autofocus: !_editing,
                decoration: const InputDecoration(
                  labelText: 'Kullanıcı adı',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<UserRole>(
                initialValue: _role,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Rol',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                items: [
                  for (final role in assignable)
                    DropdownMenuItem<UserRole>(
                      value: role,
                      child: Text(role.label),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _role = value);
                },
              ),
              const SizedBox(height: 6),
              Text(
                _role.description,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              if (!_editing) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Şifre (isteğe bağlı)',
                    helperText:
                        'Boş bırakılırsa kullanıcı şifresiz giriş yapar',
                    prefixIcon: const Icon(Icons.key_outlined),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Göster' : 'Gizle',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
              ],
              if (_editing) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hesap aktif'),
                  subtitle: const Text('Pasif hesap giriş yapamaz'),
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                ),
              ],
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
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_editing ? 'Kaydet' : 'Ekle'),
        ),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.auth, required this.user});

  final AuthService auth;
  final AppUser user;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final TextEditingController _password = TextEditingController();
  bool _remove = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_remove && _password.text.isEmpty) {
      setState(() => _error = 'Yeni şifreyi girin veya şifreyi kaldırın.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.auth.setUserPassword(
      widget.user.id,
      _remove ? '' : _password.text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      title: SpaceDialogHeader(
        icon: Icons.key_outlined,
        title: 'Şifre belirle / kaldır',
        subtitle: widget.user.username,
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _password,
              enabled: !_remove,
              autofocus: true,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Yeni şifre',
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Göster' : 'Gizle',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (!widget.user.isAdmin)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Şifreyi kaldır (şifresiz giriş)'),
                value: _remove,
                onChanged: (value) => setState(() => _remove = value ?? false),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

/// Log dosyalarının nerede tutulduğunu gösterir; klasörü / metin logunu açar.
class _LogLocationBar extends StatelessWidget {
  const _LogLocationBar({required this.auth});

  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final store = auth.logStore;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.folder_outlined, color: colors.onSurfaceVariant),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (store == null)
                  Text(
                    'Bu platformda dosya kaydı desteklenmiyor; loglar cihazın yerel hafızasında tutuluyor.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  )
                else ...[
                  Text(
                    store.isFallback
                        ? 'Log klasörü (yedek konum):'
                        : 'Log klasörü (uygulamanın kurulu olduğu dizin):',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  ),
                  SelectableText(
                    store.path,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (store.isFallback)
                    const Text(
                      'Uygulama klasörüne yazılamadı (yetki yok); bu yüzden yedek konum kullanılıyor.',
                      style: TextStyle(color: AppColors.warning, fontSize: 12),
                    ),
                ],
              ],
            ),
          ),
          if (store != null) ...[
            OutlinedButton.icon(
              onPressed: store.openFolder,
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Klasörü aç'),
            ),
            OutlinedButton.icon(
              onPressed: store.openTextLog,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Metin logunu aç'),
            ),
            OutlinedButton.icon(
              onPressed: store.openUsersFolder,
              icon: const Icon(Icons.people_outline),
              label: const Text('Kullanıcı logları'),
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================ İŞLEM LOGLARI

class _LogsTab extends StatefulWidget {
  const _LogsTab({required this.auth});

  final AuthService auth;

  @override
  State<_LogsTab> createState() => _LogsTabState();
}

class _LogsTabState extends State<_LogsTab> {
  static const String _all = '__all__';

  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _user = _all;
  String _action = _all;
  String _entity = _all;
  int _limit = 100;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<AuditEntry> _filtered() {
    final query = TurkishText.fold(_query.trim());
    return [
      for (final entry in widget.auth.logs)
        if ((_user == _all || entry.username == _user) &&
            (_action == _all || entry.action.name == _action) &&
            (_entity == _all || entry.entity.name == _entity) &&
            (query.isEmpty ||
                TurkishText.fold(
                  '${entry.username} ${entry.action.label} '
                  '${entry.entity.label} ${entry.entityName} ${entry.details}',
                ).contains(query)))
          entry,
    ];
  }

  Widget _dropdown({
    required String label,
    required String value,
    required List<(String, String)> items,
    required ValueChanged<String> onChanged,
  }) {
    return SizedBox(
      width: 220,
      child: DropdownButtonFormField<String>(
        key: ValueKey('$label-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final (itemValue, text) in items)
            DropdownMenuItem<String>(
              value: itemValue,
              child: Text(text, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (selected) {
          if (selected != null) {
            setState(() {
              onChanged(selected);
              _limit = 100;
            });
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.auth, widget.auth.logChanged]),
      builder: (context, _) {
        final names = <String>{
          for (final user in widget.auth.users) user.username,
          for (final entry in widget.auth.logs) entry.username,
        }.toList()..sort(TurkishText.compare);
        final filtered = _filtered();
        final shown = filtered.take(_limit).toList();
        final filtering =
            _query.trim().isNotEmpty ||
            _user != _all ||
            _action != _all ||
            _entity != _all;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _dropdown(
                    label: 'Kullanıcı',
                    value: _user,
                    items: [
                      (_all, 'Tüm kullanıcılar'),
                      for (final n in names) (n, n),
                    ],
                    onChanged: (value) => _user = value,
                  ),
                  _dropdown(
                    label: 'İşlem',
                    value: _action,
                    items: [
                      (_all, 'Tüm işlemler'),
                      for (final a in AuditAction.values) (a.name, a.label),
                    ],
                    onChanged: (value) => _action = value,
                  ),
                  _dropdown(
                    label: 'Kayıt türü',
                    value: _entity,
                    items: [
                      (_all, 'Tüm kayıtlar'),
                      for (final e in AuditEntity.values) (e.name, e.label),
                    ],
                    onChanged: (value) => _entity = value,
                  ),
                  if (filtering)
                    TextButton.icon(
                      onPressed: () {
                        _search.clear();
                        setState(() {
                          _query = '';
                          _user = _all;
                          _action = _all;
                          _entity = _all;
                          _limit = 100;
                        });
                      },
                      icon: const Icon(Icons.filter_alt_off_outlined),
                      label: const Text('Filtreleri temizle'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _LogLocationBar(auth: widget.auth),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                hintText: 'Loglarda ara (kullanıcı, kayıt adı, ayrıntı...)',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() {
                _query = value;
                _limit = 100;
              }),
            ),
            const SizedBox(height: 10),
            Text(
              '${filtered.length} kayıt • listede son '
              '${AuthService.maxLogEntries} işlem gösterilir (dosyada tümü saklanır)',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        'Gösterilecek işlem kaydı yok.',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final entry in shown) AuditEntryTile(entry: entry),
                        if (filtered.length > shown.length)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: OutlinedButton.icon(
                                onPressed: () => setState(() => _limit += 100),
                                icon: const Icon(Icons.expand_more),
                                label: const Text('Daha fazla göster'),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
