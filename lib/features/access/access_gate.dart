import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../models/cafe_info.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cafe_provider.dart';

/// Shows [child] only while the cafe may use the app (free trial or switched
/// on by the admin). Otherwise shows a "blocked" screen with a log-out button.
/// The security rules enforce the same thing on the data itself.
class CafeAccessGate extends ConsumerStatefulWidget {
  const CafeAccessGate({
    super.key,
    required this.cafeId,
    required this.isOwner,
    required this.child,
  });

  final String cafeId;
  final bool isOwner;
  final Widget child;

  @override
  ConsumerState<CafeAccessGate> createState() => _CafeAccessGateState();
}

class _CafeAccessGateState extends ConsumerState<CafeAccessGate> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // A trial can end while the app is open, so re-check now and then.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(cafeInfoProvider(widget.cafeId));
    return info.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.trf('Could not load profile: {0}', [e])),
          ),
        ),
      ),
      data: (cafe) => cafe.canUse
          ? widget.child
          : BlockedScreen(access: cafe.access, isOwner: widget.isOwner),
    );
  }
}

class BlockedScreen extends ConsumerWidget {
  const BlockedScreen({super.key, required this.access, required this.isOwner});
  final AccessState access;
  final bool isOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final (title, body) = switch (access) {
      AccessState.trialEnded => (
        'Free trial ended',
        'Your free trial has ended. Please contact the admin to activate your account.',
      ),
      AccessState.subscriptionEnded => (
        'Subscription ended',
        'Your subscription has ended. Please contact the admin to renew it.',
      ),
      _ => (
        'Account suspended',
        'This account has been suspended. Please contact the admin.',
      ),
    };
    return Scaffold(
      appBar: AppBar(actions: const [LanguageButton()]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr(title),
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  isOwner
                      ? context.tr(body)
                      : context.tr(
                          'This cafe is not active right now. Please ask the owner to contact the admin.',
                        ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () => ref.read(authServiceProvider).signOut(),
                  icon: const Icon(Icons.logout),
                  label: Text(context.tr('Log out')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
