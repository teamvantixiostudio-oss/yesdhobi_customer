import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/api_client.dart';
import '../services/customer_api_service.dart';
import '../state/cart_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/custom_button.dart';
import '../widgets/laundry_item_icon.dart';
import 'login_screen.dart';
import 'manage_addresses_screen.dart';
import 'order_success_screen.dart';
import 'select_items_screen.dart';

class SchedulePickupScreen extends StatefulWidget {
  const SchedulePickupScreen({super.key});

  @override
  State<SchedulePickupScreen> createState() => _SchedulePickupScreenState();
}

class _SchedulePickupScreenState extends State<SchedulePickupScreen> {
  final CartManager _cartManager = CartManager.instance;
  final TextEditingController _instructionsController = TextEditingController();
  final TextEditingController _couponController = TextEditingController();

  List<Map<String, dynamic>> _savedAddresses = [];
  bool _isLoadingAddresses = true;
  bool _isSubmitting = false;
  bool _payNowDismissedManually = false;
  String? _couponErrorText;
  bool _validatingCoupon = false;

  // Instant Doorstep Pickup (10 Mins)
  final int _selectedTimingMode = 0;

  // 0: Pay Online (UPI / Card / Netbanking), 1: Pay on Delivery (COD)
  int _selectedPaymentMethod = 0;

  final List<String> _quickInstructions = [
    '🔔 Ring doorbell',
    '📞 Call on arrival',
    '🚪 Don’t ring bell',
  ];

  @override
  void initState() {
    super.initState();
    _instructionsController.text = _cartManager.pickupInstructions;
    _cartManager.syncPayNowCoupon(isPayOnline: _selectedPaymentMethod == 0);
    _cartManager.addListener(_onCartChanged);
    _fetchAddresses();
  }

  @override
  void dispose() {
    _cartManager.removeListener(_onCartChanged);
    _instructionsController.dispose();
    _couponController.dispose();
    super.dispose();
  }

  void _onCartChanged() {
    _cartManager.syncPayNowCoupon(
      isPayOnline: _selectedPaymentMethod == 0,
      allowAutoApply: !_payNowDismissedManually,
    );
    if (mounted) setState(() {});
  }

