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
      final auth = context.read<AuthBloc>().state;
      final profile = auth is AuthAuthenticated ? auth.profile : null;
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
                staffName: profile?.fullName ?? 'Petugas',
                staffRole: _staffRoleLabel(profile?.role.value),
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
    required this.staffName,
    required this.staffRole,
  });
  final bool kitchen;
  final int claimCount;
  final ValueChanged<bool> onMode;
  final String staffName;
  final String staffRole;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Container(
      height: 64,
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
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
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              'assets/images/logo.png',
              width: 36,
              height: 36,
              fit: BoxFit.cover,
            ),
          ),
          SizedBox(width: compact ? 8 : 12),
          Tooltip(
            message: kitchen ? 'Kembali ke Petugas' : 'Buka tampilan Dapur',
            child: OutlinedButton.icon(
              onPressed: () => onMode(!kitchen),
              icon: Icon(
                kitchen ? Icons.point_of_sale_outlined : Icons.restaurant,
                size: 18,
              ),
              label: Text(kitchen ? 'Petugas' : 'Dapur'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kitchen
                    ? Colors.white
                    : const Color(0xFF0F766E),
                side: BorderSide(
                  color: kitchen
                      ? Colors.white54
                      : const Color(0xFF0F766E).withValues(alpha: 0.4),
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
          ),
          const Spacer(),
          if (kitchen) ...[
            Tooltip(
              message: 'Terhubung',
              child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF35E887),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 8),
              const Text('Terhubung', style: TextStyle(color: Colors.white60)),
            ],
            SizedBox(width: compact ? 10 : 24),
            Text(
              '${DateTime.now().hour.toString().padLeft(2, '0')}.${DateTime.now().minute.toString().padLeft(2, '0')}',
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 14 : 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ] else ...[
            if (claimCount > 0)
              Flexible(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 8 : 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    compact
                        ? '$claimCount QRIS'
                        : '$claimCount klaim QRIS perlu dicek',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF78350F),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            if (claimCount > 0) SizedBox(width: compact ? 4 : 18),
            Flexible(
              child: TextButton(
                onPressed: () => context.push('/profile'),
                child: Text(
                  '$staffName · $staffRole',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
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
        if (box.maxWidth < 800) {
          final laneWidth = box.maxWidth - 32;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _Lane(
                title: 'ANTREAN',
                color: const Color(0xFFFFCC22),
                orders: queued,
                width: laneWidth,
                scrollOrders: false,
              ),
              const SizedBox(height: 24),
              _Lane(
                title: 'DIPROSES',
                color: const Color(0xFF4AA3FF),
                orders: cooking,
                width: laneWidth,
                scrollOrders: false,
              ),
              const SizedBox(height: 24),
              _Lane(
                title: 'SIAP DIANTAR',
                color: const Color(0xFF35E887),
                orders: ready,
                width: laneWidth,
                scrollOrders: false,
              ),
            ],
          );
        }

        final w = box.maxWidth >= 900 ? (box.maxWidth - 80) / 3 : 350.0;
        final laneHeight = box.maxHeight > 48
            ? box.maxHeight - 48
            : box.maxHeight;
        return Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              height: laneHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
            ),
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
    this.scrollOrders = true,
  });
  final String title;
  final Color color;
  final List<Order> orders;
  final double width;
  final bool scrollOrders;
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
        if (scrollOrders) Expanded(child: _ordersList()) else _ordersColumn(),
      ],
    ),
  );

  Widget _ordersList() => orders.isEmpty
      ? _emptyLane()
      : ListView(
          padding: const EdgeInsets.only(bottom: 14),
          children: [
            for (final order in orders)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _KitchenCard(order: order),
              ),
          ],
        );

  Widget _ordersColumn() => orders.isEmpty
      ? _emptyLane()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final order in orders)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _KitchenCard(order: order),
              ),
          ],
        );

  Widget _emptyLane() => Container(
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
            '${_duration(mins)}${mins >= 10 ? ' · Lama' : ' menunggu'}',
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
                      onComplete: selected.status == OrderStatus.ready
                          ? () => _complete(selected)
                          : null,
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
            onComplete: order.status == OrderStatus.ready
                ? () async {
                    Navigator.of(sheetContext).pop();
                    await _complete(order);
                  }
                : null,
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
      final target = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _TransferTableDialog(
          order: order,
          tables: tables,
          orders: widget.orders,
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
      if (targetOrder != null && target['_merge'] == true) {
        await widget.datasource.mergeOrders(order.id, targetOrder.id);
      } else if (targetOrder != null) {
        return;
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

  Future<void> _complete(Order order) async {
    if (saving || order.status != OrderStatus.ready) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Selesaikan pesanan?'),
        content: Text(
          'Pastikan pesanan ${_code(order)} sudah diantar ke '
          'Meja ${order.tableNumber ?? '-'}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sudah diantar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => saving = true);
    try {
      await widget.datasource.updateOrderStatus(order.id, OrderStatus.served);
      selectedId = null;
      await widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pesanan berhasil diselesaikan.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyelesaikan pesanan: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

class _TransferTableDialog extends StatefulWidget {
  const _TransferTableDialog({
    required this.order,
    required this.tables,
    required this.orders,
  });
  final Order order;
  final List<Map<String, dynamic>> tables;
  final List<Order> orders;

  @override
  State<_TransferTableDialog> createState() => _TransferTableDialogState();
}

class _TransferTableDialogState extends State<_TransferTableDialog> {
  Map<String, dynamic>? selected;
  bool merge = false;

  bool _hasActiveOrder(String? tableId) => widget.orders.any(
    (candidate) =>
        candidate.id != widget.order.id &&
        candidate.tableId == tableId &&
        !const {
          OrderStatus.cancelled,
          OrderStatus.void_,
          OrderStatus.served,
          OrderStatus.paid,
        }.contains(candidate.status),
  );

  @override
  Widget build(BuildContext context) {
    final tables = [
      ...widget.tables,
    ]..sort((a, b) => '${a['table_number']}'.compareTo('${b['table_number']}'));
    final selectedOccupied =
        selected != null && _hasActiveOrder(selected!['id']?.toString());
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 650, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 20, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pindahkan pesanan ${_code(widget.order)}',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Dari Meja ${widget.order.tableNumber ?? '-'} ke meja lain. '
                          'Pelanggan melihat nomor meja baru otomatis.',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFFF1F3F5),
                      foregroundColor: AppColors.textPrimary,
                    ),
                    child: const Text('Tutup'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth < 480 ? 3 : 4;
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: tables.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 1.65,
                              ),
                          itemBuilder: (context, index) {
                            final table = tables[index];
                            final id = table['id']?.toString();
                            final origin = id == widget.order.tableId;
                            final chosen = id == selected?['id']?.toString();
                            final occupied =
                                _hasActiveOrder(id) ||
                                table['status'] == 'occupied';
                            final enabled = !origin;
                            return InkWell(
                              onTap: !enabled
                                  ? null
                                  : () => setState(() {
                                      selected = table;
                                      if (!occupied) merge = false;
                                    }),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: origin
                                      ? const Color(0xFFFFF0BF)
                                      : chosen
                                      ? AppColors.primary
                                      : occupied
                                      ? const Color(0xFFF3F4F6)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: origin
                                        ? const Color(0xFFF59E0B)
                                        : chosen
                                        ? AppColors.primary
                                        : AppColors.border,
                                    width: chosen || origin ? 2 : 1,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '${table['table_number']}',
                                      style: TextStyle(
                                        color: chosen
                                            ? Colors.white
                                            : occupied && !origin
                                            ? AppColors.textDisabled
                                            : AppColors.textPrimary,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      origin
                                          ? 'Asal'
                                          : chosen
                                          ? 'Tujuan'
                                          : occupied
                                          ? 'Terisi'
                                          : 'Kosong',
                                      style: TextStyle(
                                        color: chosen
                                            ? Colors.white
                                            : origin
                                            ? const Color(0xFF804000)
                                            : occupied
                                            ? AppColors.textDisabled
                                            : AppColors.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Gabung dengan meja tujuan',
                                  style: TextStyle(fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  'Aktifkan jika tamu duduk bersama dan tagihan jadi satu.',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: merge,
                            onChanged: selectedOccupied
                                ? (value) => setState(() => merge = value)
                                : null,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(28, 16, 28, 20),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: selected == null || (selectedOccupied && !merge)
                        ? null
                        : () => Navigator.pop(context, {
                            ...selected!,
                            '_merge': merge,
                          }),
                    child: Text(
                      selected == null
                          ? 'Pilih meja tujuan'
                          : merge
                          ? 'Gabungkan pesanan'
                          : 'Pindah ke Meja ${selected!['table_number']}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _Chip(
                label: 'Perlu verifikasi',
                count: verificationCount,
                active: filter == _StaffFilter.verification,
                onTap: () => onFilterChanged(_StaffFilter.verification),
              ),
              const SizedBox(width: 8),
              _Chip(
                label: 'Menunggu bayar',
                count: waitingCount,
                active: filter == _StaffFilter.waiting,
                onTap: () => onFilterChanged(_StaffFilter.waiting),
              ),
              const SizedBox(width: 8),
              _Chip(
                label: 'Diproses',
                count: processedCount,
                active: filter == _StaffFilter.processed,
                onTap: () => onFilterChanged(_StaffFilter.processed),
              ),
            ],
          ),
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
                              ? const Color(0xFFF0FDFA)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selectedId == o.id
                                ? AppColors.primary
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
    this.onComplete,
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
  final Future<void> Function()? onComplete;
  final Future<void> Function()? onRefund;
  @override
  Widget build(BuildContext context) {
    final draft = order.status == OrderStatus.draft;
    final actions = draft
        ? Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    onPressed: saving ? null : () => onDecision(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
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
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 56,
                      child: OutlinedButton(
                        onPressed: saving ? null : onTransfer,
                        child: const Text('Pindahkan meja'),
                      ),
                    ),
                  ),
                  if (onComplete != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 56,
                        child: FilledButton(
                          onPressed: saving ? null : () => onComplete!(),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                          ),
                          child: const Text(
                            'Selesaikan pesanan',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (onRefund != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton(
                    onPressed: saving ? null : () => onRefund!(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    child: const Text('Batalkan & refund'),
                  ),
                ),
              ],
            ],
          );

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 20),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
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
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (draft)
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
                  if (draft) const SizedBox(height: 14),
                  if (draft)
                    TextField(
                      controller: note,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan verifikasi',
                        hintText: 'Wajib diisi bila belum cocok',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  const SizedBox(height: 12),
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
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          actions,
        ],
      ),
    );
  }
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

String _staffRoleLabel(String? role) => switch (role) {
  'owner' => 'Owner',
  'admin' => 'Admin',
  'kitchen' => 'Dapur',
  _ => 'Pelayan',
};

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
