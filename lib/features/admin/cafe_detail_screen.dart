import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/cafe_info.dart';
import 'admin_home.dart' show AccessChip;
import 'admin_providers.dart';

/// Everything the admin can do for one cafe: switch it on or off, extend the
/// trial, set limits and feature flags, and see how much it is used.
class CafeDetailScreen extends ConsumerWidget {
  const CafeDetailScreen({super.key, required this.cafeId});
  final String cafeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cafe = ref.watch(adminCafeProvider(cafeId));
    final owner = ref.watch(adminOwnersProvider).valueOrNull?[cafeId];

    return Scaffold(
      appBar: AppBar(title: Text(cafe?.name ?? 'Cafe')),
      body: cafe == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _Header(
                      cafe: cafe,
                      ownerLabel: owner == null
                          ? 'Owner not found'
                          : '${owner.name} · ${owner.email}',
                    ),
                    const SizedBox(height: 16),
                    _AccessCard(cafe: cafe),
                    const SizedBox(height: 16),
                    _LimitsCard(cafe: cafe),
                    const SizedBox(height: 16),
                    _FeaturesCard(cafe: cafe),
                    const SizedBox(height: 16),
                    _UsageCard(cafeId: cafe.id),
                    const SizedBox(height: 16),
                    _NoteCard(cafeId: cafe.id),
                  ],
                ),
              ),
            ),
    );
  }
}

Future<void> _run(
  BuildContext context,
  Future<void> Function() action,
  String done,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Failed: $e')));
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: t.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.textTheme.titleMedium),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, style: t.textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.cafe, required this.ownerLabel});
  final CafeInfo cafe;
  final String ownerLabel;

  String _detail() {
    final d = cafe.daysLeft;
    switch (cafe.access) {
      case AccessState.trial:
        return 'Trial ends ${dayKey(cafe.trialEndsAt!)} ($d day(s) left)';
      case AccessState.active:
        return cafe.activeUntil == null
            ? 'Active, no end date'
            : 'Active until ${dayKey(cafe.activeUntil!)} ($d day(s) left)';
      case AccessState.trialEnded:
        return 'Trial ended ${dayKey(cafe.trialEndsAt!)}';
      case AccessState.subscriptionEnded:
        return 'Subscription ended ${dayKey(cafe.activeUntil!)}';
      case AccessState.suspended:
        return 'Switched off by admin';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cafe.name, style: t.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(ownerLabel),
              if (cafe.createdAt != null)
                Text(
                  'Joined ${dayKey(cafe.createdAt!)}',
                  style: t.textTheme.bodySmall,
                ),
              const SizedBox(height: 4),
              Text(_detail()),
            ],
          ),
        ),
        AccessChip(access: cafe.access),
      ],
    );
  }
}

class _AccessCard extends ConsumerWidget {
  const _AccessCard({required this.cafe});
  final CafeInfo cafe;

  Future<void> _activate(BuildContext context, WidgetRef ref) async {
    final svc = ref.read(adminServiceProvider);
    // Ask for an optional end date: payment is taken outside the app, so the
    // admin decides how long this payment covers.
    final choice = await showDialog<_ActivateChoice>(
      context: context,
      builder: (_) => const _ActivateDialog(),
    );
    if (choice == null || !context.mounted) return;
    await _run(
      context,
      () => svc.activate(cafe.id, until: choice.until),
      choice.until == null
          ? 'Activated with no end date'
          : 'Activated until ${dayKey(choice.until!)}',
    );
  }

  Future<void> _extendTrial(BuildContext context, WidgetRef ref) async {
    final svc = ref.read(adminServiceProvider);
    final days = await showDialog<int>(
      context: context,
      builder: (_) => const _NumberDialog(
        title: 'Extend trial',
        label: 'Extra days from now',
        initial: 3,
      ),
    );
    if (days == null || !context.mounted) return;
    // Trial length counts from signup, so add the days already used.
    final created = cafe.createdAt ?? DateTime.now();
    final used = DateTime.now().difference(created).inDays + 1;
    await _run(
      context,
      () => svc.setTrial(cafe.id, totalDays: used + days),
      'Trial extended by $days day(s)',
    );
  }

  Future<void> _suspend(BuildContext context, WidgetRef ref) async {
    final svc = ref.read(adminServiceProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suspend this cafe?'),
        content: const Text(
          'The owner and all managers are blocked immediately. Their data is kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Suspend'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => svc.suspend(cafe.id), 'Cafe suspended');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Section(
      title: 'Access',
      subtitle:
          'Payment happens outside the app. Activate the cafe once you have been paid.',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => _activate(context, ref),
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              cafe.access == AccessState.active ? 'Renew / change' : 'Activate',
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _extendTrial(context, ref),
            icon: const Icon(Icons.hourglass_bottom),
            label: const Text('Extend trial'),
          ),
          if (cafe.status != CafeStatus.suspended)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => _suspend(context, ref),
              icon: const Icon(Icons.block),
              label: const Text('Suspend'),
            ),
        ],
      ),
    );
  }
}

class _ActivateChoice {
  const _ActivateChoice(this.until);
  final DateTime? until;
}

class _ActivateDialog extends StatefulWidget {
  const _ActivateDialog();

  @override
  State<_ActivateDialog> createState() => _ActivateDialogState();
}

class _ActivateDialogState extends State<_ActivateDialog> {
  DateTime? _until;
  bool _limited = true;

