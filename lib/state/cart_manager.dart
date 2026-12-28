import 'package:flutter/foundation.dart';
import '../models/laundry_item.dart';
import '../services/customer_api_service.dart';

class DeliveryFeeTier {
  final double minOrder;
  final double? maxOrder;
  final double fee;

  const DeliveryFeeTier({
    required this.minOrder,
    this.maxOrder,
    required this.fee,
  });
}

class CartManager extends ChangeNotifier {
  static final CartManager instance = CartManager._internal();
  CartManager._internal() {
    _initializeCatalog();
  }

  final List<LaundryItem> _catalog = [];
  final List<DynamicServiceCategory> _liveServices = [
    const DynamicServiceCategory(id: 1, code: 'wash_fold', name: 'Wash & Fold', rateUnit: 'KG', basePrice: 100, fromPrice: 100),
    const DynamicServiceCategory(id: 2, code: 'wash_iron', name: 'Wash & Iron', rateUnit: 'KG', basePrice: 130, fromPrice: 130),
    const DynamicServiceCategory(id: 3, code: 'steam_iron', name: 'Steam Iron', rateUnit: 'ITEM', basePrice: 15, fromPrice: 15),
    const DynamicServiceCategory(id: 5, code: 'dry_cleaning', name: 'Dry Cleaning', rateUnit: 'ITEM', basePrice: 49, fromPrice: 49),
    const DynamicServiceCategory(id: 6, code: 'shoe_cleaning', name: 'Shoe Cleaning', rateUnit: 'PAIR', basePrice: 249, fromPrice: 249),
    const DynamicServiceCategory(id: 8, code: 'households', name: 'Household', rateUnit: 'ITEM', basePrice: 120, fromPrice: 120),
  ];
  final Map<String, double> _categoryWeights = {};
  final Set<String> _manualWeightCategories = {};
  String _selectedDate = 'Today, 24';
  String _selectedSlot = '6-8 PM';
  String _pickupAddress = 'Flat 402, Green Glen Layout, Outer Ring...';
  String? _selectedAddressId;
  double? _pickupLat;
  double? _pickupLng;
  String _pickupInstructions = '';
  bool _couponApplied = false;
  String _couponCode = 'PAYNOW10';
  double _couponDiscountPercent = 7.5;
  double? _couponDiscountAmount;

  List<LaundryItem> get catalog => _catalog;
  List<DynamicServiceCategory> get liveServices => List.unmodifiable(_liveServices);

  DynamicServiceCategory? serviceByCode(String code) {
    for (final s in _liveServices) {
      if (s.code == code) return s;
    }
    return null;
  }

  /// True once the price list has come from the server rather than the
  /// built-in fallback.
  bool get catalogIsLive => _catalogIsLive;
  bool _catalogIsLive = false;
  bool _catalogLoading = false;

