enum ServiceCategory {
  washAndFold('Wash & Fold'),
  washAndIron('Wash & Iron'),
  steamIron('Steam Iron'),
  dryCleaning('Dry Cleaning'),
  shoeCleaning('Shoe Cleaning'),
  household('Household');

  final String title;
  const ServiceCategory(this.title);

  String get defaultCode {
    switch (this) {
      case ServiceCategory.washAndFold:
        return 'wash_fold';
      case ServiceCategory.washAndIron:
        return 'wash_iron';
      case ServiceCategory.steamIron:
        return 'steam_iron';
      case ServiceCategory.dryCleaning:
        return 'dry_cleaning';
      case ServiceCategory.shoeCleaning:
        return 'shoe_cleaning';
      case ServiceCategory.household:
        return 'households';
    }
  }
}

/// Maps a backend service-category code onto the six core tabs; custom categories
/// created dynamically by the admin return null and are driven by serviceCode.
ServiceCategory? serviceCategoryFromCode(String? code) {
  switch (code) {
    case 'wash_fold':
      return ServiceCategory.washAndFold;
    case 'wash_iron':
      return ServiceCategory.washAndIron;
    case 'steam_iron':
      return ServiceCategory.steamIron;
    case 'dry_cleaning':
      return ServiceCategory.dryCleaning;
    case 'shoe_cleaning':
      return ServiceCategory.shoeCleaning;
    case 'households':
    case 'household':
      return ServiceCategory.household;
    default:
      return null;
  }
}

class DynamicServiceCategory {
  final int id;
  final String code;
  final String name;
  final String description;
  final String rateUnit; // 'KG' | 'ITEM' | 'PAIR' | 'SPOT'
  final double basePrice;
  final double fromPrice;
  final List<String> subCategories;
  final int itemCount;

  const DynamicServiceCategory({
    required this.id,
    required this.code,
    required this.name,
    this.description = '',
    this.rateUnit = 'ITEM',
    this.basePrice = 0,
    this.fromPrice = 0,
    this.subCategories = const [],
    this.itemCount = 0,
  });

  bool get isWeightBased => rateUnit.toUpperCase() == 'KG';
  ServiceCategory? get mappedEnum => serviceCategoryFromCode(code);
}

class LaundryItem {
  final String id;
  final String name;
  final ServiceCategory category;
  final String serviceCode;
  final String serviceName;
  final String rateUnit; // 'KG' | 'ITEM' | 'PAIR' | 'SPOT'
  final String? subCategory;
  final int price;
  final int? approxWeightGrams;
  final String unit;
  final String iconKey;
  int quantity;

  LaundryItem({
    required this.id,
    required this.name,
    required this.category,
    String? serviceCode,
    String? serviceName,
    String? rateUnit,
    this.subCategory,
    required this.price,
    this.approxWeightGrams,
    this.unit = 'pc',
    required this.iconKey,
    this.quantity = 0,
  })  : serviceCode = serviceCode ?? category.defaultCode,
        serviceName = serviceName ?? category.title,
        rateUnit = rateUnit ??
            ((category == ServiceCategory.washAndFold || category == ServiceCategory.washAndIron)
                ? 'KG'
                : 'ITEM');

  bool get isWeightBased => rateUnit.toUpperCase() == 'KG';

  String get approxWeightLabel {
    final g = approxWeightGrams;
    if (g == null || g <= 0) return '~350g approx';
    if (g >= 1000) {
      final kg = g / 1000.0;
      return '~${kg.toStringAsFixed(kg == kg.roundToDouble() ? 0 : 1)} kg approx';
    }
    return '~${g}g approx';
  }

  LaundryItem copyWith({
    String? id,
    String? name,
    ServiceCategory? category,
    String? serviceCode,
    String? serviceName,
    String? rateUnit,
    String? subCategory,
    int? price,
    int? approxWeightGrams,
    String? unit,
    String? iconKey,
    int? quantity,
  }) {
    return LaundryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      serviceCode: serviceCode ?? this.serviceCode,
      serviceName: serviceName ?? this.serviceName,
      rateUnit: rateUnit ?? this.rateUnit,
      subCategory: subCategory ?? this.subCategory,
      price: price ?? this.price,
      approxWeightGrams: approxWeightGrams ?? this.approxWeightGrams,
      unit: unit ?? this.unit,
      iconKey: iconKey ?? this.iconKey,
      quantity: quantity ?? this.quantity,
    );
  }
}
