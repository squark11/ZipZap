import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/widgets/states.dart';
import '../../models/address.dart';

final addressesProvider = FutureProvider.autoDispose<List<Address>>(
  (ref) => ref.read(orderingRepositoryProvider).listAddresses(),
);

String _apiText(Object e, String fallback) => e is ApiException && e.message.isNotEmpty ? e.message : fallback;

/// „Moje adresy" (E3-7): karty adresów (domyślny wyróżniony), dodawanie i edycja w arkuszu, usuwanie
/// z potwierdzeniem, błędy akcji zrozumiałym komunikatem.
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addresses = ref.watch(addressesProvider);
    final hasList = addresses.valueOrNull?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        leading: const ZzBackOrClose(fallback: '/account'),
        title: const Text('Moje adresy'),
      ),
      floatingActionButton: hasList
          ? FloatingActionButton.extended(
              backgroundColor: context.zz.brandStrong,
              foregroundColor: context.zz.onBrand,
              icon: const Icon(Icons.add),
              label: const Text('Dodaj adres'),
              onPressed: () => openForm(context, ref, null),
            )
          : null,
      body: addresses.when(
        skipLoadingOnRefresh: true,
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(
          message: _apiText(e, 'Nie udało się wczytać adresów. Sprawdź połączenie i spróbuj ponownie.'),
          onRetry: () => ref.invalidate(addressesProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return EmptyView(
              icon: Icons.location_on_outlined,
              title: 'Brak zapisanych adresów',
              subtitle: 'Dodaj adres dostawy, aby szybciej składać zamówienia.',
              action: ElevatedButton.icon(
                onPressed: () => openForm(context, ref, null),
                icon: const Icon(Icons.add),
                label: const Text('Dodaj adres'),
              ),
            );
          }
          // Domyślny na górze (API też tak sortuje — tu na wypadek starszej odpowiedzi).
          final sorted = [...list]..sort((a, b) => (b.isDefault ? 1 : 0) - (a.isDefault ? 1 : 0));
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, 96),
            itemCount: sorted.length,
            separatorBuilder: (_, _) => const SizedBox(height: ZzSpace.md),
            itemBuilder: (_, i) {
              final a = sorted[i];
              return ZzAddressCard(
                address: a,
                onSetDefault: () => _act(
                  context,
                  ref,
                  () => ref.read(orderingRepositoryProvider).setDefaultAddress(a.id),
                  'Nie udało się ustawić adresu domyślnego.',
                ),
                onEdit: () => openForm(context, ref, a),
                onDelete: () => _confirmDelete(context, ref, a),
              );
            },
          );
        },
      ),
    );
  }

  static Future<void> openForm(BuildContext context, WidgetRef ref, Address? existing) async {
    final repo = ref.read(orderingRepositoryProvider);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ZzAddressForm(
        existing: existing,
        onSave: (body) => repo.saveAddress(body, id: existing?.id),
        errorText: (e) => _apiText(e, 'Nie udało się zapisać adresu.'),
      ),
    );
    if (saved == true) ref.invalidate(addressesProvider);
  }

  static Future<void> _confirmDelete(BuildContext context, WidgetRef ref, Address a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usunąć adres?'),
        content: Text('„${a.label.isEmpty ? a.oneLine : a.label}" zniknie z listy adresów.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Anuluj')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.zz.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _act(
      context,
      ref,
      () => ref.read(orderingRepositoryProvider).deleteAddress(a.id),
      'Nie udało się usunąć adresu.',
    );
  }

  /// Akcja na adresie: po sukcesie odświeżenie listy, po błędzie komunikat (wcześniej błąd ginął bez śladu).
  static Future<void> _act(BuildContext context, WidgetRef ref, Future<void> Function() action, String fallback) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      ref.invalidate(addressesProvider);
    } catch (e) {
      zzMessageOn(messenger, _apiText(e, fallback), kind: ZzMessageKind.error);
    }
  }
}
