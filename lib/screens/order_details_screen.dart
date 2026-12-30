import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/customer_api_service.dart';
import '../state/cart_manager.dart';
import '../theme/app_theme.dart';
import 'track_order_screen.dart';

class OrderDetailsScreen extends StatefulWidget {
  final String orderId;
  final String? rawOrderId;
  final String status;
  final String dateSubtitle;
  final List<Map<String, dynamic>> items;
  final int subtotal;
  final int discount;
  final int grandTotal;
  final String deliveryAddress;
  final String riderName;
  final double rating;

  const OrderDetailsScreen({
    super.key,
    this.orderId = '#YD-100001',
    this.rawOrderId,
    this.status = 'PENDING_PICKUP',
    this.dateSubtitle = '',
    this.items = const [],
    this.subtotal = 0,
    this.discount = 0,
    this.grandTotal = 0,
    this.deliveryAddress = 'Doorstep Delivery',
    this.riderName = 'Assigned Partner',
    this.rating = 5.0,
  });

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  late String _status;
  late String _dateSubtitle;
  late String _deliveryAddress;
  late String _riderName;
  late double _rating;
  late List<Map<String, dynamic>> _items;
  late int _subtotal;
  late int _discount;
  late int _grandTotal;
  double _deliveryFee = 0.0;
  List<String> _pickupPhotos = [];
  double? _actualWeightKg;
  double? _estimatedWeightKg;
  DateTime? _weightConfirmedAt;
  bool _canAddItems = false;

  @override
  void initState() {
    super.initState();
    _status = widget.status;
    _deliveryAddress = widget.deliveryAddress;
    _riderName = widget.riderName;
    _rating = widget.rating;
    _discount = widget.discount;

    // 1. Sanitize items and ensure individual prices are NEVER zero
    _items = _sanitizeItems(widget.items);

    // 2. Sanitize subtotal and grand total so bill is NEVER zero
    final computedSubtotal = _items.fold<int>(
      0,
      (sum, i) => sum + ((i['price'] as num?)?.toInt() ?? 0),
    );
    _subtotal = widget.subtotal > 0 ? widget.subtotal : computedSubtotal;
    _grandTotal = widget.grandTotal > 0
        ? widget.grandTotal
        : (_subtotal > 0 ? (_subtotal - _discount) : computedSubtotal);

    // 3. Sanitize date subtitle dynamically
    if (widget.dateSubtitle.isNotEmpty &&
        !widget.dateSubtitle.contains('18 Oct 2026')) {
      _dateSubtitle = widget.dateSubtitle;
    } else {
      final now = DateTime.now();
      final months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      _dateSubtitle =
          'Ordered on ${now.day} ${months[now.month - 1]} ${now.year}';
    }

    // 4. Load live order details if rawOrderId is provided
    if (widget.rawOrderId != null && widget.rawOrderId!.isNotEmpty) {
      _fetchLiveOrder();
    }
  }

  String get cleanOrderId {
    final clean = widget.orderId
        .replaceAll('YD-YD-', 'YD-')
        .replaceAll('#YD-YD-', '#YD-')
        .replaceAll('##', '#')
        .trim();
    if (clean.startsWith('#')) return clean;
    return '#$clean';
  }

  List<Map<String, dynamic>> _sanitizeItems(List<Map<String, dynamic>> source) {
    if (source.isEmpty) return [];
    return source.map((it) {
      final name =
          it['name']?.toString() ?? it['item']?.toString() ?? 'Laundry Item';
      final service =
          it['serviceName']?.toString() ??
          it['service']?.toString() ??
          'Care Service';
      final serviceLower = service.toLowerCase();
      final qty = (it['quantity'] as num?)?.toInt() ?? 1;
      final matches = CartManager.instance.catalog.where(
        (c) =>
            c.name.toLowerCase() == name.toLowerCase() &&
            (c.category.title.toLowerCase() == serviceLower ||
                serviceLower == 'care service'),
      );
      final isWeightItem =
          (it['unitPrice'] is num && (it['unitPrice'] as num) == 0) ||
          serviceLower.contains('wash & fold') ||
          serviceLower.contains('wash & iron') ||
          serviceLower == 'wash_fold' ||
          serviceLower == 'wash_iron' ||
          (matches.isNotEmpty && matches.first.isWeightBased);

      int price =
          (it['price'] as num?)?.toInt() ??
          (it['lineTotal'] as num?)?.toInt() ??
          0;

      if (price <= 0 && !isWeightItem) {
        final unitPrice = (it['unitPrice'] as num?)?.toInt();
        if (unitPrice != null && unitPrice > 0) {
          price = unitPrice * qty;
        } else if (matches.isNotEmpty && matches.first.price > 0) {
          price = matches.first.price * qty;
        } else {
          final anyMatch = CartManager.instance.catalog.where(
            (c) =>
                c.name.toLowerCase() == name.toLowerCase() &&
                !c.isWeightBased &&
                c.price > 0,
          );
          if (anyMatch.isNotEmpty) {
            price = anyMatch.first.price * qty;
          }
        }
      }

      return {
        'name': name,
        'service': service,
        'quantity': qty,
        'price': price,
        'isWeightBased': isWeightItem,
      };
    }).toList();
  }