  Future<void> loadCatalogFromServer({bool force = false}) async {
    if (_catalogLoading) return;
    if (_catalogIsLive && !force) return;
    _catalogLoading = true;
    try {
      try {
        final cfg = await CustomerApiService.instance.getCatalogConfig();
        final minFree = (cfg['minOrderForFreePickup'] as num?)?.toInt();
        final fullFree = (cfg['freeDeliveryThreshold'] as num?)?.toInt();
        final midFee = (cfg['midTierDeliveryFee'] as num?)?.toInt();
        final fee = (cfg['deliveryFee'] as num?)?.toInt();
        final gst = (cfg['taxPercent'] as num?)?.toDouble();
        final tiersRaw = cfg['deliveryFeeTiers'];
        if (tiersRaw is List) {
          final parsedTiers = <DeliveryFeeTier>[];
          for (final t in tiersRaw) {
            if (t is Map) {
              final minO = (t['minOrder'] as num?)?.toDouble() ?? 0;
              final maxO = (t['maxOrder'] as num?)?.toDouble();
              final f = (t['fee'] as num?)?.toDouble() ?? 0;
              parsedTiers.add(DeliveryFeeTier(minOrder: minO, maxOrder: maxO, fee: f));
            }
          }
          deliveryFeeTiers = parsedTiers;
        }
        if (minFree != null && minFree > 0) freeDeliveryThreshold = minFree;
        if (fullFree != null && fullFree >= 0) fullFreeDeliveryThreshold = fullFree;
        if (midFee != null && midFee >= 0) midTierDeliveryFee = midFee;
        if (fee != null && fee >= 0) standardDeliveryFee = fee;
        if (gst != null && gst >= 0) taxPercent = gst;
        notifyListeners();
      } catch (_) {}

      try {
        final srvRows = await CustomerApiService.instance.getCatalogServices();
        if (srvRows.isNotEmpty) {
          final parsedServices = <DynamicServiceCategory>[];
          for (final s in srvRows) {
            final code = s['code']?.toString() ?? '';
            final name = s['name']?.toString() ?? '';
            if (code.isEmpty || name.isEmpty) continue;
            final subsRaw = s['subCategories'];
            final subs = <String>[];
            if (subsRaw is List) {
              for (final sc in subsRaw) {
                if (sc is Map && sc['name'] != null) subs.add(sc['name'].toString());
              }
            }
            parsedServices.add(DynamicServiceCategory(
              id: (s['id'] as num?)?.toInt() ?? 0,
              code: code,
              name: name,
              description: s['description']?.toString() ?? '',
              rateUnit: (s['rateUnit']?.toString() ?? 'ITEM').toUpperCase(),
              basePrice: (s['basePrice'] as num?)?.toDouble() ?? 0,
              fromPrice: (s['fromPrice'] as num?)?.toDouble() ?? (s['basePrice'] as num?)?.toDouble() ?? 0,
              subCategories: subs,
              itemCount: (s['items'] is List) ? (s['items'] as List).length : 0,
            ));
          }
          if (parsedServices.isNotEmpty) {
            _liveServices
              ..clear()
              ..addAll(parsedServices);
            notifyListeners();
          }
        }
      } catch (_) {}

      final rows = await CustomerApiService.instance.getCatalogItems();
      final mapped = <LaundryItem>[];
      for (final row in rows) {
        final code = row['code']?.toString();
        final name = row['name']?.toString();
        if (code == null || code.isEmpty || name == null || name.isEmpty) continue;

        final service = row['serviceCategory'];
        final svcCode = service is Map ? service['code']?.toString() ?? '' : '';
        final svcName = service is Map ? service['name']?.toString() ?? '' : '';
        final svcRateUnit = service is Map ? (service['rateUnit']?.toString() ?? 'ITEM').toUpperCase() : 'ITEM';
        final category = serviceCategoryFromCode(svcCode) ?? ServiceCategory.washAndFold;

        String? subCategory = row['subCategory']?.toString();
        if (subCategory == null || subCategory.isEmpty) {
          if (code.startsWith('dc_m_')) {
            subCategory = 'Men';
          } else if (code.startsWith('dc_w_')) {
            subCategory = 'Women';
          } else if (code.startsWith('dc_k_')) {
            subCategory = 'Kids';
          } else if (code.startsWith('hh_h_')) {
            subCategory = 'Home Items';
          } else if (code.startsWith('hh_s_')) {
            subCategory = 'Sofa Cleaning';
          } else if (code.startsWith('hh_c_')) {
            subCategory = 'Carpet Cleaning';
          }
        }

        final isKg = svcRateUnit == 'KG';
        mapped.add(LaundryItem(
          id: code,
          name: name,
          category: category,
          serviceCode: svcCode.isNotEmpty ? svcCode : category.defaultCode,
          serviceName: svcName.isNotEmpty ? svcName : category.title,
          rateUnit: svcRateUnit,
          subCategory: subCategory,
          price: isKg ? 0 : ((row['price'] as num?)?.round() ?? 0),
          approxWeightGrams: (row['approxWeightGrams'] as num?)?.toInt(),
          unit: row['unit']?.toString() ?? 'pc',
          iconKey: row['iconKey']?.toString() ?? 'shirt',
          quantity: _quantityFor(code),
        ));
      }

      _catalog
        ..clear()
        ..addAll(mapped);
      _catalogIsLive = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Could not load the live price list: $e');
    } finally {
      _catalogLoading = false;
    }
  }

