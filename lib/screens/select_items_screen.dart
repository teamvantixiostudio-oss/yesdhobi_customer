import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/laundry_item.dart';
import '../state/cart_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/laundry_item_icon.dart';
import 'schedule_pickup_screen.dart';

class SelectItemsScreen extends StatefulWidget {
  final ServiceCategory initialCategory;
  final String? initialServiceCode;

  const SelectItemsScreen({
    super.key,
    this.initialCategory = ServiceCategory.washAndFold,
    this.initialServiceCode,
  });

  @override
  State<SelectItemsScreen> createState() => _SelectItemsScreenState();
}

class _SelectItemsScreenState extends State<SelectItemsScreen> {
  late String _selectedServiceCode;
  String _selectedSubCategory = 'All';
  final CartManager _cartManager = CartManager.instance;

  @override
  void initState() {
    super.initState();
    _selectedServiceCode =
        widget.initialServiceCode ?? widget.initialCategory.defaultCode;
    _cartManager.addListener(_onCartChanged);
    _cartManager.loadCatalogFromServer(force: true);
  }

  @override
  void dispose() {
    _cartManager.removeListener(_onCartChanged);
    super.dispose();
  }

  void _onCartChanged() {
    if (mounted) setState(() {});
  }

  String _getCategoryAsset(String code) {
    switch (code) {
      case 'wash_fold':
        return 'assets/images/service_wash_fold.jpg';
      case 'wash_iron':
        return 'assets/images/service_wash_iron.jpg';
      case 'steam_iron':
      case 'dry_iron':
        return 'assets/images/service_steam_iron.jpg';
      case 'dry_cleaning':
      case 'wet_cleaning':
      case 'stain_removal':
        return 'assets/images/service_dry_clean.png';
      case 'shoe_cleaning':
        return 'assets/images/service_shoe_clean.png';
      case 'households':
      case 'household':
        return 'assets/images/service_household.png';
      default:
        return 'assets/images/service_wash_fold.jpg';
    }
  }

