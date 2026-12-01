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
  AuditAction.add ||
  AuditAction.activate ||
  AuditAction.login => AppColors.success,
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
            listenable: Listenable.merge([if (auth != null) auth.logChanged]),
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
