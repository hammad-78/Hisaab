import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../models/app_user.dart';
import '../../models/cafe_info.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cafe_provider.dart';
import 'add_shop_screen.dart';
import 'create_cafe_view.dart';
import 'reports_tab.dart';
import 'settings_screen.dart';
import 'shops_tab.dart';

/// The owner sets up shops and their managers, and reads reports.
/// Menus and waiters belong to each shop's manager.
class OwnerHome extends ConsumerStatefulWidget {
  const OwnerHome({super.key, required this.user});
  final AppUser user;

  @override
  ConsumerState<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends ConsumerState<OwnerHome> {
  int _tab = 0; // 0 shops, 1 reports

  void _addShop(String cafeId) {
    final limits =
        ref.read(cafeInfoProvider(cafeId)).valueOrNull?.limits ??
        const CafeLimits();
    final count = ref.read(shopsProvider(cafeId)).valueOrNull?.length ?? 0;
    if (count >= limits.shops || count >= limits.managers) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.trf(
              'Your plan allows {0} shop(s) and manager(s). Contact the admin to add more.',
              [limits.shops < limits.managers ? limits.shops : limits.managers],
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AddShopScreen(cafeId: cafeId)));
  }

  Widget _content(String cafeId) {
    return LayoutBuilder(
      builder: (context, c) {
        final content = _tab == 0
            ? ShopsTab(user: widget.user, cafeId: cafeId)
            : ReportsTab(cafeId: cafeId);
        if (c.maxWidth < 840) return content;
        // Wide screens (web, tablet): side rail, content kept readable.
        return Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              backgroundColor: context.h.slip,
              labelType: NavigationRailLabelType.all,
              destinations: [
                NavigationRailDestination(
                  icon: const Icon(Icons.storefront_outlined),
                  selectedIcon: const Icon(Icons.storefront),
                  label: Text(context.tr('Shops')),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.bar_chart_outlined),
                  selectedIcon: const Icon(Icons.bar_chart),
                  label: Text(context.tr('Reports')),
                ),
              ],
            ),
            VerticalDivider(width: 1, color: context.h.rule),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: content,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cafeId = widget.user.cafeId;
    final cafeName = cafeId == null
        ? null
        : ref.watch(cafeNameProvider(cafeId)).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(cafeName == null || cafeName.isEmpty ? 'Hisaab' : cafeName),
        actions: [
          const LanguageButton(),
          if (cafeId != null)
            IconButton(
              tooltip: context.tr('Settings'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(cafeId: cafeId),
                ),
              ),
            )
          else
            IconButton(
              tooltip: context.tr('Log out'),
              icon: const Icon(Icons.logout),
              color: context.h.khataRed,
              onPressed: () => ref.read(authServiceProvider).signOut(),
            ),
        ],
      ),
      body: cafeId == null
          ? CreateCafeView(user: widget.user)
          : Column(
              children: [
                _AccessBanner(cafeId: cafeId),
                Expanded(child: _content(cafeId)),
              ],
            ),
      floatingActionButton: cafeId == null || _tab != 0
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.add_business),
              label: Text(context.tr('Add shop')),
              onPressed: () => _addShop(cafeId),
            ),
      bottomNavigationBar:
          cafeId == null || MediaQuery.sizeOf(context).width >= 840
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.storefront),
                  label: context.tr('Shops'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.bar_chart),
                  label: context.tr('Reports'),
                ),
              ],
            ),
    );
  }
}

/// A thin notice while the cafe is on its free trial (or a subscription that
/// is about to end).
class _AccessBanner extends ConsumerWidget {
  const _AccessBanner({required this.cafeId});
  final String cafeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cafe = ref.watch(cafeInfoProvider(cafeId)).valueOrNull;
    if (cafe == null) return const SizedBox.shrink();
    final days = cafe.daysLeft;
    final String? text = switch (cafe.access) {
      AccessState.trial => context.trf(
        'Free trial: {0} day(s) left. Contact the admin to activate your account.',
        [days ?? 0],
      ),
      AccessState.active when days != null && days <= 5 => context.trf(
        'Your subscription ends in {0} day(s). Contact the admin to renew.',
        [days],
      ),
      _ => null,
    };
    if (text == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.tertiaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onTertiaryContainer,
        ),
      ),
    );
  }
}
