import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../state/cart_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/custom_button.dart';
import '../services/api_client.dart';
import '../services/customer_api_service.dart';
import 'order_success_screen.dart';
import 'login_screen.dart';

class OrderSummaryScreen extends StatefulWidget {
  final String? isoPickupDate;

  const OrderSummaryScreen({
    super.key,
    this.isoPickupDate,
  });

  @override
  State<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends State<OrderSummaryScreen> {
  final CartManager _cartManager = CartManager.instance;
  int _selectedPaymentMethod = 0; // 0: Pay Online (UPI / Card), 1: Cash on Delivery
  bool _isPlacingOrder = false;

  @override
  void initState() {
    super.initState();
    _cartManager.addListener(_onCartUpdated);
    _cartManager.loadCatalogFromServer(force: true);
  }

  @override
  void dispose() {
    _cartManager.removeListener(_onCartUpdated);
    super.dispose();
  }

  void _onCartUpdated() {
    if (mounted) setState(() {});
  }

  Future<void> _confirmAndPlaceOrder() async {
    if (_isPlacingOrder) return;
    final hasKgOrder = _cartManager.selectedCategoryWeights.isNotEmpty;
    bool agreed = false;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Widget bulletRow(String title, String body) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '→ ',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        height: 1.45,
                      ),
                    ),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: const Color(0xFF334155),
                            height: 1.45,
                          ),
                          children: [
                            TextSpan(
                              text: '$title ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            TextSpan(text: body),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Dialog(
              backgroundColor: const Color(0xFFF1F5F9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Before You Confirm',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hasKgOrder) ...[
                            bulletRow(
                              'Everyday Clothes Only (Per KG):',
                              'Shirts, T-shirts, jeans, pants, kurtas & daily wear.',
                            ),
                            bulletRow(
                              'Household Items Excluded:',
                              'Bedsheets, towels, blankets & curtains are billed per piece under Household.',
                            ),
                          ] else
                            bulletRow(
                              'Per-Piece Care:',
                              'Clothes are inspected and billed per piece according to selected service.',
                            ),
                          bulletRow(
                            'Doorstep Weight & Photo Check:',
                            'Your rider takes clothes photos & confirms exact weight at pickup to finalize the bill.',
                          ),
                          bulletRow(
                            'Payment & OTP:',
                            'Pay Online unlocks Pickup OTP; Pay on Delivery unlocks Delivery OTP after payment.',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () => setDialogState(() => agreed = !agreed),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: agreed,
                                activeColor: AppColors.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                onChanged: (val) =>
                                    setDialogState(() => agreed = val ?? false),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    color: const Color(0xFF334155),
                                    fontWeight: FontWeight.w500,
                                  ),
                                  children: const [
                                    TextSpan(text: 'I agree to the '),
                                    TextSpan(
                                      text: 'Terms & Conditions',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogCtx).pop(false),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: agreed
                              ? () => Navigator.of(dialogCtx).pop(true)
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            disabledBackgroundColor: const Color(0xFFCBD5E1),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'Confirm',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (confirmed == true && mounted) {
      await _onPlaceOrder();
    }
  }

  Future<void> _onPlaceOrder() async {
    setState(() => _isPlacingOrder = true);

    try {
      // 1. Ensure authenticated
      if (!ApiClient.instance.isAuthenticated) {
        setState(() => _isPlacingOrder = false);
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );
        if (!ApiClient.instance.isAuthenticated) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please log in to confirm your booking'),
                backgroundColor: AppColors.primary,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
        setState(() => _isPlacingOrder = true);
      }

      // 2. Resolve address
      String addressId = _cartManager.selectedAddressId ?? '';
      if (addressId.isEmpty) {
        final addresses = await CustomerApiService.instance.getAddresses();
        if (addresses.isNotEmpty) {
          addressId = addresses[0]['id'].toString();
        } else {
          final newAddr = await CustomerApiService.instance.createAddress(
            label: 'Home',
            line1: _cartManager.pickupAddress.isNotEmpty
                ? _cartManager.pickupAddress
                : 'Flat 204, Green Heights, Hi-Tech City',
            isDefault: true,
          );
          addressId = newAddr['id'].toString();
        }
      }

      // 3. Prepare items & categoryWeights payload
      final itemsPayload = _cartManager.selectedItems.map((item) => {
        'code': item.id,
        'quantity': item.quantity,
      }).toList();
      final categoryWeights = _cartManager.selectedCategoryWeights;

      final now = DateTime.now();
      final pickupDate = widget.isoPickupDate ??
          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

      // 4. Call live AWS backend (Pay Online settles after rider weighs & photos clothes)
      final orderRes = await CustomerApiService.instance.placeOrder(
        items: itemsPayload,
        categoryWeights: categoryWeights.isNotEmpty ? categoryWeights : null,
        addressId: addressId,
        pickupDate: pickupDate,
        pickupSlot: _cartManager.selectedSlot.isNotEmpty ? _cartManager.selectedSlot : '6-8 PM',
        paymentMethod: _selectedPaymentMethod == 0 ? 'UPI' : 'COD',
        promoCode: _cartManager.couponApplied ? _cartManager.couponCode : null,
        notes: _cartManager.pickupInstructions.isNotEmpty ? _cartManager.pickupInstructions : null,
      );

      final rawId = orderRes['id']?.toString() ?? '';
      final rawNumber = orderRes['orderNumber']?.toString() ?? orderRes['displayId']?.toString() ?? '100001';
      final cleanNumber = rawNumber
          .replaceAll('#', '')
          .replaceAll('YD-', '')
          .replaceAll('YD', '')
          .replaceAll('-', '')
          .trim();
      final displayId = cleanNumber.isNotEmpty ? '#YD-$cleanNumber' : '#YD-$rawId';
      final eta = orderRes['deliveryEta']?.toString() ?? '';

      _cartManager.clearCart();

      if (mounted) {
        setState(() => _isPlacingOrder = false);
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
        setState(() => _isPlacingOrder = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order failed: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedItems = _cartManager.selectedItems;

    return Scaffold(
      backgroundColor: Colors.white,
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
          'Order Summary',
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
            // Bill Details Card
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
                  Text(
                    'Bill Details',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Selected Items & Weight Categories Breakdown
                  if (selectedItems.isEmpty && _cartManager.selectedCategoryWeights.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No items in basket',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    )
                  else ...[
                    for (final entry in _cartManager.selectedCategoryWeights.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_cartManager.serviceByCode(entry.key)?.name ?? entry.key} (${entry.value.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')} kg / ${(entry.value * 1000).round()}g × ₹${_cartManager.rateForCategory(entry.key).round()}/kg)',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Estimated weight charge',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '₹${(entry.value * _cartManager.rateForCategory(entry.key)).round()} est.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ...selectedItems.map((item) {
                      final isKg = item.isWeightBased;
                      final itemTotal = item.price * item.quantity;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: RichText(
                                text: TextSpan(
                                  text: '${item.name} (${item.serviceName}) ',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textPrimary,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: 'x${item.quantity}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Text(
                              isKg ? item.approxWeightLabel : '₹$itemTotal',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: isKg ? 11.5 : 13.5,
                                fontWeight: isKg ? FontWeight.w600 : FontWeight.w700,
                                color: isKg ? const Color(0xFF64748B) : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],

                  const Divider(color: Color(0xFFF1F5F9), height: 24),

                  // Subtotal
                  _buildSummaryRow('Subtotal', '₹${_cartManager.subtotal}'),

                  const SizedBox(height: 8),

                  // Delivery Partner Fee
                  _buildSummaryRow(
                    'Delivery Partner Fee',
                    _cartManager.deliveryFee == 0 ? 'FREE' : '₹${_cartManager.deliveryFee}',
                    originalAmount: (_cartManager.deliveryFee == 0 && _cartManager.subtotal >= CartManager.freeDeliveryThreshold)
                        ? '₹${CartManager.standardDeliveryFee}'
                        : null,
                    amountColor: _cartManager.deliveryFee == 0 ? const Color(0xFF16A34A) : AppColors.textPrimary,
                    isHighlight: true,
                  ),

                  const SizedBox(height: 8),

                  // Promo Discount
                  if (_cartManager.couponApplied) ...[
                    _buildSummaryRow(
                      'Coupon Discount (${_cartManager.couponCode})',
                      '-₹${_cartManager.formattedDiscountAmount}',
                      amountColor: const Color(0xFF0D9488),
                      isHighlight: true,
                    ),
                    const SizedBox(height: 8),
                  ],
                  _buildSummaryRow(
                    'Taxes & Charges',
                    '${CartManager.taxPercent.round()}% GST',
                    amountColor: const Color(0xFF64748B),
                  ),

                  const Divider(color: Color(0xFFF1F5F9), height: 24),

                  // Grand Total
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _cartManager.hasWashWeightItems ? 'Estimated Total' : 'Grand Total',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '₹${_cartManager.formattedGrandTotal}',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Coupon Applied Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDCFCE7), width: 1.2),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.confirmation_number_outlined,
                          color: Color(0xFF16A34A),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _cartManager.couponApplied
                                ? '${_cartManager.couponCode} Applied!'
                                : 'Have a coupon code?',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF16A34A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () {
                      if (_cartManager.couponApplied) {
                        _cartManager.clearCoupon();
                      } else if (_selectedPaymentMethod != 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('PAYNOW10 is valid only on Pay Online orders.'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      } else if (_cartManager.subtotal < CartManager.payNowMinOrder) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Minimum order of ₹${CartManager.payNowMinOrder} required for PAYNOW10.'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      } else {
                        _cartManager.applyCoupon(
                          CartManager.payNowCouponCode,
                          discountPercent: CartManager.payNowDiscountPercent,
                        );
                      }
                    },
                    child: Text(
                      _cartManager.couponApplied ? 'REMOVE' : 'APPLY',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            // Section: Select Payment Method
            Text(
              'Select Payment Method',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),

            // Online Payment Option
            GestureDetector(
              onTap: () {
                setState(() => _selectedPaymentMethod = 0);
                _cartManager.syncPayNowCoupon(isPayOnline: true, allowAutoApply: true);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _selectedPaymentMethod == 0
                        ? AppColors.primary
                        : const Color(0xFFE2E8F0),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectedPaymentMethod == 0
                              ? AppColors.primary
                              : const Color(0xFFCBD5E1),
                          width: 2,
                        ),
                      ),
                      child: _selectedPaymentMethod == 0
                          ? Center(
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '₹',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pay Online (UPI / Card)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Exact bill sent after rider weighs & photos clothes. Pickup OTP unlocks after payment.',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Cash on Delivery Option
            GestureDetector(
              onTap: () {
                setState(() => _selectedPaymentMethod = 1);
                _cartManager.syncPayNowCoupon(isPayOnline: false, allowAutoApply: true);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _selectedPaymentMethod == 1
                        ? AppColors.primary
                        : const Color(0xFFE2E8F0),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectedPaymentMethod == 1
                              ? AppColors.primary
                              : const Color(0xFFCBD5E1),
                          width: 2,
                        ),
                      ),
                      child: _selectedPaymentMethod == 1
                          ? Center(
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    const Icon(
                      Icons.money_rounded,
                      color: AppColors.textPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pay on Delivery (COD)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pickup OTP given now; pay cash to delivery rider to unlock Delivery OTP.',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 36),

            // Place Order Button
            CustomButton(
              text: 'Place Order • ₹${_cartManager.grandTotal}',
              isLoading: _isPlacingOrder,
              onPressed: _confirmAndPlaceOrder,
            ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(
    String title,
    String amount, {
    Color? amountColor,
    bool isHighlight = false,
    String? originalAmount,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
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
                fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w600,
                color: amountColor ?? AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