  Future<void> _fetchLiveOrder() async {
    try {
      final order = await CustomerApiService.instance.getOrderById(
        widget.rawOrderId!,
      );
      if (!mounted) return;

      final pricing = (order['pricing'] is Map)
          ? (order['pricing'] as Map<String, dynamic>)
          : null;
      final subtotalRaw = pricing?['subtotal'] ?? order['subtotal'];
      final discountRaw = pricing?['discount'] ?? order['discount'];
      final deliveryRaw = pricing?['deliveryFee'] ?? order['deliveryFee'];
      final totalRaw =
          pricing?['total'] ??
          order['amount'] ??
          order['finalAmount'] ??
          order['totalAmount'] ??
          order['total'];

      final itemsRaw = (order['items'] is List) ? (order['items'] as List) : [];
      final freshItems = itemsRaw.isNotEmpty
          ? _sanitizeItems(itemsRaw.cast<Map<String, dynamic>>())
          : _items;

      final computed = freshItems.fold<int>(
        0,
        (sum, i) => sum + ((i['price'] as num?)?.toInt() ?? 0),
      );
      final sub =
          (subtotalRaw as num?)?.toInt() ??
          (computed > 0 ? computed : _subtotal);
      final disc = (discountRaw as num?)?.toInt() ?? _discount;
      final deliv = (deliveryRaw as num?)?.toDouble() ?? _deliveryFee;
      final grand =
          (totalRaw as num?)?.toInt() ?? (sub > 0 ? (sub - disc) : _grandTotal);

      final photosRaw = (order['pickupPhotos'] is List)
          ? (order['pickupPhotos'] as List)
                .map((e) => e.toString())
                .where((u) => u.isNotEmpty)
                .toList()
          : _pickupPhotos;
      final actualW = (order['actualWeightKg'] as num?)?.toDouble();
      final estW = (order['estimatedWeightKg'] as num?)?.toDouble();
      final confirmedAtStr = order['weightConfirmedAt']?.toString();
      final confirmedAt = confirmedAtStr != null
          ? DateTime.tryParse(confirmedAtStr)
          : null;
      final payStatus =
          order['paymentStatus']?.toString().toUpperCase() ?? 'PENDING';
      final rawStatus = (order['status']?.toString() ?? _status).toUpperCase();
      final canAdd = order['canAddItems'] is bool
          ? order['canAddItems'] == true
          : ((rawStatus == 'PENDING_PICKUP' || rawStatus == 'ASSIGNED') &&
                confirmedAt == null &&
                payStatus != 'PAID');

      setState(() {
        if (order['status'] != null) _status = rawStatus;
        _canAddItems = canAdd;
        if (order['rider']?['name'] != null) {
          _riderName = order['rider']['name'].toString();
        }
        _deliveryFee = deliv;
        _items = freshItems;
        _subtotal = sub;
        _discount = disc;
        _grandTotal = grand;
        _pickupPhotos = photosRaw;
        if (actualW != null) _actualWeightKg = actualW;
        if (estW != null) _estimatedWeightKg = estW;
        if (confirmedAt != null) _weightConfirmedAt = confirmedAt;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDelivered = _status.toUpperCase() == 'DELIVERED';
    final isCancelled = _status.toUpperCase() == 'CANCELLED';

    final badgeBg = isDelivered
        ? const Color(0xFFECFDF5)
        : isCancelled
        ? const Color(0xFFFEF2F2)
        : const Color(0xFFEFF6FF);

    final badgeTextColor = isDelivered
        ? const Color(0xFF059669)
        : isCancelled
        ? const Color(0xFFDC2626)
        : AppColors.primary;

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.chevron_left_rounded,
                color: AppColors.textPrimary,
                size: 26,
              ),
            ),
          ),
        ),
        title: Text(
          'Order Details',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Order ID Card
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'ID: $cleanOrderId',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _status,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: badgeTextColor,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _dateSubtitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  if (_actualWeightKg != null ||
                      _estimatedWeightKg != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.scale_rounded,
                            size: 16,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _weightConfirmedAt != null &&
                                      _actualWeightKg != null
                                  ? 'Confirmed Weight: ${_actualWeightKg!.toStringAsFixed(1)} kg'
                                  : 'Estimated Weight: ${(_estimatedWeightKg ?? 0).toStringAsFixed(1)} kg (finalized by rider)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pickupPhotos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Pickup Clothes Photos (${_pickupPhotos.length})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _pickupPhotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, idx) {
                          final url = _pickupPhotos[idx];
                          return GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  insetPadding: const EdgeInsets.all(12),
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Center(
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 74,
                                height: 74,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 74,
                                  height: 74,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 2. Items Breakdown Card
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Items Breakdown',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (widget.rawOrderId != null &&
                          widget.rawOrderId!.isNotEmpty &&
                          _canAddItems)
                        InkWell(
                          onTap: _openAddMoreItemsSheet,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.add_rounded,
                                  size: 15,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'Add More',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Standard Laundry Wash & Care',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    )
                  else
                    ..._items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: RichText(
                                text: TextSpan(
                                  text: '${item['name']} (${item['service']}) ',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: 'x${item['quantity']}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              item['isWeightBased'] == true &&
                                      ((item['price'] as num?)?.toInt() ?? 0) <=
                                          0
                                  ? 'Per KG'
                                  : '₹${item['price']}',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize:
                                    item['isWeightBased'] == true &&
                                        ((item['price'] as num?)?.toInt() ??
                                                0) <=
                                            0
                                    ? 12
                                    : 14,
                                fontWeight: FontWeight.w800,
                                color:
                                    item['isWeightBased'] == true &&
                                        ((item['price'] as num?)?.toInt() ??
                                                0) <=
                                            0
                                    ? const Color(0xFF0284C7)
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_actualWeightKg != null ||
                      _estimatedWeightKg != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.scale_rounded,
                            size: 16,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _weightConfirmedAt != null &&
                                      _actualWeightKg != null
                                  ? 'Confirmed Weight: ${_actualWeightKg!.toStringAsFixed(1)} kg'
                                  : 'Estimated Weight: ${(_estimatedWeightKg ?? 0).toStringAsFixed(1)} kg (finalized by rider)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pickupPhotos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Pickup Clothes Photos (${_pickupPhotos.length})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _pickupPhotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, idx) {
                          final url = _pickupPhotos[idx];
                          return GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  insetPadding: const EdgeInsets.all(12),
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Center(
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 74,
                                height: 74,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 74,
                                  height: 74,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 3. Bill Details Card
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bill Details',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildBillRow(label: 'Subtotal', value: '₹$_subtotal'),
                  const SizedBox(height: 10),
                  _buildBillRow(
                    label: 'Delivery Partner Fee',
                    value: _deliveryFee <= 0
                        ? 'FREE'
                        : '₹${CartManager.formatRupees(_deliveryFee)}',
                    valueColor: _deliveryFee <= 0
                        ? const Color(0xFF059669)
                        : AppColors.textPrimary,
                  ),
                  const SizedBox(height: 10),
                  _buildBillRow(
                    label: 'Promo Discount',
                    value: '-₹$_discount',
                    valueColor: const Color(0xFF059669),
                  ),
                  const SizedBox(height: 10),
                  _buildBillRow(
                    label: 'Taxes & Charges',
                    value: '${CartManager.taxPercent.round()}% GST',
                    valueColor: const Color(0xFF64748B),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _weightConfirmedAt == null &&
                                (_estimatedWeightKg != null ||
                                    _items.any(
                                      (i) => i['isWeightBased'] == true,
                                    ))
                            ? 'Estimated Total'
                            : 'Grand Total',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '₹$_grandTotal',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  if (_actualWeightKg != null ||
                      _estimatedWeightKg != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.scale_rounded,
                            size: 16,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _weightConfirmedAt != null &&
                                      _actualWeightKg != null
                                  ? 'Confirmed Weight: ${_actualWeightKg!.toStringAsFixed(1)} kg'
                                  : 'Estimated Weight: ${(_estimatedWeightKg ?? 0).toStringAsFixed(1)} kg (finalized by rider)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pickupPhotos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Pickup Clothes Photos (${_pickupPhotos.length})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _pickupPhotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, idx) {
                          final url = _pickupPhotos[idx];
                          return GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  insetPadding: const EdgeInsets.all(12),
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Center(
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 74,
                                height: 74,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 74,
                                  height: 74,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 4. Delivery Address Card
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Delivery Address',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _deliveryAddress,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF64748B),
                      height: 1.45,
                    ),
                  ),
                  if (_actualWeightKg != null ||
                      _estimatedWeightKg != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.scale_rounded,
                            size: 16,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _weightConfirmedAt != null &&
                                      _actualWeightKg != null
                                  ? 'Confirmed Weight: ${_actualWeightKg!.toStringAsFixed(1)} kg'
                                  : 'Estimated Weight: ${(_estimatedWeightKg ?? 0).toStringAsFixed(1)} kg (finalized by rider)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pickupPhotos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Pickup Clothes Photos (${_pickupPhotos.length})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _pickupPhotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, idx) {
                          final url = _pickupPhotos[idx];
                          return GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  insetPadding: const EdgeInsets.all(12),
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Center(
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 74,
                                height: 74,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 74,
                                  height: 74,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 5. Your Rating Card
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'YOUR RATING',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF94A3B8),
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Delivered by $_riderName',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFF59E0B),
                            size: 20,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _rating.toStringAsFixed(1),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (_actualWeightKg != null ||
                      _estimatedWeightKg != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.scale_rounded,
                            size: 16,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _weightConfirmedAt != null &&
                                      _actualWeightKg != null
                                  ? 'Confirmed Weight: ${_actualWeightKg!.toStringAsFixed(1)} kg'
                                  : 'Estimated Weight: ${(_estimatedWeightKg ?? 0).toStringAsFixed(1)} kg (finalized by rider)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pickupPhotos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Pickup Clothes Photos (${_pickupPhotos.length})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 74,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _pickupPhotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, idx) {
                          final url = _pickupPhotos[idx];
                          return GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  insetPadding: const EdgeInsets.all(12),
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Center(
                                          child: Image.network(
                                            url,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                url,
                                width: 74,
                                height: 74,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 74,
                                  height: 74,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            if (!isDelivered && !isCancelled) ...[
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.navigation_outlined, size: 20),
                  label: Text(
                    'Track Live Order',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TrackOrderScreen(
                          orderId: cleanOrderId,
                          rawOrderId: widget.rawOrderId,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 6. Download Invoice Button
            Container(
              width: double.infinity,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async {
                    final targetId =
                        widget.rawOrderId ??
                        widget.orderId
                            .replaceAll('#', '')
                            .replaceAll('YD-', '');
                    Map<String, dynamic>? invoiceData;
                    try {
                      invoiceData = await CustomerApiService.instance
                          .getOrderInvoice(targetId);
                    } catch (_) {}

                    final invNum =
                        invoiceData?['invoiceNumber']?.toString() ??
                        'INV-$cleanOrderId';
                    if (context.mounted) {
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          title: Row(
                            children: [
                              const Icon(
                                Icons.receipt_long_rounded,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Tax Invoice',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Invoice No: $invNum',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Order Reference: $cleanOrderId',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Grand Total: ₹$_grandTotal',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Status: ${_status == 'DELIVERED' ? 'PAID' : 'PENDING ON DELIVERY'}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(
                                'Close',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.download_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Download Invoice',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Future<void> _openAddMoreItemsSheet() async {
    if (widget.rawOrderId == null || widget.rawOrderId!.isEmpty) return;
    if (CartManager.instance.catalog.isEmpty) {
      await CartManager.instance.loadCatalogFromServer();
    }
    if (!mounted) return;
    final catalog = CartManager.instance.catalog;
    final Map<String, int> addedQty = {};
    String search = '';
    String selectedService = 'ALL';
    bool submitting = false;

    final services = <String>{
      'ALL',
      ...catalog.map((c) => c.serviceCode),
    }.toList();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = catalog.where((item) {
              if (selectedService != 'ALL' &&
                  item.serviceCode != selectedService) {
                return false;
              }
              if (search.trim().isNotEmpty) {
                final q = search.trim().toLowerCase();
                return item.name.toLowerCase().contains(q) ||
                    item.category.title.toLowerCase().contains(q);
              }
              return true;
            }).toList();

            final totalAdded = addedQty.values.fold<int>(0, (s, q) => s + q);

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add More Clothes',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Existing items stay locked • Add extra items only',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      onChanged: (v) => setSheetState(() => search = v),
                      decoration: InputDecoration(
                        hintText: 'Search garments (e.g. Shirt, Jeans)...',
                        prefixIcon: const Icon(Icons.search, size: 19),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: services.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final code = services[idx];
                        final label = code == 'ALL'
                            ? 'All'
                            : (CartManager.instance.serviceByCode(code)?.name ??
                                  code);
                        final selected = selectedService == code;
                        return ChoiceChip(
                          label: Text(label),
                          selected: selected,
                          onSelected: (_) =>
                              setSheetState(() => selectedService = code),
                          selectedColor: AppColors.primary,
                          labelStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : AppColors.textPrimary,
                          ),
                          backgroundColor: const Color(0xFFF1F5F9),
                          side: BorderSide.none,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      itemBuilder: (_, idx) {
                        final item = filtered[idx];
                        final qty = addedQty[item.id] ?? 0;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.isWeightBased
                                          ? '${item.category.title} • ${item.approxWeightLabel}'
                                          : '${item.category.title} • ₹${item.price}/${item.unit}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        color: const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: qty > 0
                                        ? AppColors.primary
                                        : const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      onTap: qty > 0
                                          ? () => setSheetState(() {
                                              if (qty <= 1) {
                                                addedQty.remove(item.id);
                                              } else {
                                                addedQty[item.id] = qty - 1;
                                              }
                                            })
                                          : null,
                                      child: SizedBox(
                                        width: 30,
                                        height: 32,
                                        child: Icon(
                                          Icons.remove,
                                          size: 15,
                                          color: qty > 0
                                              ? AppColors.primary
                                              : const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Text(
                                        '$qty',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () => setSheetState(() {
                                        addedQty[item.id] = qty + 1;
                                      }),
                                      child: const SizedBox(
                                        width: 30,
                                        height: 32,
                                        child: Icon(
                                          Icons.add,
                                          size: 15,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: totalAdded == 0 || submitting
                              ? null
                              : () async {
                                  setSheetState(() => submitting = true);
                                  try {
                                    final payload = addedQty.entries
                                        .where((e) => e.value > 0)
                                        .map(
                                          (e) => {
                                            'code': e.key,
                                            'quantity': e.value,
                                          },
                                        )
                                        .toList();
                                    await CustomerApiService.instance
                                        .addOrderItems(
                                          orderId: widget.rawOrderId!,
                                          items: payload,
                                        );
                                    if (sheetCtx.mounted) {
                                      Navigator.pop(sheetCtx);
                                    }
                                    if (!mounted) return;
                                    await _fetchLiveOrder();
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Added $totalAdded extra item(s) to your order!',
                                        ),
                                        backgroundColor: const Color(
                                          0xFF10B981,
                                        ),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  } catch (e) {
                                    setSheetState(() => submitting = false);
                                    if (!mounted) return;
                                    final msg = e
                                        .toString()
                                        .replaceAll('Exception: ', '')
                                        .trim();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          msg.isNotEmpty
                                              ? msg
                                              : 'Could not add items.',
                                        ),
                                        backgroundColor: Colors.redAccent,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: submitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  totalAdded > 0
                                      ? 'Add $totalAdded Item${totalAdded == 1 ? '' : 's'} to Order'
                                      : 'Select Items to Add',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildBillRow({
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
