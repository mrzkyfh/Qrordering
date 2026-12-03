import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../bloc/auth_bloc.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return const SizedBox.shrink();
    final profile = auth.profile;
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    final initial = profile.fullName.trim().isEmpty
        ? '?'
        : profile.fullName.trim()[0].toUpperCase();
    return Scaffold(
      appBar: AppBar(title: const Text('Profil Petugas')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CircleAvatar(
            radius: 38,
            child: Text(
              initial,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            profile.fullName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            profile.outletName ?? 'Outlet belum dipilih',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 28),
          Card(
            elevation: 0,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('Peran'),
                  subtitle: const Text('Petugas Pesanan & Dapur'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: const Text('Email'),
                  subtitle: Text(email.endsWith('@pos.local') ? '-' : email),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            child: ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Pengaturan'),
              subtitle: const Text('Printer, koneksi, dan cetak otomatis'),
              trailing: const Icon(Icons.chevron_right),
              // `go` mengganti halaman Profil dalam riwayat router. Akibatnya
              // tombol Back dari Pengaturan tidak punya tujuan dan langsung
              // menutup aplikasi. Pengaturan adalah halaman turunan Profil,
              // jadi harus ditumpuk agar Back kembali ke Profil.
              onTap: () => context.push('/settings'),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () =>
                context.read<AuthBloc>().add(AuthLogoutRequested()),
            icon: const Icon(Icons.logout),
            label: const Text('Keluar dari Aplikasi'),
          ),
        ],
      ),
    );
  }
}
