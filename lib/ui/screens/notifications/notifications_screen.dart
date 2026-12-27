import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../providers/business_provider.dart';
import '../../providers/productivity_provider.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  IconData _iconFor(String type) {
    switch (type) {
      case 'low_stock':
        return Icons.warning_amber_rounded;
      case 'customer_due':
        return Icons.call_received_rounded;
      case 'supplier_due':
        return Icons.call_made_rounded;
      case 'sync':
        return Icons.sync_rounded;
      default:
        return Icons.notifications_active_outlined;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'low_stock':
        return AppColors.warning;
      case 'customer_due':
        return AppColors.info;
      case 'supplier_due':
        return AppColors.error;
      case 'sync':
        return AppColors.success;
      default:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bizId = context.watch<BusinessProvider>().businessId ?? '';
    final prod = context.watch<ProductivityProvider>();

    if (prod.notifications.isEmpty) {
      return const EmptyState(
        icon: Icons.notifications_none_rounded,
        title: 'All caught up!',
        subtitle: 'Low-stock alerts, due balances, reminders, and sync updates appear here.',
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        if (prod.unreadCount > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => prod.markAllRead(bizId),
              icon: const Icon(Icons.done_all, size: 18),
              label: const Text('Mark all read'),
            ),
          ),
        ...prod.notifications.map((n) {
          final color = _colorFor(n.type);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              borderColor: n.isRead ? null : AppColors.primaryLight,
              onTap: () => prod.markRead(bizId, n.id),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.14),
                  child: Icon(_iconFor(n.type), color: color, size: 20),
                ),
                title: Text(
                  n.title,
                  style: TextStyle(
                    fontWeight: n.isRead ? FontWeight.w500 : FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '${n.body}\n${AppFormatters.dateTime(n.createdAt)}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: n.isRead
                    ? null
                    : Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