  int _quantityFor(String id) {
    for (final item in _catalog) {
      if (item.id == id) return item.quantity;
    }
    return 0;
  }
  String get selectedDate => _selectedDate;
  String get selectedSlot => _selectedSlot;
  String get pickupAddress => _pickupAddress;
  String? get selectedAddressId => _selectedAddressId;
  double? get pickupLat => _pickupLat;
  double? get pickupLng => _pickupLng;
  String get pickupInstructions => _pickupInstructions;
  bool get couponApplied => _couponApplied;
  String get couponCode => _couponCode;
  double get couponDiscountPercent => _couponDiscountPercent;

  void _initializeCatalog() {
    _catalog.clear();
    _catalog.addAll([
      // Wash & Fold Items (Per-KG ₹100/kg, approx weight watermarks)
      LaundryItem(id: 'wf_1', name: 'Shirt', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 250, iconKey: 'shirt', quantity: 0),
      LaundryItem(id: 'wf_2', name: 'T-Shirt', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 200, iconKey: 'tshirt', quantity: 0),
      LaundryItem(id: 'wf_3', name: 'Jeans', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 560, iconKey: 'jeans', quantity: 0),
      LaundryItem(id: 'wf_4', name: 'Saree', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 500, iconKey: 'saree', quantity: 0),
      LaundryItem(id: 'wf_5', name: 'Bedsheet', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 700, iconKey: 'bedsheet', quantity: 0),
      LaundryItem(id: 'wf_6', name: 'Towel', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 400, iconKey: 'towel', quantity: 0),
      LaundryItem(id: 'wf_7', name: 'Kurta', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 300, iconKey: 'shirt', quantity: 0),
      LaundryItem(id: 'wf_8', name: 'Shorts / Pyjamas', category: ServiceCategory.washAndFold, rateUnit: 'KG', price: 0, approxWeightGrams: 250, iconKey: 'jeans', quantity: 0),

      // Wash & Iron Items (Per-KG ₹130/kg, approx weight watermarks)
      LaundryItem(id: 'wi_1', name: 'Shirt', category: ServiceCategory.washAndIron, rateUnit: 'KG', price: 0, approxWeightGrams: 250, iconKey: 'shirt', quantity: 0),
      LaundryItem(id: 'wi_2', name: 'T-Shirt', category: ServiceCategory.washAndIron, rateUnit: 'KG', price: 0, approxWeightGrams: 200, iconKey: 'tshirt', quantity: 0),
      LaundryItem(id: 'wi_3', name: 'Formal Trousers', category: ServiceCategory.washAndIron, rateUnit: 'KG', price: 0, approxWeightGrams: 450, iconKey: 'jeans', quantity: 0),
      LaundryItem(id: 'wi_4', name: 'Silk / Cotton Saree', category: ServiceCategory.washAndIron, rateUnit: 'KG', price: 0, approxWeightGrams: 500, iconKey: 'saree', quantity: 0),
      LaundryItem(id: 'wi_5', name: 'Double Bedsheet', category: ServiceCategory.washAndIron, rateUnit: 'KG', price: 0, approxWeightGrams: 950, iconKey: 'bedsheet', quantity: 0),

      // Steam Iron Items (Client List: 22 items)
      LaundryItem(
        id: 'si_1',
        name: 'Shirt',
        category: ServiceCategory.steamIron,
        price: 99,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_2',
        name: 'Jeans',
        category: ServiceCategory.steamIron,
        price: 99,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_3',
        name: 'Trouser',
        category: ServiceCategory.steamIron,
        price: 99,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_4',
        name: 'Starch Shirt',
        category: ServiceCategory.steamIron,
        price: 129,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_5',
        name: 'Starch Pant',
        category: ServiceCategory.steamIron,
        price: 129,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_6',
        name: 'T-Shirt',
        category: ServiceCategory.steamIron,
        price: 99,
        iconKey: 'tshirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_7',
        name: 'Kurta',
        category: ServiceCategory.steamIron,
        price: 129,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_8',
        name: 'Pyjama',
        category: ServiceCategory.steamIron,
        price: 129,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_9',
        name: 'Saree Fancy',
        category: ServiceCategory.steamIron,
        price: 249,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_10',
        name: 'Saree Pattu',
        category: ServiceCategory.steamIron,
        price: 299,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_11',
        name: 'Designer Saree',
        category: ServiceCategory.steamIron,
        price: 349,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_12',
        name: 'Fancy Blouse',
        category: ServiceCategory.steamIron,
        price: 49,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_13',
        name: 'Pattu Blouse',
        category: ServiceCategory.steamIron,
        price: 79,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_14',
        name: 'Designer Blouse',
        category: ServiceCategory.steamIron,
        price: 99,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_15',
        name: 'Lehanga Bottom',
        category: ServiceCategory.steamIron,
        price: 249,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_16',
        name: 'Lehanga with Can-Can',
        category: ServiceCategory.steamIron,
        price: 349,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_17',
        name: 'Lehanga Blouse',
        category: ServiceCategory.steamIron,
        price: 79,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_18',
        name: 'Lehanga Blouse Designer',
        category: ServiceCategory.steamIron,
        price: 129,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_19',
        name: 'Anarkali',
        category: ServiceCategory.steamIron,
        price: 249,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_20',
        name: 'Dupatta',
        category: ServiceCategory.steamIron,
        price: 149,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_21',
        name: 'Dupatta Designer',
        category: ServiceCategory.steamIron,
        price: 199,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'si_22',
        name: 'Chunni',
        category: ServiceCategory.steamIron,
        price: 79,
        iconKey: 'saree',
        quantity: 0,
      ),

      // ==========================================
      // Dry Cleaning Items (Sub-categories: Men, Women, Kids - 55 Items)
      // ==========================================

      // --- 1. MEN - DRY CLEANING (22 Items) ---
      LaundryItem(
        id: 'dc_m_1',
        name: 'Waist Coat',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 149,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_2',
        name: 'Kurta Pyjama (Light)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 199,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_3',
        name: 'Kurta Pyjama (Heavy)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 349,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_4',
        name: 'Coat Short',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 299,
        iconKey: 'coat',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_5',
        name: 'Jacket Short',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 249,
        iconKey: 'jacket',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_6',
        name: 'Overcoat',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 359,
        iconKey: 'coat',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_7',
        name: 'Safari Shirt & Pant – Cotton',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 249,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_8',
        name: 'Shirt (Half / Full)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 109,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_9',
        name: 'Short',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 69,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_10',
        name: 'Socks Pair',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 49,
        unit: 'pair',
        iconKey: 'socks',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_11',
        name: 'Suit 2 Pc',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 359,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_12',
        name: 'Suit 3 Pc',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 449,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_13',
        name: 'Sweater / Cardigan – Full Sleeve',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 199,
        iconKey: 'sweater',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_14',
        name: 'Sweater / Cardigan – Sleeveless',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 169,
        iconKey: 'sweater',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_15',
        name: 'Shawl / Lohi',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 199,
        iconKey: 'scarf',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_16',
        name: 'Tie',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 69,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_17',
        name: 'Pants / Trousers',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 129,
        iconKey: 'pants',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_18',
        name: 'Jeans',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 139,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_19',
        name: 'T-Shirt',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 109,
        iconKey: 'tshirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_20',
        name: 'Dhoti / Lungi (Silk)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 119,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_21',
        name: 'Shirt & Dhoti (Silk)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 179,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_m_22',
        name: 'Undergarment',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Men',
        price: 49,
        iconKey: 'shirt',
        quantity: 0,
      ),

      // --- 2. WOMEN - DRY CLEANING (19 Items) ---
      LaundryItem(
        id: 'dc_w_1',
        name: 'Blouse / Top',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 99,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_2',
        name: 'Choli + Lehanga + Dupatta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 699,
        iconKey: 'lehanga',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_3',
        name: 'Dress (Cotton)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 219,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_4',
        name: 'Dress (Heavy)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 449,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_5',
        name: 'Dupatta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 99,
        iconKey: 'dupatta',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_6',
        name: 'Kameez / Kurta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 119,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_7',
        name: 'Pyjama / Pants / Salwar / Churidar / Palazo Pants',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 99,
        iconKey: 'pants',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_8',
        name: 'Kurta + Pyjama / Salwar / Churidar',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 199,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_9',
        name: 'Kurta + Pyjamas / Salwar / Churidar + Dupatta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 299,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_10',
        name: 'Lehanga / Flared Skirt',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 359,
        iconKey: 'lehanga',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_11',
        name: 'Saree (Cotton / Synthetic / Light)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 199,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_12',
        name: 'Saree (Silk / Chiffon / Georgette / Pattu / Heavy)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 299,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_13',
        name: 'Saree (Embroidered / Heavy)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 349,
        iconKey: 'saree',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_14',
        name: 'Petti Coat',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 79,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_15',
        name: 'Sherwani / Achkan',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 359,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_16',
        name: 'Skirt – Pencil / Pleated / Other',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 119,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_17',
        name: 'Stocking (Pair) – Regular',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 69,
        unit: 'pair',
        iconKey: 'socks',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_18',
        name: 'Stole / Scarf',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 69,
        iconKey: 'scarf',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_w_19',
        name: 'Shorts',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Women',
        price: 59,
        iconKey: 'jeans',
        quantity: 0,
      ),

      // --- 3. KIDS - DRY CLEANING (14 Items) ---
      LaundryItem(
        id: 'dc_k_1',
        name: 'Blouse / Top',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 69,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_2',
        name: 'Choli / Lehenga Dupatta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 399,
        iconKey: 'lehanga',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_3',
        name: 'Dress (Heavy)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 249,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_4',
        name: 'Skirt',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 89,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_5',
        name: 'Frock',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 119,
        iconKey: 'frock',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_6',
        name: 'Kurta + Pants / Salwar / Churidar + Dupatta',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 299,
        iconKey: 'dress',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_7',
        name: 'Shorts',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 49,
        iconKey: 'jeans',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_8',
        name: 'T-Shirt',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 69,
        iconKey: 'tshirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_9',
        name: 'Coat',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 179,
        iconKey: 'coat',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_10',
        name: 'Jacket',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 149,
        iconKey: 'jacket',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_11',
        name: '2 Pc Suit',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 239,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_12',
        name: '3 Pc Suit',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 299,
        iconKey: 'suit',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_13',
        name: 'Sweater (Full Sleeves)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 129,
        iconKey: 'sweater',
        quantity: 0,
      ),
      LaundryItem(
        id: 'dc_k_14',
        name: 'Sweater (Sleeveless)',
        category: ServiceCategory.dryCleaning,
        subCategory: 'Kids',
        price: 109,
        iconKey: 'sweater',
        quantity: 0,
      ),

      // Shoe Cleaning Items (Client List: Shoes)
      LaundryItem(
        id: 'sc_1',
        name: 'Canvas (Cloth)',
        category: ServiceCategory.shoeCleaning,
        price: 349,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_2',
        name: 'Leather Shoes',
        category: ServiceCategory.shoeCleaning,
        price: 349,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_3',
        name: 'Formal Shoes',
        category: ServiceCategory.shoeCleaning,
        price: 349,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_4',
        name: 'Sneakers',
        category: ServiceCategory.shoeCleaning,
        price: 449,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_5',
        name: 'Boots',
        category: ServiceCategory.shoeCleaning,
        price: 449,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_6',
        name: 'Hiking Shoes',
        category: ServiceCategory.shoeCleaning,
        price: 549,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_7',
        name: 'Sports Shoes',
        category: ServiceCategory.shoeCleaning,
        price: 249,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),
      LaundryItem(
        id: 'sc_8',
        name: 'Suede Leather Shoes',
        category: ServiceCategory.shoeCleaning,
        price: 349,
        unit: 'pair',
        iconKey: 'shoes',
        quantity: 0,
      ),

      // ==========================================
      // Household Items (Sub-categories: Home Items, Sofa Cleaning, Carpet Cleaning - 38 Items)
      // ==========================================

      // --- 1. HOME - HOUSEHOLD ITEMS (34 Items) ---
      LaundryItem(
        id: 'hh_h_1',
        name: 'Bath Mat',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 49,
        iconKey: 'mat',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_2',
        name: 'Bath Robe (Small)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 59,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_3',
        name: 'Bath Robe (Big)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 89,
        iconKey: 'shirt',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_4',
        name: 'Bath Towel',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 59,
        iconKey: 'towel',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_5',
        name: 'Bed Cover (Single)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 249,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_6',
        name: 'Bed Cover (Double/King)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 349,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_7',
        name: 'Bed Sheet (Single)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 119,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_8',
        name: 'Bed Sheet (Double/King)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 199,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_9',
        name: 'Blanket (Single)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 349,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_10',
        name: 'Blanket (Double/King)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 449,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_11',
        name: 'Cushion Cover (Small)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 69,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_12',
        name: 'Cushion Cover (Medium)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 119,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_13',
        name: 'Pillow Cover – Cotton',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 49,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_14',
        name: 'Pillow Cover – Embroidery',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 99,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_15',
        name: 'Quilt (Single)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 449,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_16',
        name: 'Quilt (Double/King)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 549,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_17',
        name: 'Quilt Cover (Single)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 249,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_18',
        name: 'Quilt Cover (Double/King)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 349,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_19',
        name: 'Stuffed Toy (Small)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 119,
        iconKey: 'toy',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_20',
        name: 'Stuffed Toy (Medium)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 199,
        iconKey: 'toy',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_21',
        name: 'Stuffed Toy (Big)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 299,
        iconKey: 'toy',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_22',
        name: 'Curtain – Without Lining (Per Panel)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 239,
        unit: 'panel',
        iconKey: 'curtain',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_23',
        name: 'Curtain – With Lining (Per Panel)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 349,
        unit: 'panel',
        iconKey: 'curtain',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_24',
        name: 'Face Towel',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 39,
        iconKey: 'towel',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_25',
        name: 'Hand Towel',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 49,
        iconKey: 'towel',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_26',
        name: 'Sofa Cover (Per Seat)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 119,
        unit: 'seat',
        iconKey: 'sofa',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_27',
        name: 'Table Cloth (Small)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 89,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_28',
        name: 'Table Cloth (Big)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 149,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_29',
        name: 'Table Runner – Fancy',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 179,
        iconKey: 'bedsheet',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_30',
        name: 'Foot Mat (1 ft × 2 ft)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 59,
        iconKey: 'mat',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_31',
        name: 'Pram',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 399,
        iconKey: 'kids',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_32',
        name: 'Suitcase (Small)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 249,
        iconKey: 'suitcase',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_33',
        name: 'Suitcase (Medium)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 399,
        iconKey: 'suitcase',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_h_34',
        name: 'Suitcase (Big)',
        category: ServiceCategory.household,
        subCategory: 'Home Items',
        price: 499,
        iconKey: 'suitcase',
        quantity: 0,
      ),

      // --- 2. SOFA CLEANING (3 Items) ---
      LaundryItem(
        id: 'hh_s_1',
        name: 'Cotton & Synthetic',
        category: ServiceCategory.household,
        subCategory: 'Sofa Cleaning',
        price: 299,
        unit: 'seat',
        iconKey: 'sofa',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_s_2',
        name: 'Silk, Velvet & Jute',
        category: ServiceCategory.household,
        subCategory: 'Sofa Cleaning',
        price: 399,
        unit: 'seat',
        iconKey: 'sofa',
        quantity: 0,
      ),
      LaundryItem(
        id: 'hh_s_3',
        name: 'Leather',
        category: ServiceCategory.household,
        subCategory: 'Sofa Cleaning',
        price: 499,
        unit: 'seat',
        iconKey: 'sofa',
        quantity: 0,
      ),

      // --- 3. CARPET CLEANING (1 Item) ---
      LaundryItem(
        id: 'hh_c_1',
        name: 'Carpet Cleaning',
        category: ServiceCategory.household,
        subCategory: 'Carpet Cleaning',
        price: 30,
        unit: 'sq.ft',
        iconKey: 'carpet',
        quantity: 0,
      ),
    ]);
  }

