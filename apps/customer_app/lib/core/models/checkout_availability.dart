enum CheckoutService {
  ride('FlexRide', ['RIDE_MOTOR', 'RIDE_MOBIL']),
  food('FlexFood', ['FLEX_FOOD']),
  send('FlexSend', ['FLEX_SEND']);

  const CheckoutService(this.label, this.types);

  final String label;
  final List<String> types;
}

class CheckoutAvailability {
  CheckoutAvailability._(this._methods);

  static const _accepted = <String, Set<String>>{
    'RIDE_MOTOR': {'CASH', 'QRIS'},
    'RIDE_MOBIL': {'CASH', 'QRIS'},
    'FLEX_FOOD': {'QRIS'},
    'FLEX_SEND': {'CASH'},
  };

  final Map<String, Set<String>> _methods;

  Set<String> methodsFor(CheckoutService service) =>
      Set.unmodifiable({for (final type in service.types) ..._methods[type]!});

  factory CheckoutAvailability.fromJson(
    Map<String, dynamic> json,
    String environment,
  ) {
    final methods = json['payment_methods'];
    if (json['checkout_contract'] is! int ||
        json['checkout_contract'] != 1 ||
        json['environment'] != environment ||
        methods is! Map ||
        methods.length != _accepted.length) {
      throw const FormatException('Kontrak ketersediaan tidak sesuai.');
    }
    final result = <String, Set<String>>{};
    for (final entry in _accepted.entries) {
      final values = methods[entry.key];
      if (values is! List ||
          values.any(
            (value) => value is! String || !entry.value.contains(value),
          ) ||
          values.toSet().length != values.length) {
        throw const FormatException('Metode checkout tidak sesuai.');
      }
      result[entry.key] = Set.unmodifiable(values.cast<String>());
    }
    return CheckoutAvailability._(Map.unmodifiable(result));
  }
}
