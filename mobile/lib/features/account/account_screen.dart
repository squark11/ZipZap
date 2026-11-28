import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/theme_mode_controller.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/widgets/notifications_bell.dart';
import '../../core/widgets/zz_icon.dart';
import 'verify_email_card.dart';

/// Zakładka „Konto" (E3-7): nagłówek z inicjałami, sekcje Zakupy / Konto / Pomoc / Wygląd, wylogowanie.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user;
    final mode = ref.watch(themeModeProvider);
    final p = context.zz;
    final unread = auth.isAuthenticated ? ref.watch(unreadCountProvider).valueOrNull ?? 0 : 0;
    Widget zz(String name) => ZzIcon(name, size: 22, color: p.heading);
    Widget mi(IconData icon) => Icon(icon, size: 22, color: p.heading);
    const gap = SizedBox(height: ZzSpace.xl);

    return Scaffold(
      appBar: AppBar(title: const Text('Konto')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, ZzSpace.xxl),
        children: [
          ZzProfileHeader(name: user?.fullName ?? 'Klient', email: user?.email ?? ''),
          // Niepotwierdzony adres e-mail: przypomnienie + ponowna wysyłka linku (stan z API; brak danych = bez karty).
          if (auth.isAuthenticated && ref.watch(emailVerifiedProvider).valueOrNull == false) ...[
            const SizedBox(height: ZzSpace.lg),
            VerifyEmailCard(email: user?.email ?? ''),
          ],
          gap,
          ZzMenuGroup(
            title: 'Zakupy',
            children: [
              ZzMenuRow(leading: zz('orders'), title: 'Moje zamówienia', onTap: () => context.go('/orders')),
              if (auth.isAuthenticated)
                ZzMenuRow(
                  leading: mi(Icons.location_on_outlined),
                  title: 'Moje adresy',
                  subtitle: 'Adresy dostawy do wyboru przy zamówieniu',
                  onTap: () => context.push('/addresses'),
                ),
            ],
          ),
          gap,
          ZzMenuGroup(
            title: 'Konto',
            children: [
              ZzMenuRow(
                leading: zz('bell'),
                title: 'Powiadomienia',
                badge: unread,
                onTap: () => context.push('/notifications'),
              ),
              if (auth.isAuthenticated)
                ZzMenuRow(
                  leading: mi(Icons.lock_outline),
                  title: 'Zmień hasło',
                  onTap: () => context.push('/change-password'),
                ),
            ],
          ),
          gap,
          ZzMenuGroup(
            title: 'Pomoc',
            children: [
              ZzMenuRow(
                leading: mi(Icons.feedback_outlined),
                title: 'Zgłoś uwagę',
                subtitle: 'Co możemy poprawić?',
                onTap: () => context.push('/feedback?from=account'),
              ),
            ],
          ),
          gap,
          Padding(
            padding: const EdgeInsets.fromLTRB(ZzSpace.xs, 0, 0, ZzSpace.sm),
            child: Semantics(
              header: true,
              child: Text(
                'Wygląd',
                style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: 0.2),
              ),
            ),
          ),
          ZzModeSwitch(
            labels: const ['System', 'Jasny', 'Ciemny'],
            selected: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark].indexOf(mode),
            onChanged: (i) => ref
                .read(themeModeProvider.notifier)
                .setMode(const [ThemeMode.system, ThemeMode.light, ThemeMode.dark][i]),
          ),
          const SizedBox(height: ZzSpace.xxl),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: p.danger),
            icon: const Icon(Icons.logout),
            label: const Text('Wyloguj się'),
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).logout();
              if (context.mounted) context.go('/stores');
            },
          ),
        ],
      ),
    );
  }
}