  List<LaundryItem> get selectedItems =>
      _catalog.where((item) => item.quantity > 0).toList();

  /// True if cart contains any per-KG category items or selected KG weight.
  bool get hasWashWeightItems =>
      selectedItems.any((item) => item.isWeightBased) || selectedCategoryWeights.isNotEmpty;

  bool isCategoryWeightBased(String serviceCode) {
    final srv = serviceByCode(serviceCode);
    if (srv != null) return srv.isWeightBased;
    return serviceCode == 'wash_fold' || serviceCode == 'wash_iron';
  }

  double rateForCategory(String serviceCode) {
    final srv = serviceByCode(serviceCode);
    if (srv != null && srv.basePrice > 0) return srv.basePrice;
    if (serviceCode == 'wash_fold') return 100;
    if (serviceCode == 'wash_iron') return 130;
    return 0;
  }

  double suggestedWeightForCategory(String serviceCode) {
    final grams = _catalog
        .where((it) => it.serviceCode == serviceCode && it.quantity > 0)
        .fold<int>(0, (sum, it) => sum + ((it.approxWeightGrams ?? 350) * it.quantity));
    return grams / 1000.0;
  }

  double weightForCategory(String serviceCode) {
    if (!isCategoryWeightBased(serviceCode)) return 0;
    return suggestedWeightForCategory(serviceCode);
  }