  Future<void> _fetchAddresses() async {
    try {
      final list = await CustomerApiService.instance.getAddresses();
      if (mounted) {
        setState(() {
          _savedAddresses = list;
          _isLoadingAddresses = false;

          // If no address selected in cart yet, select the default or first one
          if (_cartManager.selectedAddressId == null && list.isNotEmpty) {
            final def = list.firstWhere(
              (a) => a['isDefault'] == true,
              orElse: () => list.first,
            );
            final full = [
              def['line1'],
              def['line2'],
              def['city'],
              def['pincode'],
            ].where((s) => s != null && s.toString().isNotEmpty).join(', ');
            final lat = (def['lat'] as num?)?.toDouble();
            final lng = (def['lng'] as num?)?.toDouble();
            _cartManager.setPickupAddress(
              full,
              addressId: def['id'].toString(),
              lat: lat,
              lng: lng,
            );
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingAddresses = false);
    }
  }

  Future<void> _onConfirmAndRequestPickup() async {
    // 1. Ensure user is authenticated
    if (!ApiClient.instance.isAuthenticated) {
      final loggedIn = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
      if (loggedIn != true && !ApiClient.instance.isAuthenticated) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please log in to confirm your pickup request'),
              backgroundColor: AppColors.primary,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      _fetchAddresses();
    }

    setState(() => _isSubmitting = true);

    try {
      // 2. Prepare items payload (never place an order with an empty cart)
      final itemsPayload = _cartManager.selectedItems
          .map((item) => {'code': item.id, 'quantity': item.quantity})
          .toList();
      if (itemsPayload.isEmpty) {
        if (mounted) {
          setState(() => _isSubmitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Your cart is empty. Please add at least one item before placing an order.',
              ),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      // 3. Resolve address (never fall back to a hardcoded Bangalore address)
      String addressId = _cartManager.selectedAddressId ?? '';
      if (addressId.isEmpty) {
        final addresses = await CustomerApiService.instance.getAddresses();
        if (addresses.isNotEmpty) {
          addressId = addresses[0]['id'].toString();
        } else if (_cartManager.pickupAddress.trim().isNotEmpty) {
          final newAddr = await CustomerApiService.instance.createAddress(
            label: 'Home',
            line1: _cartManager.pickupAddress.trim(),
            lat: _cartManager.pickupLat,
            lng: _cartManager.pickupLng,
            isDefault: true,
          );
          addressId = newAddr['id'].toString();
        } else {
          if (mounted) {
            setState(() => _isSubmitting = false);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Please select a pickup address before placing your order.',
                ),
                backgroundColor: Colors.redAccent,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
      }

      final now = DateTime.now();
      final todayIso =
          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
      final slotLabel = _selectedTimingMode == 0
          ? 'Instant (10 Mins)'
          : 'Evening (5:00 PM - 7:00 PM)';

      _cartManager.setPickupDate('Instant Pickup');
      _cartManager.setPickupSlot(slotLabel);
      _cartManager.setPickupInstructions(_instructionsController.text.trim());

      // 4. Place live order via AWS backend (immediately triggers startRiderDispatch)
      final orderRes = await CustomerApiService.instance.placeOrder(
        items: itemsPayload,
        addressId: addressId,
        pickupDate: todayIso,
        pickupSlot: slotLabel,
        paymentMethod: _selectedPaymentMethod == 0 ? 'UPI' : 'COD',
        promoCode: _cartManager.couponApplied ? _cartManager.couponCode : null,
        notes: _instructionsController.text.trim().isNotEmpty
            ? _instructionsController.text.trim()
            : null,
      );

      final rawId = orderRes['id']?.toString() ?? '';
      if (_selectedPaymentMethod == 0 && rawId.isNotEmpty) {
        await CustomerApiService.instance.confirmOnlinePayment(
          orderId: rawId,
          method: 'UPI',
        );
      }
      final rawNumber =
          orderRes['orderNumber']?.toString() ??
          orderRes['displayId']?.toString() ??
          '100001';
      final cleanNumber = rawNumber
          .replaceAll('#', '')
          .replaceAll('YD-', '')
          .replaceAll('YD', '')
          .replaceAll('-', '')
          .trim();
      final displayId = cleanNumber.isNotEmpty
          ? '#YD-$cleanNumber'
          : '#YD-$rawId';
      final eta = orderRes['deliveryEta']?.toString() ?? '';

      _cartManager.clearCart();

      if (mounted) {
        setState(() => _isSubmitting = false);
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => OrderSuccessScreen(
              orderId: displayId,
              rawOrderId: rawId,
              estimatedDelivery: eta,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        final errText = e.toString().replaceAll('Exception: ', '');
        final isAuthError = errText.toLowerCase().contains('token') ||
            errText.toLowerCase().contains('unauthorized') ||
            errText.contains('401');
        if (isAuthError) {
          await ApiClient.instance.clearAuth();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Session expired. Please log in again to place your order.'),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Booking failed: $errText'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showAddressPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Select Pickup Address',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_isLoadingAddresses)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    ),
                  )
                else if (_savedAddresses.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'No saved addresses found',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _savedAddresses.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      itemBuilder: (context, index) {
                        final a = _savedAddresses[index];
                        final full =
                            [a['line1'], a['line2'], a['city'], a['pincode']]
                                .where(
                                  (s) => s != null && s.toString().isNotEmpty,
                                )
                                .join(', ');
                        final label = a['label']?.toString() ?? 'Address';
                        final isSel =
                            _cartManager.selectedAddressId ==
                            a['id']?.toString();

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                          leading: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFFEFF6FF)
                                  : const Color(0xFFF8FAFC),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              label.toLowerCase() == 'home'
                                  ? Icons.home_rounded
                                  : label.toLowerCase() == 'work'
                                  ? Icons.work_rounded
                                  : Icons.location_on_rounded,
                              color: isSel
                                  ? AppColors.primary
                                  : const Color(0xFF64748B),
                              size: 20,
                            ),
                          ),
                          title: Text(
                            label,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            full,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          trailing: isSel
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.primary,
                                  size: 22,
                                )
                              : null,
                          onTap: () {
                            final lat = (a['lat'] as num?)?.toDouble();
                            final lng = (a['lng'] as num?)?.toDouble();
                            _cartManager.setPickupAddress(
                              full,
                              addressId: a['id']?.toString(),
                              lat: lat,
                              lng: lng,
                            );
                            Navigator.pop(ctx);
                            setState(() {});
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(
                        color: AppColors.primary,
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(
                      'Add New Address',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ManageAddressesScreen(),
                        ),
                      );
                      _fetchAddresses();
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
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
          'Instant Pickup',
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
            // 1. Live Instant Arrival Hero Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'RIDERS ACTIVE NEARBY',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAB308),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '⚡ 10 MINS',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Instant Doorstep Pickup',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Confirming booking immediately alerts the nearest rider. Your clothes will be weighed and verified right at your doorstep.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.88),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _buildFeaturePill(
                              Icons.flash_on_rounded,
                              'Instant Alert',
                            ),
                          ),
                        ),
                        Container(width: 1, height: 18, color: Colors.white24),
                        Expanded(
                          flex: 14,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: _buildFeaturePill(
                              Icons.scale_outlined,
                              'Doorstep Weighing',
                            ),
                          ),
                        ),
                        Container(width: 1, height: 18, color: Colors.white24),
                        Expanded(
                          flex: 10,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _buildFeaturePill(
                              Icons.security_rounded,
                              '4-Digit OTP',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // 2. Pickup Timing (Instant Pickup only)
            Text(
              'Pickup Timing',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primary, width: 1.8),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Instant Pickup',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'FASTEST',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF10B981),
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '10 Mins arrival • Nearest rider assigned immediately',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 22,
                    height: 22,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check,
                      color: Colors.white,
                      size: 14,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // 3. Pickup Address Section
            Text(
              'Pickup Location',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.02),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Home Address',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            GestureDetector(
                              onTap: _showAddressPicker,
                              child: Text(
                                'EDIT',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _cartManager.pickupAddress.isNotEmpty
                              ? _cartManager.pickupAddress
                              : 'Select or add your pickup address',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: const Color(0xFF64748B),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 4. Pickup Instructions (Optional)
            Text(
              'Pickup Instructions (Optional)',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),

            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickInstructions.map((chip) {
                final isSelected = _instructionsController.text.contains(chip);
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      if (_instructionsController.text.isEmpty) {
                        _instructionsController.text = chip;
                      } else if (!_instructionsController.text.contains(chip)) {
                        _instructionsController.text =
                            '${_instructionsController.text}, $chip';
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFEFF6FF)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Text(
                      chip,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isSelected
                            ? AppColors.primary
                            : const Color(0xFF334155),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 8),

            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
              ),
              child: TextField(
                controller: _instructionsController,
                minLines: 1,
                maxLines: 2,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'e.g. Ring doorbell, gate code, tower number...',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: const Color(0xFF94A3B8),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: InputBorder.none,
                ),
              ),
            ),

            const SizedBox(height: 24),

            // 5. Select Payment Mode
            Text(
              'Select Payment Mode',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),

            _buildPaymentModeCard(
              index: 0,
              icon: Icons.account_balance_wallet_rounded,
              title: 'Pay Online',
              subtitle: 'UPI / Cards / Netbanking / Wallets',
              badge: 'RECOMMENDED',
            ),
            const SizedBox(height: 10),
            _buildPaymentModeCard(
              index: 1,
              icon: Icons.payments_outlined,
              title: 'Pay on Delivery',
              subtitle: 'Pay via Cash or UPI at your doorstep',
            ),

            const SizedBox(height: 20),

            // 6. Standard Turnaround Guarantee
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_shipping_outlined,
                    color: Color(0xFF059669),
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Standard delivery within 24–48 hours after wash & steam iron',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 6b. Apply Coupon Box
            _buildApplyCouponBox(),

            const SizedBox(height: 20),

            // 7. Order & Bill Summary Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Bill Summary',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${_cartManager.totalItemCount} Items Added',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  // Free delivery progress banner (matches live deliveryFee & tiers)
                  if (_cartManager.subtotal > 0 &&
                      _cartManager.deliveryFee > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.local_shipping_outlined,
                            color: Color(0xFFEA580C),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final currentFee = _cartManager.deliveryFee;
                                final subtotal = _cartManager.subtotal;
                                final betterTiers = CartManager.deliveryFeeTiers
                                    .where((t) =>
                                        t.minOrder.ceil() > subtotal &&
                                        t.fee.round() < currentFee)
                                    .toList()
                                  ..sort((a, b) => a.minOrder.compareTo(b.minOrder));
                                final String bannerText;
                                if (betterTiers.isNotEmpty) {
                                  final nextTier = betterTiers.first;
                                  final remaining =
                                      (nextTier.minOrder.ceil() - subtotal).clamp(1, 999999);
                                  final nextFee = nextTier.fee.round();
                                  if (nextFee <= 0) {
                                    bannerText = 'Add ₹$remaining more for FREE Delivery!';
                                  } else {
                                    final savings = currentFee - nextFee;
                                    bannerText =
                                        'Add ₹$remaining more to get ₹$savings OFF on delivery!';
                                  }
                                } else {
                                  final remaining =
                                      (CartManager.fullFreeDeliveryThreshold - subtotal)
                                          .clamp(1, CartManager.fullFreeDeliveryThreshold);
                                  bannerText = 'Add ₹$remaining more for FREE Delivery!';
                                }
                                return Text(
                                  bannerText,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFC2410C),
                                  ),
                                );
                              },
                            ),
                          ),
                          InkWell(
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const SelectItemsScreen(),
                                ),
                              );
                              setState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Text(
                                '+ ADD',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: const Color(0xFFEA580C),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_cartManager.subtotal > 0 &&
                      _cartManager.deliveryFee == 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF059669),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '🎉 You\'ve unlocked FREE Delivery on this order!',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF047857),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_cartManager.selectedItems.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    ..._cartManager.selectedItems.map((item) {
                      final isKg = item.isWeightBased;
                      final itemTotal = item.price * item.quantity;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            LaundryItemIcon(
                              iconKey: item.iconKey,
                              size: 36,
                              backgroundColor: const Color(0xFFF1F5F9),
                            ),
                            const SizedBox(width: 10),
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
                                  Text(
                                    isKg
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
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                // Stepper [-] [qty] [+]
                                Container(
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InkWell(
                                        onTap: () =>
                                            _cartManager.decrementItem(item.id),
                                        borderRadius:
                                            const BorderRadius.horizontal(
                                              left: Radius.circular(7),
                                            ),
                                        child: Container(
                                          width: 28,
                                          height: 30,
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.remove,
                                            size: 14,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        constraints: const BoxConstraints(
                                          minWidth: 24,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '${item.quantity}',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () =>
                                            _cartManager.incrementItem(item.id),
                                        borderRadius:
                                            const BorderRadius.horizontal(
                                              right: Radius.circular(7),
                                            ),
                                        child: Container(
                                          width: 28,
                                          height: 30,
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.add,
                                            size: 14,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isKg
                                      ? '₹${_cartManager.rateForCategory(item.serviceCode)}/kg'
                                      : '₹$itemTotal',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: isKg ? 11 : 12.5,
                                    fontWeight: isKg
                                        ? FontWeight.w600
                                        : FontWeight.w700,
                                    color: isKg
                                        ? const Color(0xFF0369A1)
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                    if (_cartManager.hasWashWeightItems) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F9FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFBAE6FD)),
                        ),
                        child: Column(
                          children: _cartManager.selectedCategoryWeights.entries
                              .map((entry) {
                                final svcName =
                                    _cartManager
                                        .serviceByCode(entry.key)
                                        ?.name ??
                                    entry.key;
                                final rate = _cartManager.rateForCategory(
                                  entry.key,
                                );
                                final kgSubtotal = _cartManager
                                    .subtotalForCategory(entry.key);
                                final kgText = entry.value.toStringAsFixed(1);
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '$svcName (~$kgText kg × ₹$rate/kg)',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF0369A1),
                                        ),
                                      ),
                                      Text(
                                        '₹$kgSubtotal',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF0C4A6E),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              })
                              .toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    // "Forgot something? + Add More Items" redirect button
                    InkWell(
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SelectItemsScreen(),
                          ),
                        );
                        setState(() {});
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Forgot something? ',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            Text(
                              '+ Add More Items',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.shopping_basket_outlined,
                            color: Color(0xFF94A3B8),
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'No clothes added yet',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Add clothes or get them weighed at doorstep',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const SelectItemsScreen(),
                                ),
                              );
                              setState(() {});
                            },
                            child: Text(
                              '+ Add Items',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(color: Color(0xFFF1F5F9), height: 24),
                  _buildSummaryRow(
                    'Items Subtotal',
                    '₹${_cartManager.subtotal}',
                  ),
                  const SizedBox(height: 8),
                  _buildSummaryRow(
                    'Instant Delivery Partner Fee',
                    _cartManager.deliveryFee == 0
                        ? 'FREE'
                        : '₹${_cartManager.deliveryFee}',
                    originalAmount:
                        (_cartManager.deliveryFee == 0 &&
                            _cartManager.subtotal >=
                                CartManager.freeDeliveryThreshold)
                        ? '₹${CartManager.standardDeliveryFee}'
                        : null,
                    amountColor: _cartManager.deliveryFee == 0
                        ? const Color(0xFF16A34A)
                        : AppColors.textPrimary,
                    isHighlight: true,
                  ),
                  if (_cartManager.couponApplied) ...[
                    const SizedBox(height: 8),
                    _buildSummaryRow(
                      'Coupon Discount (${_cartManager.couponCode})',
                      '-₹${_cartManager.formattedDiscountAmount}',
                      amountColor: const Color(0xFF0D9488),
                      isHighlight: true,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _buildSummaryRow(
                    'Taxes & Charges',
                    '${CartManager.taxPercent.round()}% GST',
                    amountColor: const Color(0xFF64748B),
                  ),
                  const Divider(color: Color(0xFFF1F5F9), height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Payable',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '₹${_cartManager.formattedGrandTotal}',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 8. Confirm Pickup Button
            CustomButton(
              text: _isSubmitting
                  ? 'Confirming Pick Up...'
                  : 'Confirm Pick Up (₹${_cartManager.formattedGrandTotal})',
              isLoading: _isSubmitting,
              onPressed: _isSubmitting ? () {} : _onConfirmAndRequestPickup,
            ),

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentModeCard({
    required int index,
    required IconData icon,
    required String title,
    required String subtitle,
    String? badge,
  }) {
    final bool isSelected = _selectedPaymentMethod == index;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedPaymentMethod = index;
          _couponErrorText = null;
          if (index == 0) {
            _payNowDismissedManually = false;
          }
        });
        _cartManager.syncPayNowCoupon(
          isPayOnline: index == 0,
          allowAutoApply: true,
        );
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
            width: isSelected ? 1.8 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: (isSelected ? AppColors.primary : Colors.black).withValues(
                alpha: 0.04,
              ),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary.withValues(alpha: 0.12)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: isSelected ? AppColors.primary : const Color(0xFF64748B),
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF16A34A),
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : Colors.transparent,
                shape: BoxShape.circle,
                border: isSelected
                    ? null
                    : Border.all(color: const Color(0xFFCBD5E1), width: 1.6),
              ),
              child: isSelected
                  ? const Icon(Icons.check, color: Colors.white, size: 14)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _applyCouponCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _couponErrorText = 'Please enter a coupon code.');
      return;
    }

