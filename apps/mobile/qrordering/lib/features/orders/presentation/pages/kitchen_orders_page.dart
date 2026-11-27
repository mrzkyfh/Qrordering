import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/models/enums.dart';
import '../../../../shared/models/order.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/datasources/orders_datasource.dart';
import '../bloc/orders_bloc.dart';
import '../widgets/void_order_dialog.dart';

class KitchenOrdersPage extends StatelessWidget {
  const KitchenOrdersPage({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthBloc>().state;
    final outletId = auth is AuthAuthenticated
        ? auth.profile.outletId ?? ''
        : '';
    final datasource = OrdersDatasource();
    return BlocProvider(
      create: (_) =>
          OrdersBloc(datasource: datasource)
            ..add(OrdersLoadRequested(outletId)),
      child: _Board(outletId: outletId, datasource: datasource),
    );
  }
}

class _Board extends StatefulWidget {
  const _Board({required this.outletId, required this.datasource});
  final String outletId;
  final OrdersDatasource datasource;
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  bool kitchen = false, loadingClaims = true;
  List<PaymentClaim> claims = const [];
  Timer? timer;
  @override
  void initState() {
    super.initState();
    _loadClaims();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _loadClaims() async {
    try {
      final value = await widget.datasource.fetchPaymentClaims(widget.outletId);
      if (mounted) {
        setState(() {
          claims = value;
          loadingClaims = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loadingClaims = false);
    }
  }

  Future<void> _refresh() async {
    context.read<OrdersBloc>().add(OrdersRefreshRequested());
    await _loadClaims();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<OrdersBloc, OrdersState>(
    listenWhen: (a, b) => a.error != b.error && b.error != null,
    listener: (context, state) => ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(state.error!))),
    builder: (context, state) {
      final orders =
          state.activeOrders
              .where((o) => o.orderType == OrderType.selfOrder)
              .toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return Scaffold(
        backgroundColor: kitchen
            ? const Color(0xFF0E1114)
            : const Color(0xFFF7F7F8),
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(
                kitchen: kitchen,
                claimCount: claims.length,
                onMode: (v) => setState(() => kitchen = v),
                onRefresh: _refresh,
              ),
              Expanded(
                child: state.loading && orders.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : kitchen
                    ? _Kitchen(orders: orders)
                    : _Staff(
                        orders: orders,
                        claims: claims,
                        loading: loadingClaims,
                        datasource: widget.datasource,
                        onChanged: _refresh,
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.kitchen,
    required this.claimCount,
    required this.onMode,
    required this.onRefresh,
  });
  final bool kitchen;
  final int claimCount;
  final ValueChanged<bool> onMode;
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context) => Container(
    height: 64,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      color: kitchen ? const Color(0xFF15191C) : Colors.white,
      border: Border(
        bottom: BorderSide(
          color: kitchen ? const Color(0xFF292E33) : const Color(0xFFE5E7EB),
        ),
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
            color: AppColors.primary,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.qr_code_rounded, color: Colors.white),
        ),
        const SizedBox(width: 12),
        Text(
          kitchen ? 'Dapur' : 'Petugas',
          style: TextStyle(
            color: kitchen ? Colors.white : const Color(0xFF20242A),
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const Spacer(),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: false,
              icon: Badge(
                isLabelVisible: claimCount > 0,
                label: Text('$claimCount'),
                child: const Icon(Icons.verified_outlined),
              ),
              label: const Text('Petugas'),
            ),
            const ButtonSegment(
              value: true,
              icon: Icon(Icons.soup_kitchen_outlined),
              label: Text('Dapur'),
            ),
          ],
          selected: {kitchen},
          onSelectionChanged: (v) => onMode(v.first),
          style: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(
              kitchen ? Colors.white : null,
            ),
          ),
        ),
        IconButton(
          onPressed: onRefresh,
          icon: Icon(Icons.refresh, color: kitchen ? Colors.white70 : null),
        ),
        IconButton(
          onPressed: () => context.go('/profile'),
          icon: Icon(
            Icons.account_circle_outlined,
            color: kitchen ? Colors.white70 : null,
          ),
        ),
      ],
    ),
  );
}

