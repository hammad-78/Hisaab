import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/cafe_info.dart';
import '../../providers/auth_provider.dart';
import 'admin_providers.dart';
import 'cafe_detail_screen.dart';

enum _Filter { all, trial, active, blocked }

/// List of every cafe with its access status. Tap one to manage it.
class AdminHome extends ConsumerStatefulWidget {
  const AdminHome({super.key});

  @override
  ConsumerState<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends ConsumerState<AdminHome> {
  _Filter _filter = _Filter.all;
  String _query = '';

  bool _matches(CafeInfo c) {
    final a = c.access;
    return switch (_filter) {
      _Filter.all => true,
      _Filter.trial => a == AccessState.trial,
      _Filter.active => a == AccessState.active,
      _Filter.blocked => !c.canUse,
    };
  }

  @override
  Widget build(BuildContext context) {
    final cafes = ref.watch(adminCafesProvider);
    final owners = ref.watch(adminOwnersProvider).valueOrNull ?? const {};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hisaab Admin'),
        actions: [
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: cafes.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load cafes. $e')),
            data: (all) {
              final q = _query.trim().toLowerCase();
              final list = all.where(_matches).where((c) {
                if (q.isEmpty) return true;
                final o = owners[c.id];
                return c.name.toLowerCase().contains(q) ||
                    (o?.name.toLowerCase().contains(q) ?? false) ||
                    (o?.email.toLowerCase().contains(q) ?? false);
              }).toList();
              final blocked = all.where((c) => !c.canUse).length;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Stat('Cafes', '${all.length}'),
                      _Stat(
                        'On trial',
                        '${all.where((c) => c.access == AccessState.trial).length}',
                      ),
                      _Stat(
                        'Active',
                        '${all.where((c) => c.access == AccessState.active).length}',
                      ),
                      _Stat('Blocked', '$blocked', warn: blocked > 0),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search cafe, owner or email',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in _Filter.values)
                        ChoiceChip(
                          label: Text(switch (f) {
                            _Filter.all => 'All',
                            _Filter.trial => 'Trial',
                            _Filter.active => 'Active',
                            _Filter.blocked => 'Blocked',
                          }),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('No cafes match.')),
                    ),
                  for (final c in list)
                    _CafeTile(
                      cafe: c,
                      ownerLabel: owners[c.id] == null
                          ? '—'
                          : '${owners[c.id]!.name} · ${owners[c.id]!.email}',
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.warn = false});
  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: 140,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: t.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.textTheme.bodySmall),
          Text(
            value,
            style: t.textTheme.headlineSmall?.copyWith(
              color: warn ? t.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _CafeTile extends StatelessWidget {
  const _CafeTile({required this.cafe, required this.ownerLabel});
  final CafeInfo cafe;
  final String ownerLabel;

  @override
  Widget build(BuildContext context) {
    final days = cafe.daysLeft;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        title: Text(cafe.name.isEmpty ? '(unnamed)' : cafe.name),
        subtitle: Text(
          [
            ownerLabel,
            if (cafe.createdAt != null) 'Joined ${dayKey(cafe.createdAt!)}',
            if (days != null) '$days day(s) left',
          ].join('  ·  '),
        ),
        trailing: AccessChip(access: cafe.access),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => CafeDetailScreen(cafeId: cafe.id)),
        ),
      ),
    );
  }
}

/// Coloured label for an [AccessState].
class AccessChip extends StatelessWidget {
  const AccessChip({super.key, required this.access});
  final AccessState access;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (access) {
      AccessState.trial => ('Trial', Colors.orange.shade800),
      AccessState.active => ('Active', Colors.green.shade700),
      AccessState.trialEnded => ('Trial ended', Colors.red.shade700),
      AccessState.subscriptionEnded => ('Expired', Colors.red.shade700),
      AccessState.suspended => ('Suspended', Colors.red.shade700),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
