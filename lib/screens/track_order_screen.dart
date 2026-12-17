import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/customer_api_service.dart';
import '../theme/app_theme.dart';
import 'home_screen.dart';

class TrackOrderScreen extends StatefulWidget {
  final String orderId;
  final String? rawOrderId;
  final String estimatedDelivery;

  const TrackOrderScreen({
    super.key,
    this.orderId = '#YD-892740',
    this.rawOrderId,
    this.estimatedDelivery = 'Tomorrow • By 6:00 PM',
  });

  @override
  State<TrackOrderScreen> createState() => _TrackOrderScreenState();
}

class _TrackOrderScreenState extends State<TrackOrderScreen> {
  bool _isLoading = true;
  String _eta = '';
  String _statusLabel = 'Order Placed';
  List<Map<String, dynamic>> _steps = [];
  Map<String, dynamic>? _rider;
  String? _pickupOtp;
  String? _pickupOtpBlockedReason;
  String? _deliveryOtp;
  String? _deliveryOtpBlockedReason;
  String _paymentMethod = 'COD';
  String _paymentStatus = 'PENDING';
  double? _actualWeightKg;
  double? _estimatedWeightKg;
  double _exactTotal = 0;
  double? _estimatedTotal;
  String? _weightConfirmedAt;
  List<String> _pickupPhotos = [];
  bool _isPayingOnline = false;
  String _statusCode = 'PENDING_PICKUP';
  Timer? _pollTimer;

  String get cleanOrderId {
    final clean = widget.orderId
        .replaceAll('YD-YD-', 'YD-')
        .replaceAll('#YD-YD-', '#YD-')
        .trim();
    if (clean.startsWith('#')) return clean;
    return '#$clean';
  }

  String _formatEtaString(String etaRaw) {
    if (etaRaw.trim().isEmpty) return 'Tomorrow • By 6:00 PM';
    if (etaRaw.contains('T') || RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(etaRaw)) {
      try {
        final target = DateTime.parse(etaRaw).toLocal();
        final now = DateTime.now();
        final diffDays = target.difference(DateTime(now.year, now.month, now.day)).inDays;
        final months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
        if (diffDays <= 1) {
          return 'Tomorrow • By 6:00 PM';
        } else if (diffDays == 2) {
          return 'In 2 Days • By 6:00 PM';
        } else {
          final weekdays = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
          return '${weekdays[target.weekday - 1]}, ${target.day} ${months[target.month - 1]} • By 6:00 PM';
        }
      } catch (_) {}
    }
    return etaRaw.replaceAll('\n', ' • ');
  }