class _Kitchen extends StatelessWidget {
  const _Kitchen({required this.orders});
  final List<Order> orders;
  @override
  Widget build(BuildContext context) {
    final queued = orders
            .where((o) => o.status == OrderStatus.confirmed)
            .toList(),
        cooking = orders
            .where((o) => o.status == OrderStatus.preparing)
            .toList(),
        ready = orders.where((o) => o.status == OrderStatus.ready).toList();
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth >= 900 ? (box.maxWidth - 80) / 3 : 350.0;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Lane(
                title: 'ANTREAN',
                color: const Color(0xFFFFCC22),
                orders: queued,
                width: w,
              ),
              const SizedBox(width: 16),
              _Lane(
                title: 'DIPROSES',
                color: const Color(0xFF4AA3FF),
                orders: cooking,
                width: w,
              ),
              const SizedBox(width: 16),
              _Lane(
                title: 'SIAP DIANTAR',
                color: const Color(0xFF35E887),
                orders: ready,
                width: w,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Lane extends StatelessWidget {
  const _Lane({
    required this.title,
    required this.color,
    required this.orders,
    required this.width,
  });
  final String title;
  final Color color;
  final List<Order> orders;
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: TextStyle(color: color, fontWeight: FontWeight.w900),
            ),
            const Spacer(),
            CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFF2A2F34),
              child: Text(
                '${orders.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (orders.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF171B1E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF30363B)),
            ),
            child: const Text(
              'Belum ada pesanan',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38),
            ),
          )
        else
          for (final order in orders)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _KitchenCard(order: order),
            ),
      ],
    ),
  );
}