  void setCategoryWeight(String serviceCode, double kg) {
    // Weights are calculated automatically from item approx weights.
  }

  Map<String, double> get selectedCategoryWeights {
    final codes = <String>{
      ..._categoryWeights.keys,
      ...selectedItems.where((i) => i.isWeightBased).map((i) => i.serviceCode),
    };
    final out = <String, double>{};
    for (final code in codes) {
      final w = weightForCategory(code);
      if (w > 0) out[code] = w;
    }
    return out;
  }

  int subtotalForCategory(String serviceCode) {
    if (isCategoryWeightBased(serviceCode)) {
      final w = weightForCategory(serviceCode);
      return (w * rateForCategory(serviceCode)).round();
    }
    return _catalog
        .where((i) => i.serviceCode == serviceCode && i.quantity > 0)
        .fold(0, (s, i) => s + (i.price * i.quantity));
  }

  int get totalItemCount {
    final pieces = _catalog.fold(0, (sum, item) => sum + item.quantity);
    if (pieces > 0) return pieces;
    return selectedCategoryWeights.length;
  }

  int get subtotal {
    final kgTotal = selectedCategoryWeights.entries.fold<int>(
      0,
      (sum, e) => sum + (e.value * rateForCategory(e.key)).round(),
    );
    final pieceTotal = _catalog
        .where((item) => !item.isWeightBased && item.quantity > 0)
        .fold(0, (sum, item) => sum + (item.price * item.quantity));
    return kgTotal + pieceTotal;
  }