  @override
  void initState() {
    super.initState();
    _eta = _formatEtaString(widget.estimatedDelivery);
    _fetchTracking();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) {
        _fetchTracking();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchTracking() async {
    final queryId = widget.rawOrderId ?? widget.orderId.replaceAll('#', '');
    try {
      final res = await CustomerApiService.instance.trackOrder(queryId);
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (res['status'] != null) {
            _statusCode = res['status'].toString().toUpperCase();
          }
          if (res['deliveryEta'] != null && res['deliveryEta'].toString().isNotEmpty) {
            _eta = _formatEtaString(res['deliveryEta'].toString());
          }
          if (res['statusLabel'] != null) {
            _statusLabel = res['statusLabel'].toString();
          }
          if (res['tracking'] is List) {
            _steps = List<Map<String, dynamic>>.from(res['tracking']);
          }
          if (res['rider'] is Map<String, dynamic>) {
            _rider = res['rider'];
          }
          if (res['otps'] is Map<String, dynamic>) {
            _pickupOtp = res['otps']['pickup']?.toString();
            _deliveryOtp = res['otps']['delivery']?.toString();
          }
          _pickupOtpBlockedReason = res['pickupOtpBlockedReason']?.toString();
          _deliveryOtpBlockedReason = res['deliveryOtpBlockedReason']?.toString();
          _paymentMethod = (res['paymentMethod'] ?? 'COD').toString().toUpperCase();
          _paymentStatus = (res['paymentStatus'] ?? 'PENDING').toString().toUpperCase();
          _actualWeightKg = (res['actualWeightKg'] as num?)?.toDouble();
          _estimatedWeightKg = (res['estimatedWeightKg'] as num?)?.toDouble();
          _estimatedTotal = (res['estimatedTotal'] as num?)?.toDouble();
          _weightConfirmedAt = res['weightConfirmedAt']?.toString();
          if (res['pricing'] is Map) {
            _exactTotal = ((res['pricing']['total']) as num?)?.toDouble() ?? _exactTotal;
          }
          if (res['pickupPhotos'] is List) {
            _pickupPhotos = (res['pickupPhotos'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _payOnlineNow() async {
    if (_isPayingOnline) return;
    setState(() => _isPayingOnline = true);
    try {
      final queryId = widget.rawOrderId ?? widget.orderId.replaceAll('#', '');
      await CustomerApiService.instance.confirmOnlinePayment(
        orderId: queryId,
        method: 'UPI',
      );
      await _fetchTracking();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Payment confirmed! Your pickup OTP is now unlocked.'),
            backgroundColor: Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Payment failed: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isPayingOnline = false);
    }
  }

  void _onBack(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => const HomeScreen(initialTab: 1),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: GestureDetector(
            onTap: () => _onBack(context),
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Track Order',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            Text(
              cleanOrderId,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: () {
              setState(() => _isLoading = true);
              _fetchTracking();
            },
          ),
        ],
        centerTitle: false,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _fetchTracking,
              child: Stack(
                children: [
                  SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 140),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Estimated Delivery Banner
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          decoration: const BoxDecoration(
                            color: Color(0xFF2E4CEE),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                                child: const Icon(
                                  Icons.access_time_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'ESTIMATED DELIVERY • $_statusLabel',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFFE2C07D),
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _eta,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // OTP Verification Badge (dynamically switches between Pickup and Delivery OTPs)
                        () {
                          final bool isPickupPhase = _statusCode == 'PENDING_PICKUP' || _statusCode == 'ASSIGNED';
                          final bool isDeliveryPhase = _statusCode == 'READY' || _statusCode == 'OUT_FOR_DELIVERY';
                          final String? activeOtp = isPickupPhase
                              ? _pickupOtp
                              : (isDeliveryPhase ? _deliveryOtp : null);
                          final String otpTitle = isPickupPhase ? 'Doorstep Pickup OTP' : 'Doorstep Delivery OTP';
                          final String otpSub = isPickupPhase
                              ? 'Share this code with your pickup rider at doorstep'
                              : 'Share this code with your delivery rider at handoff';

                          if (activeOtp == null || activeOtp.isEmpty) {
                            if (isPickupPhase && _paymentMethod != 'COD' && _paymentStatus != 'PAID') {
                              final bool weightReady = _weightConfirmedAt != null && _weightConfirmedAt!.isNotEmpty;
                              return Container(
                                margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: weightReady ? const Color(0xFFEFF6FF) : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: weightReady ? const Color(0xFF93C5FD) : const Color(0xFFFDE68A),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          weightReady ? Icons.payment_rounded : Icons.lock_clock_rounded,
                                          color: weightReady ? AppColors.primary : const Color(0xFFD97706),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                weightReady
                                                    ? 'Exact Bill Confirmed: ₹${_exactTotal.toStringAsFixed(0)}'
                                                    : 'Pickup OTP Waiting for Verification',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: weightReady ? AppColors.primary : const Color(0xFF92400E),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                _pickupOtpBlockedReason ??
                                                    'Pay online after rider verifies weight & clothes photos to unlock Pickup OTP.',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: const Color(0xFF475569),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (weightReady) ...[
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 44,
                                        child: ElevatedButton(
                                          onPressed: _isPayingOnline ? null : _payOnlineNow,
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.primary,
                                            foregroundColor: Colors.white,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                          child: _isPayingOnline
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                                )
                                              : Text(
                                                  'Pay ₹${_exactTotal.toStringAsFixed(0)} Now & Unlock Pickup OTP',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            }
                            if (isDeliveryPhase &&
                                _deliveryOtpBlockedReason != null &&
                                _deliveryOtpBlockedReason!.isNotEmpty) {
                              return Container(
                                margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.lock_outline_rounded, color: Color(0xFFD97706)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            otpTitle,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: const Color(0xFF92400E),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _deliveryOtpBlockedReason!,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                              color: const Color(0xFFB45309),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            return const SizedBox.shrink();
                          }

                          return Container(
                            margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFBBF7D0)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.shield_outlined, color: Color(0xFF16A34A)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        otpTitle,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF166534),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        otpSub,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF14532D),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFF16A34A)),
                                  ),
                                  child: Text(
                                    activeOtp,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: const Color(0xFF16A34A),
                                      letterSpacing: 2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }(),

                        // Verified Weight, Exact Price & Doorstep Clothes Photos
                        if (_pickupPhotos.isNotEmpty || _actualWeightKg != null)
                          Container(
                            margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Clothes Verification',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    if (_exactTotal > 0)
                                      Text(
                                        _weightConfirmedAt != null
                                            ? 'Exact Bill: ₹${_exactTotal.toStringAsFixed(0)}'
                                            : 'Est. ₹${(_estimatedTotal ?? _exactTotal).toStringAsFixed(0)}',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                  ],
                                ),
                                if (_actualWeightKg != null || _estimatedWeightKg != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    _actualWeightKg != null
                                        ? 'Confirmed Weight: $_actualWeightKg kg'
                                        : 'Estimated Weight: $_estimatedWeightKg kg',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF475569),
                                    ),
                                  ),
                                ],
                                if (_pickupPhotos.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    height: 68,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: _pickupPhotos.length,
                                      separatorBuilder: (ctx, i) => const SizedBox(width: 8),
                                      itemBuilder: (ctx, i) {
                                        final url = _pickupPhotos[i];
                                        return GestureDetector(
                                          onTap: () => showDialog(
                                            context: context,
                                            builder: (_) => Dialog(
                                              backgroundColor: Colors.black,
                                              insetPadding: const EdgeInsets.all(12),
                                              child: Stack(
                                                children: [
                                                  InteractiveViewer(
                                                    minScale: 0.8,
                                                    maxScale: 4.0,
                                                    child: Center(
                                                      child: Image.network(url, fit: BoxFit.contain),
                                                    ),
                                                  ),
                                                  Positioned(
                                                    top: 8,
                                                    right: 8,
                                                    child: IconButton(
                                                      icon: const Icon(Icons.close, color: Colors.white),
                                                      onPressed: () => Navigator.of(context).pop(),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(10),
                                            child: Image.network(
                                              url,
                                              width: 68,
                                              height: 68,
                                              fit: BoxFit.cover,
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

                        const SizedBox(height: 24),

                        // Vertical Order Progress Stepper
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            children: _steps.isNotEmpty
                                ? List.generate(_steps.length, (index) {
                                    final step = _steps[index];
                                    final state = step['state']?.toString() ?? 'pending';
                                    final status = state == 'done'
                                        ? _StepStatus.completed
                                        : state == 'current'
                                            ? _StepStatus.inProgress
                                            : _StepStatus.pending;

                                    return _buildStep(
                                      title: step['title']?.toString() ?? '',
                                      subtitle: step['subtitle']?.toString() ?? '',
                                      status: status,
                                      isFirst: index == 0,
                                      isLast: index == _steps.length - 1,
                                    );
                                  })
                                : [
                                    _buildStep(
                                      title: 'Order Placed',
                                      subtitle: "We've received your request",
                                      status: _StepStatus.completed,
                                      isFirst: true,
                                    ),
                                    _buildStep(
                                      title: 'Pickup Scheduled',
                                      subtitle: 'Slot confirmed',
                                      status: _StepStatus.inProgress,
                                    ),
                                    _buildStep(
                                      title: 'Rider On Way',
                                      subtitle: 'Rider heading to your address',
                                      status: _StepStatus.pending,
                                    ),
                                    _buildStep(
                                      title: 'Clothes Picked Up',
                                      subtitle: 'Pending pickup verification',
                                      status: _StepStatus.pending,
                                    ),
                                    _buildStep(
                                      title: 'Washing In Progress',
                                      subtitle: 'Processing at premium facility',
                                      status: _StepStatus.pending,
                                    ),
                                    _buildStep(
                                      title: 'Quality Check',
                                      subtitle: 'Inspecting fabric standard',
                                      status: _StepStatus.pending,
                                    ),
                                    _buildStep(
                                      title: 'Out For Delivery',
                                      subtitle: 'Fresh clothes on their way back',
                                      status: _StepStatus.pending,
                                    ),
                                    _buildStep(
                                      title: 'Delivered',
                                      subtitle: 'Doorstep delivery completed',
                                      status: _StepStatus.pending,
                                      isLast: true,
                                    ),
                                  ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Bottom Floating Rider Contact Card
                  Positioned(
                    bottom: 20,
                    left: 20,
                    right: 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5FD),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.delivery_dining_rounded,
                              color: AppColors.primary,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _rider?['name']?.toString() ?? 'Yes Dhobi Rider',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _rider?['phone'] != null
                                      ? 'Assigned Delivery Partner (${_rider!['phone']})'
                                      : 'Dedicated Delivery Partner',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Call Action
                          GestureDetector(
                            onTap: () {
                              final phone = _rider?['phone']?.toString() ?? '1800-YES-DHOBI';
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Contacting rider: $phone'),
                                  backgroundColor: AppColors.primary,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: const BoxDecoration(
                                color: Color(0xFFEEF2FF),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.call_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildStep({
    required String title,
    required String subtitle,
    required _StepStatus status,
    bool isFirst = false,
    bool isLast = false,
  }) {
    Color nodeColor;
    Color lineColor;
    Widget nodeChild;
    Color titleColor = AppColors.textPrimary;

    switch (status) {
      case _StepStatus.completed:
        nodeColor = const Color(0xFF10B981);
        lineColor = const Color(0xFF10B981);
        nodeChild = const Icon(Icons.check, color: Colors.white, size: 14);
        break;
      case _StepStatus.inProgress:
        nodeColor = const Color(0xFF2E4CEE);
        lineColor = const Color(0xFFE2E8F0);
        nodeChild = const SizedBox();
        titleColor = const Color(0xFF2E4CEE);
        break;
      case _StepStatus.pending:
        nodeColor = const Color(0xFFE2E8F0);
        lineColor = const Color(0xFFE2E8F0);
        nodeChild = const SizedBox();
        titleColor = const Color(0xFF475569);
        break;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: status == _StepStatus.pending ? Colors.white : nodeColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: nodeColor,
                  width: status == _StepStatus.pending ? 2 : 0,
                ),
              ),
              child: Center(child: nodeChild),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 40,
                color: lineColor,
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

enum _StepStatus { completed, inProgress, pending }