class _KitchenCard extends StatelessWidget {
  const _KitchenCard({required this.order});
  final Order order;
  @override
  Widget build(BuildContext context) {
    final mins = DateTime.now().difference(order.createdAt.toLocal()).inMinutes;
    final next = order.status == OrderStatus.confirmed
        ? OrderStatus.preparing
        : order.status == OrderStatus.preparing
        ? OrderStatus.ready
        : null;
    final label = order.status == OrderStatus.confirmed
        ? 'Terima pesanan'
        : order.status == OrderStatus.preparing
        ? 'Siap disajikan'
        : 'Menunggu diantar pelayan';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E21),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: mins >= 10 && order.status == OrderStatus.preparing
              ? const Color(0xFFB75D00)
              : const Color(0xFF30363B),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _code(order),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                'Meja ${order.tableNumber ?? '-'}',
                style: const TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          Text(
            '◷ ${_duration(mins)}${mins >= 10 ? ' · Lama' : ' menunggu'}',
            style: TextStyle(
              color: mins >= 10
                  ? const Color(0xFFFFD21F)
                  : const Color(0xFF9EA4AA),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          for (final item in order.items ?? const <OrderItem>[])
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                '${item.quantity}×   ${item.menuItem?.name ?? 'Menu'}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          if ((order.customerOrderNote ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF473800),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                order.customerOrderNote!,
                style: const TextStyle(
                  color: Color(0xFFFFD332),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: next == null
                    ? const Color(0xFF2B3035)
                    : AppColors.primary,
                disabledBackgroundColor: const Color(0xFF2B3035),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: next == null
                  ? null
                  : () => context.read<OrdersBloc>().add(
                      OrderStatusUpdateRequested(order.id, next),
                    ),
              child: Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Staff extends StatefulWidget {
  const _Staff({
    required this.orders,
    required this.claims,
    required this.loading,
    required this.datasource,
    required this.onChanged,
  });
  final List<Order> orders;
  final List<PaymentClaim> claims;
  final bool loading;
  final OrdersDatasource datasource;
  final Future<void> Function() onChanged;
  @override
  State<_Staff> createState() => _StaffState();
}

class _StaffState extends State<_Staff> {
  String? selectedId;
  _StaffFilter filter = _StaffFilter.verification;
  final checks = [false, false, false];
  final note = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final byOrder = {for (final c in widget.claims) c.orderId: c};
    final operationalOrders = widget.orders
        .where(
          (o) => const {
            OrderStatus.draft,
            OrderStatus.confirmed,
            OrderStatus.preparing,
            OrderStatus.ready,
          }.contains(o.status),
        )
        .toList();
    final verification = operationalOrders
        .where(
          (o) => o.status == OrderStatus.draft && byOrder.containsKey(o.id),
        )
        .toList();
    final waiting = operationalOrders
        .where(
          (o) => o.status == OrderStatus.draft && !byOrder.containsKey(o.id),
        )
        .toList();
    final processed = operationalOrders
        .where((o) => o.status != OrderStatus.draft)
        .toList();
    final pending = switch (filter) {
      _StaffFilter.verification => verification,
      _StaffFilter.waiting => waiting,
      _StaffFilter.processed => processed,
    };
    final selected =
        widget.orders.where((o) => o.id == selectedId).firstOrNull ??
        (pending.isNotEmpty ? pending.first : null);
    return LayoutBuilder(
      builder: (_, box) {
        void selectOrder(String id) {
          setState(() => selectedId = id);
          if (box.maxWidth < 800) {
            final order = operationalOrders.firstWhere((o) => o.id == id);
            _showMobileDetail(order, byOrder[id]);
          }
        }

        final list = _StaffList(
          orders: pending,
          claims: byOrder,
          selectedId: selected?.id,
          filter: filter,
          verificationCount: verification.length,
          waitingCount: waiting.length,
          processedCount: processed.length,
          onFilterChanged: (value) => setState(() {
            filter = value;
            selectedId = null;
          }),
          onSelected: selectOrder,
        );
        if (box.maxWidth < 800) return list;
        return Row(
          children: [
            SizedBox(width: 445, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: selected == null
                  ? const Center(
                      child: Text('Belum ada pesanan yang perlu diperiksa'),
                    )
                  : _Detail(
                      order: selected,
                      claim: byOrder[selected.id],
                      checks: checks,
                      note: note,
                      saving: saving,
                      onCheck: (i, v) => setState(() => checks[i] = v),
                      onDecision: (paid) =>
                          _decide(selected, byOrder[selected.id], paid),
                      onTransfer: () => _transfer(selected),
                      onRefund: selected.hasPayment
                          ? () async {
                              final changed = await showRefundOrderDialog(
                                context,
                                order: selected,
                              );
                              if (changed) await widget.onChanged();
                            }
                          : null,
                    ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showMobileDetail(Order order, PaymentClaim? claim) async {
    final mobileChecks = [...checks];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (_, setSheetState) => SizedBox(
          height: MediaQuery.sizeOf(context).height * .88,
          child: _Detail(
            order: order,
            claim: claim,
            checks: mobileChecks,
            note: note,
            saving: saving,
            onCheck: (i, value) => setSheetState(() {
              mobileChecks[i] = value;
              checks[i] = value;
            }),
            onDecision: (paid) async {
              await _decide(order, claim, paid);
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            },
            onTransfer: () async {
              Navigator.of(sheetContext).pop();
              await _transfer(order);
            },
            onRefund: order.hasPayment
                ? () async {
                    final changed = await showRefundOrderDialog(
                      context,
                      order: order,
                    );
                    if (changed) await widget.onChanged();
                  }
                : null,
          ),
        ),
      ),
    );
  }

  Future<void> _decide(Order order, PaymentClaim? claim, bool paid) async {
    if (saving) return;
    if (!paid) {
      final reason = await _showRejectPaymentDialog(context, order);
      if (reason == null || !mounted) return;
      note.text = reason;
    }
    if (paid && claim != null && !checks.every((v) => v)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Centang seluruh pemeriksaan mutasi.')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      if (claim != null) {
        await widget.datasource.reviewPaymentClaim(
          claim.id,
          paid ? 'PAID' : 'VERIFICATION_FAILED',
          reason: paid ? null : note.text,
        );
      } else if (paid) {
        context.read<OrdersBloc>().add(
          OrderSendToKitchenRequested(order.id, order.outletId),
        );
      } else {
        context.read<OrdersBloc>().add(
          OrderQrRejectRequested(order.id, note.text.trim()),
        );
      }
      selectedId = null;
      note.clear();
      for (var i = 0; i < checks.length; i++) {
        checks[i] = false;
      }
      await widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal memproses: $e')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _transfer(Order order) async {
    try {
      final tables = await widget.datasource.fetchTables(order.outletId);
      if (!mounted) return;
      final target = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                'Pindahkan pesanan ${_code(order)}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text('Dari Meja ${order.tableNumber ?? '-'} ke meja lain.'),
              const SizedBox(height: 16),
              for (final table in tables.where((t) => t['id'] != order.tableId))
                ListTile(
                  leading: const Icon(Icons.table_restaurant_outlined),
                  title: Text('Meja ${table['table_number']}'),
                  subtitle: Text(
                    table['status'] == 'occupied' ? 'Terisi' : 'Kosong',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheetContext, table),
                ),
            ],
          ),
        ),
      );
      if (target == null) return;
      final targetTableId = target['id'] as String;
      final targetOrder = widget.orders
          .where(
            (candidate) =>
                candidate.id != order.id &&
                candidate.tableId == targetTableId &&
                !const {
                  OrderStatus.cancelled,
                  OrderStatus.void_,
                  OrderStatus.served,
                  OrderStatus.paid,
                }.contains(candidate.status),
          )
          .firstOrNull;
      if (targetOrder != null) {
        if (!mounted) return;
        final merge = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Meja tujuan masih terisi'),
            content: Text(
              'Meja ${target['table_number']} memiliki pesanan '
              '${_code(targetOrder)}. Gabungkan kedua pesanan?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Gabungkan pesanan'),
              ),
            ],
          ),
        );
        if (merge != true) return;
        await widget.datasource.mergeOrders(order.id, targetOrder.id);
      } else {
        await widget.datasource.transferTable(order.id, targetTableId);
      }
      await widget.onChanged();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memindahkan meja: $error')),
        );
      }
    }
  }
}