  static int freeDeliveryThreshold = 299;
  static int fullFreeDeliveryThreshold = 600;
  static int midTierDeliveryFee = 60;
  static int standardDeliveryFee = 120;
  static double taxPercent = 18.0;
  static List<DeliveryFeeTier> deliveryFeeTiers = [
    const DeliveryFeeTier(minOrder: 0, maxOrder: 298.99, fee: 120),
    const DeliveryFeeTier(minOrder: 299, maxOrder: 599.99, fee: 60),
    const DeliveryFeeTier(minOrder: 600, maxOrder: null, fee: 0),
  ];
  static const String payNowCouponCode = 'PAYNOW10';
  static const double payNowDiscountPercent = 7.5;
  static const int payNowMinOrder = 299;

  int get deliveryFee {
    if (subtotal == 0 || deliveryFeeTiers.isEmpty) return 0;
    final ordered = [...deliveryFeeTiers]..sort((a, b) => b.minOrder.compareTo(a.minOrder));
    for (final tier in ordered) {
      if (subtotal >= tier.minOrder && (tier.maxOrder == null || subtotal <= tier.maxOrder!)) {
        return tier.fee.round();
      }
    }
    return 0;
  }

  double get exactDiscountAmount {
    if (!_couponApplied || subtotal == 0) return 0;
    final raw = _couponDiscountAmount ?? (subtotal * (_couponDiscountPercent / 100));
    final rounded = (raw * 100).round() / 100.0;
    final cap = (subtotal + deliveryFee).toDouble();
    return rounded > cap ? cap : rounded;
  }

