import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'features/admin/admin_home.dart';
import 'features/admin/admin_login_screen.dart';
import 'features/admin/admin_providers.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';

/// Entry point of the platform admin portal. Same Firebase project as the
/// cafe app, deployed separately:
///   flutter build web -t lib/main_admin.dart -o build/admin
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const ProviderScope(child: AdminApp()));
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hisaab Admin',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const _AdminGate(),
    );
  }
}

class _AdminGate extends ConsumerWidget {
  const _AdminGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    return auth.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Auth error: $e'))),
      data: (user) {
        if (user == null) return const AdminLoginScreen();
        final isAdmin = ref.watch(isAdminProvider);
        return isAdmin.when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => _NotAdmin(message: '$e'),
          data: (ok) => ok
              ? const AdminHome()
              : const _NotAdmin(
                  message: 'This account is not an administrator.',
                ),
        );
      },
    );
  }
}

class _NotAdmin extends ConsumerWidget {
  const _NotAdmin({required this.message});
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.block, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => ref.read(authServiceProvider).signOut(),
              child: const Text('Log out'),
            ),
          ],
        ),
      ),
    ),
  );
}