class _StaffList extends StatelessWidget {
  const _StaffList({
    required this.orders,
    required this.claims,
    required this.selectedId,
    required this.filter,
    required this.verificationCount,
    required this.waitingCount,
    required this.processedCount,
    required this.onFilterChanged,
    required this.onSelected,
  });
  final List<Order> orders;
  final Map<String, PaymentClaim> claims;
  final String? selectedId;
  final _StaffFilter filter;
  final int verificationCount;
  final int waitingCount;
  final int processedCount;
  final ValueChanged<_StaffFilter> onFilterChanged;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFF7F7F8),
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            _Chip(
              label: 'Perlu verifikasi',
              count: verificationCount,
              active: filter == _StaffFilter.verification,
              onTap: () => onFilterChanged(_StaffFilter.verification),
            ),
            _Chip(
              label: 'Menunggu bayar',
              count: waitingCount,
              active: filter == _StaffFilter.waiting,
              onTap: () => onFilterChanged(_StaffFilter.waiting),
            ),
            _Chip(
              label: 'Diproses',
              count: processedCount,
              active: filter == _StaffFilter.processed,
              onTap: () => onFilterChanged(_StaffFilter.processed),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: orders.isEmpty
              ? const Center(child: Text('Tidak ada pesanan baru'))
              : ListView.separated(
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final o = orders[i], claim = claims[o.id];
                    return InkWell(
                      onTap: () => onSelected(o.id),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: selectedId == o.id
                              ? const Color(0xFFFFF8F8)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selectedId == o.id
                                ? AppColors.error
                                : const Color(0xFFDDE1E5),
                            width: selectedId == o.id ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${_code(o)} · Meja ${o.tableNumber ?? '-'}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${DateTime.now().difference(o.createdAt.toLocal()).inMinutes} menit lalu',
                                  style: const TextStyle(
                                    color: Colors.black54,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: claim != null
                                        ? const Color(0xFFFFF0BF)
                                        : const Color(0xFFE8EAED),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _staffOrderLabel(o, claim),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  _rupiah(o.totalAmount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.order,
    required this.claim,
    required this.checks,
    required this.note,
    required this.saving,
    required this.onCheck,
    required this.onDecision,
    required this.onTransfer,
    this.onRefund,
  });
  final Order order;
  final PaymentClaim? claim;
  final List<bool> checks;
  final TextEditingController note;
  final bool saving;
  final void Function(int, bool) onCheck;
  final ValueChanged<bool> onDecision;
  final VoidCallback onTransfer;
  final Future<void> Function()? onRefund;
  @override
  Widget build(BuildContext context) => Container(
    color: Colors.white,
    padding: const EdgeInsets.all(28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Pesanan ${_code(order)} · Meja ${order.tableNumber ?? '-'} · ${claim == null ? 'Belum bayar' : 'QRIS'}',
                style: const TextStyle(
                  color: Colors.black54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF0BF),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                claim == null ? 'Menunggu pembayaran' : 'Menunggu verifikasi',
                style: const TextStyle(
                  color: Color(0xFF804000),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        Text(
          _rupiah(order.totalAmount),
          style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 22),
        if (order.status == OrderStatus.draft)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  claim == null
                      ? 'Validasi pesanan pelanggan'
                      : 'Cocokkan dengan mutasi merchant',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                for (var i = 0; i < checks.length; i++)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: checks[i],
                    onChanged: (v) => onCheck(i, v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      [
                        'Nominal sama persis: ${_rupiah(order.totalAmount)}',
                        'Waktu masuk sesuai klaim',
                        'Pembayaran belum dipakai untuk pesanan lain',
                      ][i],
                    ),
                  ),
              ],
            ),
          ),
        if (order.status == OrderStatus.draft) const SizedBox(height: 16),
        if (order.status == OrderStatus.draft)
          TextField(
            controller: note,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Catatan verifikasi',
              hintText: 'Wajib diisi bila belum cocok',
              border: OutlineInputBorder(),
            ),
          ),
        const SizedBox(height: 16),
        const Divider(),
        for (final item in order.items ?? const <OrderItem>[])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${item.quantity}× ${item.menuItem?.name ?? 'Menu'}',
                  ),
                ),
                Text(_rupiah(item.subtotal)),
              ],
            ),
          ),
        if ((order.customerOrderNote ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Catatan pelanggan: ${order.customerOrderNote}',
              style: const TextStyle(color: Colors.black54),
            ),
          ),
        const Spacer(),
        if (order.status == OrderStatus.draft)
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    onPressed: saving ? null : () => onDecision(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Belum cocok',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 56,
                  child: FilledButton(
                    onPressed: saving ? null : () => onDecision(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      claim == null
                          ? 'Terima & kirim ke dapur'
                          : 'Konfirmasi pembayaran',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton.icon(
                    onPressed: saving ? null : onTransfer,
                    icon: const Icon(Icons.table_restaurant_outlined),
                    label: const Text('Pindahkan meja'),
                  ),
                ),
              ),
              if (onRefund != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: OutlinedButton.icon(
                      onPressed: saving ? null : () => onRefund!(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                      ),
                      icon: const Icon(Icons.currency_exchange),
                      label: const Text('Batalkan & refund'),
                    ),
                  ),
                ),
              ],
            ],
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.onTap,
    this.count = 0,
    this.active = false,
  });
  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(99),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: active ? AppColors.primary : Colors.white,
        border: Border.all(
          color: active ? AppColors.primary : const Color(0xFFDDE1E5),
        ),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF374151),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 11,
            backgroundColor: active ? Colors.white : const Color(0xFFF1F3F5),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 10,
                color: active ? AppColors.primary : Colors.black54,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

