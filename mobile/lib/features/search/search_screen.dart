import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/util/search_text.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/states.dart';
import '../../models/store.dart';
import '../home/home_providers.dart';

/// Zakładka „Szukaj" (E2-6, E3-10): szuka sklepów po nazwie i miejscowości (te same dane co „Start", bez nowego
/// zapytania do API). Produktów nie szukamy we wszystkich sklepach — decyzja F-7: klient robi zakupy w jednym sklepie,
/// produkty znajdzie w jego ofercie (wyszukiwarka sklepu, E3-2).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _clear() => setState(_query.clear);

  @override
  Widget build(BuildContext context) {
    final stores = ref.watch(storesProvider);
    final postal = ref.watch(postalFilterProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Szukaj')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, ZzSpace.sm),
            child: ZzSearchField(
              controller: _query,
              hint: 'Nazwa sklepu albo miejscowość',
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: stores.when(
              skipLoadingOnRefresh: true,
              loading: () => const StoreListSkeleton(),
              error: (e, _) => ErrorView(message: storesErrorText(e), onRetry: () => ref.invalidate(storesProvider)),
              data: (list) {
                final query = _query.text;
                final found = searchStores(list, query);
                if (found.isEmpty) return _empty(query: query, postal: postal, anyStores: list.isNotEmpty);
                final title = normalizeSearch(query).isEmpty
                    ? (postal == null ? 'Sklepy w okolicy' : 'Dowożą pod kod $postal')
                    : 'Wyniki: ${storesCountLabel(found.length)}';
                return RefreshIndicator(
                  color: context.zz.brandStrong,
                  onRefresh: () => ref.refresh(storesProvider.future),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(ZzSpace.screen, 0, ZzSpace.screen, ZzSpace.screen),
                    itemCount: found.length + 1,
                    separatorBuilder: (_, i) => SizedBox(height: i == 0 ? ZzSpace.sm : ZzSpace.md),
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        // Czytnik ekranu słyszy liczbę wyników przy pisaniu (bez przenoszenia fokusu).
                        return Semantics(liveRegion: true, header: true, child: ZzSectionHeader(title: title));
                      }
                      final s = found[i - 1];
                      return ZzStoreCard(store: s, onTap: () => context.push('/stores/${s.id}'));
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty({required String query, required String? postal, required bool anyStores}) {
    if (!anyStores) {
      return EmptyView(
        svgAsset: 'assets/svg/illustrations/state_no_stores.svg',
        icon: Icons.search_off,
        title: 'Brak sklepów',
        subtitle: postal == null
            ? 'W Twojej okolicy nie ma jeszcze aktywnych sklepów.'
            : 'Pod kod $postal nie dowozi jeszcze żaden sklep. Kod zmienisz na Starcie.',
      );
    }
    return Semantics(
      liveRegion: true,
      child: EmptyView(
        svgAsset: 'assets/svg/illustrations/state_no_stores.svg',
        icon: Icons.search_off,
        title: 'Nic nie znaleźliśmy',
        subtitle: [
          'Sprawdź pisownię albo wpisz samą miejscowość.',
          if (postal != null) 'Szukamy wśród sklepów dowożących pod kod $postal.',
          'Szukasz produktu? Otwórz sklep — ma własną wyszukiwarkę.',
        ].join('\n'),
        action: OutlinedButton(onPressed: _clear, child: const Text('Wyczyść wyszukiwanie')),
      ),
    );
  }
}

/// Dopasowanie sklepów bez wielkości liter i polskich znaków („rabka" → „Rabka-Zdrój").
List<Store> searchStores(List<Store> stores, String query) {
  if (normalizeSearch(query).isEmpty) return stores;
  return stores.where((s) => matchesSearch('${s.name} ${s.city} ${s.address ?? ''}', query)).toList();
}

/// „1 sklep", „2 sklepy", „5 sklepów", „22 sklepy", „12 sklepów".
String storesCountLabel(int n) {
  final last = n % 10, lastTwo = n % 100;
  final word = n == 1
      ? 'sklep'
      : (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14))
      ? 'sklepy'
      : 'sklepów';
  return '$n $word';
}

/// Błąd wczytania sklepów zrozumiałym językiem: serwer (5xx) bez numeru błędu, brak sieci — komunikat klienta API,
/// inny wyjątek — ogólna podpowiedź (nigdy treść wyjątku).
String storesErrorText(Object e) {
  if (e is ApiException) {
    final status = e.statusCode;
    if (status != null && status >= 500) return 'Serwer chwilowo nie odpowiada. Spróbuj ponownie za chwilę.';
    if (e.message.isNotEmpty) return e.message;
  }
  return 'Nie udało się wczytać sklepów. Sprawdź połączenie i spróbuj ponownie.';
}
