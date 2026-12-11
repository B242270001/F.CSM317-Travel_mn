// lib/screens/settings_screen.dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../state/auth_service.dart';
import '../state/subscription.dart';
import '../widgets/premium_gate.dart';

/// Тохиргоо: хэрэглэгчийн мэдээлэл, нууц үг солих, системээс гарах.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Системээс гарах уу?'),
        content: const Text('Дахин ашиглахын тулд нэвтрэх шаардлагатай.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Болих'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Гарах'),
          ),
        ],
      ),
    );
    if (ok == true) auth.logout(); // router нэвтрэх дэлгэц рүү шилжүүлнэ
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Тохиргоо')),
      body: ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(auth.displayName),
            subtitle: Text(auth.email ?? 'Нэвтэрсэн хэрэглэгч'),
          ),
          ListenableBuilder(
            listenable: subscription,
            builder: (context, _) => ListTile(
              leading: const Icon(Icons.workspace_premium, color: Colors.amber),
              title: const Text('Premium захиалга'),
              subtitle: Text(
                subscription.isPremium
                    ? 'Идэвхтэй · ${subscription.daysLeft} өдөр үлдсэн'
                    : 'Үнэгүй хувилбар — шинэчлэх',
              ),
              trailing: subscription.isPremium
                  ? const PremiumBadge(compact: true)
                  : const Icon(Icons.chevron_right),
              onTap: () => context.push('/premium'),
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.luggage_outlined),
            title: const Text('Миний аялал'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/trip'),
          ),
          ListTile(
            leading: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Офлайн газрын зураг'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/offline'),
          ),
          if (auth.isAdmin)
            ListTile(
              leading: const Icon(Icons.manage_search),
              title: const Text('Үйлдлийн түүх (админ)'),
              subtitle: const Text('Хэрэглэгчдийн үйлдэл, төлбөрийн лог'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/admin/logs'),
            ),
          ListTile(
            leading: const Icon(Icons.lock_reset),
            title: const Text('Нууц үг солих'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/password'),
          ),
          ListTile(
            leading: Icon(Icons.logout, color: colors.error),
            title: Text(
              'Системээс гарах',
              style: TextStyle(color: colors.error),
            ),
            onTap: () => _confirmLogout(context),
          ),
        ],
      ),
    );
  }
}