enum _StaffFilter { verification, waiting, processed }

String _staffOrderLabel(Order order, PaymentClaim? claim) {
  if (claim != null && order.status == OrderStatus.draft) return 'Klaim QRIS';
  return switch (order.status) {
    OrderStatus.draft => 'Menunggu bayar',
    OrderStatus.confirmed => 'Diterima',
    OrderStatus.preparing => 'Diproses dapur',
    OrderStatus.ready => 'Siap diantar',
    _ => order.status.label,
  };
}

Future<String?> _showRejectPaymentDialog(
  BuildContext context,
  Order order,
) async {
  const reasons = [
    'Nominal tidak sesuai',
    'Pembayaran tidak ditemukan',
    'Sudah dipakai untuk pesanan lain',
    'Lainnya',
  ];
  var selected = reasons.first;
  final note = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('Tolak pembayaran ${_code(order)}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Meja ${order.tableNumber ?? '-'} · QRIS · ${_rupiah(order.totalAmount)}',
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 16),
                RadioGroup<String>(
                  groupValue: selected,
                  onChanged: (value) => setState(() => selected = value!),
                  child: Column(
                    children: [
                      for (final reason in reasons)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: reason,
                          title: Text(reason),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: note,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Catatan untuk pelanggan (wajib)',
                    hintText: 'Jelaskan masalah pembayaran secara singkat',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Pesanan tidak diteruskan ke dapur dan pelanggan bisa membayar ulang.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: note.text.trim().length < 3
                ? null
                : () => Navigator.pop(
                    dialogContext,
                    '$selected. ${note.text.trim()}',
                  ),
            child: const Text('Tolak pembayaran'),
          ),
        ],
      ),
    ),
  );
  note.dispose();
  return result;
}

String _code(Order o) {
  final raw = o.orderNumber.trim();
  if (raw.isNotEmpty) return raw.startsWith('#') ? raw.substring(1) : raw;
  return 'A-${o.id.substring(0, 3).toUpperCase()}';
}

String _duration(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
String _rupiah(double v) {
  final d = v.round().toString(), out = StringBuffer();
  for (var i = 0; i < d.length; i++) {
    if (i > 0 && (d.length - i) % 3 == 0) out.write('.');
    out.write(d[i]);
  }
  return 'Rp$out';
}