  double get exactTaxableAmount {
    if (subtotal == 0) return 0;
    final taxable = subtotal - exactDiscountAmount + deliveryFee;
    return taxable < 0 ? 0 : ((taxable * 100).round() / 100.0);
  }

  double get exactTaxAmount {
    if (exactTaxableAmount == 0 || taxPercent <= 0) return 0;
    return ((exactTaxableAmount * (taxPercent / 100)) * 100).round() / 100.0;
  }

  double get exactGrandTotal {
    if (subtotal == 0) return 0;
    return ((exactTaxableAmount + exactTaxAmount) * 100).round() / 100.0;
  }

  static String formatRupees(double amount) {
    if (amount == amount.roundToDouble()) {
      return amount.round().toString();
    }
    return amount.toStringAsFixed(2);
  }

  String get formattedDiscountAmount => formatRupees(exactDiscountAmount);
  String get formattedGrandTotal => formatRupees(exactGrandTotal);

  int get discountAmount => exactDiscountAmount.round();

  int get grandTotal => exactGrandTotal.round();

  void incrementItem(String id) {
    final index = _catalog.indexWhere((item) => item.id == id);
    if (index != -1) {
      final item = _catalog[index];
      item.quantity++;
      if (item.isWeightBased) {
        _categoryWeights[item.serviceCode] = suggestedWeightForCategory(item.serviceCode);
      }
      notifyListeners();
    }
  }

