import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../auth/presentation/bloc/auth_bloc.dart';

class OperationsShell extends StatelessWidget {
  const OperationsShell({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final profileActive = GoRouterState.of(context).uri.path == '/profile';
    return Scaffold(
      body: child,
      // Layar operasional dipakai sebagai display outlet. Navigasi bawah
      // mengurangi tinggi kanban; tombol profil tersedia di header layar.
      floatingActionButton: profileActive
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.read<AuthBloc>().add(AuthLogoutRequested()),
              icon: const Icon(Icons.logout),
              label: const Text('Keluar'),
            )
          : null,
    );
  }
}