    if (code == CartManager.payNowCouponCode) {
      if (_selectedPaymentMethod != 0) {
        setState(
          () =>
              _couponErrorText = 'PAYNOW10 is valid only on Pay Online orders.',
        );
        return;
      }
      if (_cartManager.subtotal < CartManager.payNowMinOrder) {
        setState(
          () => _couponErrorText =
              'Minimum order of ₹${CartManager.payNowMinOrder} required for PAYNOW10.',
        );
        return;
      }
      setState(() {
        _payNowDismissedManually = false;
        _couponErrorText = null;
      });
      _cartManager.applyCoupon(
        CartManager.payNowCouponCode,
        discountPercent: CartManager.payNowDiscountPercent,
      );
      _couponController.clear();
      return;
    }

    final itemsPayload = _cartManager.selectedItems
        .map((i) => {'code': i.id, 'quantity': i.quantity})
        .toList();
    if (itemsPayload.isEmpty) {
      setState(
        () => _couponErrorText = 'Add items to cart before applying a coupon.',
      );
      return;
    }

    setState(() {
      _validatingCoupon = true;
      _couponErrorText = null;
    });

    try {
      final res = await CustomerApiService.instance.validateCoupon(
        code: code,
        items: itemsPayload,
        categoryWeights: _cartManager.selectedCategoryWeights.isNotEmpty
            ? _cartManager.selectedCategoryWeights
            : null,
        isExpress: false,
        paymentMethod: _selectedPaymentMethod == 0 ? 'UPI' : 'COD',
      );
      if (!mounted) return;
      if (res['valid'] == true) {
        final resolvedCode = res['code']?.toString() ?? code;
        final discount = (res['discount'] as num?)?.toDouble() ?? 0;
        _cartManager.applyServerCoupon(
          code: resolvedCode,
          discountAmount: discount,
        );
        _couponController.clear();
        setState(() => _validatingCoupon = false);
      } else {
        setState(() {
          _validatingCoupon = false;
          _couponErrorText =
              res['message']?.toString() ??
              'Invalid or unavailable coupon code.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e
          .toString()
          .replaceFirst(RegExp(r'^ApiException\(\d+\):\s*'), '')
          .trim();
      setState(() {
        _validatingCoupon = false;
        _couponErrorText = msg.isNotEmpty
            ? msg
            : 'Invalid or unavailable coupon code.';
      });
    }
  }

  Widget _buildApplyCouponBox() {
    final bool isPayOnline = _selectedPaymentMethod == 0;
    final bool isEligible =
        isPayOnline && _cartManager.subtotal >= CartManager.payNowMinOrder;
    final bool isApplied = _cartManager.couponApplied;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isApplied ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.local_offer_outlined,
                color: AppColors.primary,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                'Apply Coupon',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: isApplied
                  ? const Color(0xFFF0FDF4)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isApplied
                    ? const Color(0xFFBBF7D0)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isApplied
                      ? Icons.check_circle_rounded
                      : Icons.confirmation_number_outlined,
                  color: isApplied
                      ? const Color(0xFF16A34A)
                      : AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isApplied
                            ? '${_cartManager.couponCode} Applied!'
                            : CartManager.payNowCouponCode,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: isApplied
                              ? const Color(0xFF15803D)
                              : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isApplied
                            ? (_cartManager.couponCode ==
                                      CartManager.payNowCouponCode
                                  ? 'Use this coupon to get up to 10% OFF'
                                  : 'Discount of ₹${_cartManager.formattedDiscountAmount} applied')
                            : 'Use this coupon to get up to 10% OFF',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isApplied
                              ? const Color(0xFF166534)
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isApplied)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _payNowDismissedManually = true;
                        _couponErrorText = null;
                      });
                      _cartManager.clearCoupon();
                    },
                    child: Text(
                      'REMOVE',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFDC2626),
                      ),
                    ),
                  )
                else if (isEligible)
                  GestureDetector(
                    onTap: () => _applyCouponCode(CartManager.payNowCouponCode),
                    child: Text(
                      'APPLY',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  )
                else
                  Text(
                    isPayOnline
                        ? 'Add ₹${CartManager.payNowMinOrder - _cartManager.subtotal}+'
                        : 'Pay Online',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
              ],
            ),
          ),
          if (!isApplied) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      controller: _couponController,
                      textCapitalization: TextCapitalization.characters,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter coupon code',
                        hintStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: const Color(0xFF94A3B8),
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: const BorderSide(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 38,
                  child: ElevatedButton(
                    onPressed: _validatingCoupon
                        ? null
                        : () => _applyCouponCode(_couponController.text),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(0, 38),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 0,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: _validatingCoupon
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'APPLY',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ],
            ),
            if (_couponErrorText != null) ...[
              const SizedBox(height: 6),
              Text(
                _couponErrorText!,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDC2626),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryRow(
    String label,
    String amount, {
    Color? amountColor,
    bool isHighlight = false,
    String? originalAmount,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (originalAmount != null) ...[
              Text(
                originalAmount,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF94A3B8),
                  decoration: TextDecoration.lineThrough,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              amount,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: amountColor ?? AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFeaturePill(IconData icon, String label) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: 13),
        const SizedBox(width: 4),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