  void decrementItem(String id) {
    final index = _catalog.indexWhere((item) => item.id == id);
    if (index != -1 && _catalog[index].quantity > 0) {
      final item = _catalog[index];
      item.quantity--;
      if (item.isWeightBased) {
        final suggested = suggestedWeightForCategory(item.serviceCode);
        if (suggested <= 0) {
          _categoryWeights.remove(item.serviceCode);
        } else {
          _categoryWeights[item.serviceCode] = suggested;
        }
      }
      notifyListeners();
    }
  }

  void setPickupDate(String date) {
    _selectedDate = date;
    notifyListeners();
  }

  void setPickupSlot(String slot) {
    _selectedSlot = slot;
    notifyListeners();
  }

  void setPickupAddress(String address, {String? addressId, double? lat, double? lng}) {
    _pickupAddress = address;
    if (addressId != null) {
      _selectedAddressId = addressId;
    }
    if (lat != null) _pickupLat = lat;
    if (lng != null) _pickupLng = lng;
    notifyListeners();
  }

  void setCoordinates(double lat, double lng) {
    _pickupLat = lat;
    _pickupLng = lng;
    notifyListeners();
  }

  void setSelectedAddressId(String? id) {
    _selectedAddressId = id;
    notifyListeners();
  }

  void setPickupInstructions(String instructions) {
    _pickupInstructions = instructions;
    notifyListeners();
  }

  void toggleCoupon() {
    _couponApplied = !_couponApplied;
    notifyListeners();
  }

  void applyCoupon(String code, {num discountPercent = payNowDiscountPercent}) {
    _couponCode = code.trim().toUpperCase();
    _couponDiscountPercent = discountPercent > 0 ? discountPercent.toDouble() : payNowDiscountPercent;
    _couponDiscountAmount = null;
    _couponApplied = true;
    notifyListeners();
  }

  void applyServerCoupon({required String code, required double discountAmount}) {
    _couponCode = code.trim().toUpperCase();
    _couponDiscountAmount = discountAmount >= 0 ? discountAmount : 0;
    _couponApplied = true;
    notifyListeners();
  }

  void clearCoupon() {
    if (!_couponApplied) return;
    _couponApplied = false;
    _couponDiscountAmount = null;
    notifyListeners();
  }

  /// Automatically applies PAYNOW10 on Pay Online orders >= ₹299, and removes it
  /// if payment switches to Pay on Delivery or subtotal drops below ₹299.
  void syncPayNowCoupon({required bool isPayOnline, bool allowAutoApply = true}) {
    final eligible = isPayOnline && subtotal >= payNowMinOrder;
    if (eligible) {
      if (allowAutoApply && (!_couponApplied || _couponCode == payNowCouponCode)) {
        final needsUpdate = !_couponApplied ||
            _couponCode != payNowCouponCode ||
            _couponDiscountPercent != payNowDiscountPercent;
        if (needsUpdate) {
          _couponCode = payNowCouponCode;
          _couponDiscountPercent = payNowDiscountPercent;
          _couponApplied = true;
          notifyListeners();
        }
      }
    } else if (_couponApplied && _couponCode == payNowCouponCode) {
      _couponApplied = false;
      notifyListeners();
    }
  }

  void clearCart() {
    for (var item in _catalog) {
      item.quantity = 0;
    }
    _categoryWeights.clear();
    _manualWeightCategories.clear();
    notifyListeners();
  }
}