  IconData _getCategoryIcon(String code) {
    switch (code) {
      case 'wash_fold':
        return Icons.local_laundry_service_rounded;
      case 'wash_iron':
        return Icons.iron_rounded;
      case 'steam_iron':
      case 'dry_iron':
        return Icons.sanitizer_rounded;
      case 'dry_cleaning':
      case 'wet_cleaning':
      case 'stain_removal':
        return Icons.checkroom_rounded;
      case 'shoe_cleaning':
        return Icons.cleaning_services_rounded;
      case 'households':
      case 'household':
        return Icons.home_rounded;
      default:
        return Icons.local_laundry_service_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _cartManager.liveServices;
    final activeService = _cartManager.serviceByCode(_selectedServiceCode) ??
        (services.isNotEmpty ? services.first : null);
    final activeCode = activeService?.code ?? _selectedServiceCode;
    final isKgCategory = _cartManager.isCategoryWeightBased(activeCode);
    final categoryRate = _cartManager.rateForCategory(activeCode).round();
    final selectedWeightKg = _cartManager.weightForCategory(activeCode);
    final suggestedWeightKg = _cartManager.suggestedWeightForCategory(activeCode);

    final categoryItems = _cartManager.catalog.where((item) {
      if (item.serviceCode == activeCode) return true;
      final mapped = serviceCategoryFromCode(activeCode);
      return mapped != null && item.category == mapped && _cartManager.serviceByCode(item.serviceCode) == null;
    }).toList();

    // Extract unique subcategories in order
    final availableSubCategories = <String>[
      ...(activeService?.subCategories ?? const []),
    ];
    for (final item in categoryItems) {
      if (item.subCategory != null &&
          item.subCategory!.isNotEmpty &&
          !availableSubCategories.contains(item.subCategory)) {
        availableSubCategories.add(item.subCategory!);
      }
    }

    final filteredItems = categoryItems.where((item) {
      if (_selectedSubCategory == 'All') return true;
      return item.subCategory == _selectedSubCategory;
    }).toList();

    final hasBasketItems = _cartManager.totalItemCount > 0 || _cartManager.subtotal > 0;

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
          'Select Items',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: false,
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),

          // Dynamic Horizontal Service Filter Tabs
          SizedBox(
            height: 48,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: services.length,
              itemBuilder: (context, index) {
                final srv = services[index];
                final isSelected = srv.code == activeCode;

                return GestureDetector(
                  onTap: () {
                    if (activeCode != srv.code) {
                      setState(() {
                        _selectedServiceCode = srv.code;
                        _selectedSubCategory = 'All';
                      });
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFEFF4FF)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : const Color(0xFFE2E8F0),
                        width: isSelected ? 1.5 : 1,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.12),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(
                            _getCategoryAsset(srv.code),
                            fit: BoxFit.cover,
                            errorBuilder: (ctx, err, stack) => Icon(
                              _getCategoryIcon(srv.code),
                              size: 18,
                              color: isSelected
                                  ? AppColors.primary
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          srv.name,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: isSelected
                                ? AppColors.primary
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Sub-category Filter Chips
          if (availableSubCategories.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _buildSubCategoryChip(
                    label: 'All',
                    icon: Icons.grid_view_rounded,
                    isSelected: _selectedSubCategory == 'All',
                    itemCount: categoryItems.where((i) => i.quantity > 0).fold(0, (sum, i) => sum + i.quantity),
                    onTap: () => setState(() => _selectedSubCategory = 'All'),
                  ),
                  for (final sub in availableSubCategories)
                    _buildSubCategoryChip(
                      label: sub,
                      icon: _getSubCategoryIcon(sub),
                      isSelected: _selectedSubCategory == sub,
                      itemCount: categoryItems.where((i) => i.subCategory == sub && i.quantity > 0).fold(0, (sum, i) => sum + i.quantity),
                      onTap: () => setState(() => _selectedSubCategory = sub),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ] else
            const SizedBox(height: 10),

          // Per-KG Weight Selector & Estimated Price Banner for Wash & Fold / Wash & Iron
          if (isKgCategory)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF4FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${activeService?.name ?? 'Weight Service'} • ₹$categoryRate/kg',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              suggestedWeightKg > 0
                                  ? 'Suggested from items: ~${suggestedWeightKg.toStringAsFixed(2)} kg • Final weight checked at doorstep'
                                  : 'Select clothes below or set your estimated weight (kg)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF334155),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'ESTIMATED',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF475569),
                            ),
                          ),
                          Text(
                            '₹${(selectedWeightKg * categoryRate).round()}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Estimated Load Weight:',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _cartManager.setCategoryWeight(
                                activeCode,
                                (selectedWeightKg - 0.5).clamp(0.0, 200.0),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Icon(Icons.remove_rounded, size: 16, color: AppColors.primary),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                '${selectedWeightKg.toStringAsFixed(selectedWeightKg == selectedWeightKg.roundToDouble() ? 0 : 1)} kg',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => _cartManager.setCategoryWeight(
                                activeCode,
                                selectedWeightKg == 0 ? 1.0 : selectedWeightKg + 0.5,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Icon(Icons.add_rounded, size: 16, color: AppColors.primary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          // Items List
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              itemCount: filteredItems.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final item = filteredItems[index];
                return _buildItemCard(item);
              },
            ),
          ),

          // Bottom Sticky Basket View (when items or KG weights are added)
          if (hasBasketItems) _buildStickyBasketBar(),
        ],
      ),
    );
  }

  Widget _buildItemCard(LaundryItem item) {
    final bool isKg = item.isWeightBased;
    return Container(
      padding: const EdgeInsets.all(14),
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
      child: Row(
        children: [
          // Icon Box
          LaundryItemIcon(
            iconKey: item.iconKey,
            size: 44,
          ),
          const SizedBox(width: 14),

          // Item Name and either Approx Weight Watermark (KG) or Unit Price (Piece)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                if (isKg)
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.subCategory != null
                              ? '${item.serviceName} (${item.subCategory})'
                              : item.serviceName,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          item.approxWeightLabel,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  RichText(
                    text: TextSpan(
                      text: item.subCategory != null
                          ? '${item.serviceName} (${item.subCategory}) • '
                          : '${item.serviceName} • ',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF64748B),
                      ),
                      children: [
                        TextSpan(
                          text: '₹${item.price}/${item.unit}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // Quantity Stepper or Add Button
          if (item.quantity == 0)
            SizedBox(
              height: 36,
              width: 76,
              child: OutlinedButton(
                onPressed: () => _cartManager.incrementItem(item.id),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  'Add',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            )
          else
            Container(
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5FD),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () => _cartManager.decrementItem(item.id),
                    child: Container(
                      width: 32,
                      height: 36,
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.remove_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '${item.quantity}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _cartManager.incrementItem(item.id),
                    child: Container(
                      width: 32,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.add_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStickyBasketBar() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Material(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(16),
        elevation: 6,
        shadowColor: AppColors.primary.withValues(alpha: 0.4),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const SchedulePickupScreen(),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _cartManager.hasWashWeightItems
                          ? '${_cartManager.totalItemCount} ITEMS • ESTIMATED'
                          : '${_cartManager.totalItemCount} ITEMS ADDED',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white.withValues(alpha: 0.8),
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    RichText(
                      text: TextSpan(
                        text: '₹${_cartManager.subtotal} ',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                        children: [
                          TextSpan(
                            text: 'plus taxes',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(
                      'View Basket',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _getSubCategoryIcon(String sub) {
    switch (sub.toLowerCase()) {
      case 'men':
        return Icons.man_rounded;
      case 'women':
        return Icons.woman_rounded;
      case 'kids':
        return Icons.child_care_rounded;
      case 'home items':
      case 'home':
        return Icons.home_rounded;
      case 'sofa cleaning':
      case 'sofa':
        return Icons.weekend_rounded;
      case 'carpet cleaning':
      case 'carpet':
        return Icons.texture_rounded;
      default:
        return Icons.category_rounded;
    }
  }

  Widget _buildSubCategoryChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required int itemCount,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
            width: 1.2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.16),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.white : const Color(0xFF64748B),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? Colors.white : const Color(0xFF334155),
              ),
            ),
            if (itemCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$itemCount',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? AppColors.primary : Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