  DateTime get _defaultEnd {
    final n = DateTime.now();
    return DateTime(n.year, n.month + 1, n.day);
  }

  @override
  void initState() {
    super.initState();
    _until = _defaultEnd;
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _until ?? _defaultEnd,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (d != null) setState(() => _until = d);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Activate cafe'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _limited,
            onChanged: (v) => setState(() => _limited = v),
            title: const Text('Set an end date'),
            subtitle: Text(
              _limited
                  ? 'Blocks again after ${dayKey(_until ?? _defaultEnd)}'
                  : 'Stays active until you suspend it',
            ),
          ),
          if (_limited)
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.event),
              label: Text(dayKey(_until ?? _defaultEnd)),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, _ActivateChoice(_limited ? _until : null)),
          child: const Text('Activate'),
        ),
      ],
    );
  }
}

class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.label,
    required this.initial,
  });
  final String title;
  final String label;
  final int initial;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _c = TextEditingController(text: '${widget.initial}');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: widget.label),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final n = int.tryParse(_c.text);
            if (n != null && n > 0) Navigator.pop(context, n);
          },
          child: const Text('OK'),
        ),
      ],
    );
  }
}

class _LimitsCard extends ConsumerStatefulWidget {
  const _LimitsCard({required this.cafe});
  final CafeInfo cafe;

  @override
  ConsumerState<_LimitsCard> createState() => _LimitsCardState();
}

class _LimitsCardState extends ConsumerState<_LimitsCard> {
  late final _shops = TextEditingController(
    text: '${widget.cafe.limits.shops}',
  );
  late final _managers = TextEditingController(
    text: '${widget.cafe.limits.managers}',
  );
  late final _waiters = TextEditingController(
    text: '${widget.cafe.limits.waitersPerShop}',
  );

  @override
  void dispose() {
    _shops.dispose();
    _managers.dispose();
    _waiters.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String label) => SizedBox(
    width: 200,
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );

  Future<void> _save() async {
    final s = int.tryParse(_shops.text);
    final m = int.tryParse(_managers.text);
    final w = int.tryParse(_waiters.text);
    if (s == null || m == null || w == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter numbers only.')));
      return;
    }
    await _run(
      context,
      () => ref
          .read(adminServiceProvider)
          .setLimits(
            widget.cafe.id,
            CafeLimits(shops: s, managers: m, waitersPerShop: w),
          ),
      'Limits saved',
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Limits',
      subtitle:
          'Checked in the cafe app when the owner adds a shop or a manager adds a waiter.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _field(_shops, 'Max shops'),
              _field(_managers, 'Max managers'),
              _field(_waiters, 'Max waiters per shop'),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _save, child: const Text('Save limits')),
        ],
      ),
    );
  }
}

class _FeaturesCard extends ConsumerWidget {
  const _FeaturesCard({required this.cafe});
  final CafeInfo cafe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = cafe.features;
    final svc = ref.read(adminServiceProvider);
    return _Section(
      title: 'Features',
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Report export'),
            subtitle: const Text(
              'View PDF / View Excel in the owner\'s reports',
            ),
            value: f.reportsExport,
            onChanged: (v) => _run(
              context,
              () => svc.setFeatures(
                cafe.id,
                CafeFeatures(reportsExport: v, cancelOrders: f.cancelOrders),
              ),
              'Feature updated',
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cancel / revive orders'),
            subtitle: const Text(
              'Managers can cancel orders from Today\'s orders',
            ),
            value: f.cancelOrders,
            onChanged: (v) => _run(
              context,
              () => svc.setFeatures(
                cafe.id,
                CafeFeatures(reportsExport: f.reportsExport, cancelOrders: v),
              ),
              'Feature updated',
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageCard extends ConsumerWidget {
  const _UsageCard({required this.cafeId});
  final String cafeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(adminUsageProvider(cafeId));
    return _Section(
      title: 'Usage',
      child: usage.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Text('Could not load usage. $e'),
        data: (u) => Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            _kv('Shops', '${u.shops}'),
            _kv('Waiters', '${u.waiters}'),
            _kv('Menu items', '${u.menuItems}'),
            _kv('Sale lines', '${u.saleLines}'),
            _kv(
              'Last sale',
              u.lastSaleAt == null
                  ? 'never'
                  : '${dayKey(u.lastSaleAt!)} ${formatTime(u.lastSaleAt)}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k, style: const TextStyle(fontSize: 12)),
      Text(
        v,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _NoteCard extends ConsumerStatefulWidget {
  const _NoteCard({required this.cafeId});
  final String cafeId;

  @override
  ConsumerState<_NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends ConsumerState<_NoteCard> {
  final _c = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Fill the box once with the saved note, then leave it to the admin.
    final saved = ref.watch(adminNoteProvider(widget.cafeId)).valueOrNull;
    if (!_loaded && saved != null) {
      _loaded = true;
      _c.text = saved;
    }
    return _Section(
      title: 'Private note',
      subtitle: 'Only admins can see this (for example a payment reference).',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _c,
            maxLines: 3,
            decoration: const InputDecoration(isDense: true),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _run(
              context,
              () => ref
                  .read(adminServiceProvider)
                  .setNote(widget.cafeId, _c.text),
              'Note saved',
            ),
            child: const Text('Save note'),
          ),
        ],
      ),
    );
  }
}
