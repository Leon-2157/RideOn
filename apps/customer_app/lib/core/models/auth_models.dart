class CustomerUser {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final String status;
  final String avatarUrl;
  final bool emailVerified;
  final bool phoneVerified;
  final String termsVersion;
  final String privacyVersion;
  final bool hasPassword;

  const CustomerUser({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.status,
    this.avatarUrl = '',
    this.emailVerified = false,
    this.phoneVerified = false,
    this.termsVersion = '',
    this.privacyVersion = '',
    this.hasPassword = true,
  });

  factory CustomerUser.fromJson(Map<String, dynamic> j) => CustomerUser(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        email: (j['email'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        role: (j['role'] ?? 'CUSTOMER').toString(),
        status: (j['status'] ?? 'ACTIVE').toString(),
        avatarUrl: (j['avatar_url'] ?? '').toString(),
        emailVerified: j['email_verified'] == true,
        phoneVerified: j['phone_verified'] == true,
        termsVersion: (j['terms_version'] ?? '').toString(),
        privacyVersion: (j['privacy_version'] ?? '').toString(),
        hasPassword:
            j.containsKey('has_password') ? j['has_password'] == true : true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'role': role,
        'status': status,
        'avatar_url': avatarUrl,
        'email_verified': emailVerified,
        'phone_verified': phoneVerified,
        'terms_version': termsVersion,
        'privacy_version': privacyVersion,
        'has_password': hasPassword,
      };
}

class SavedAddress {
  final String id;
  final String label;
  final String address;
  final String note;
  final double lat;
  final double lng;
  final bool isDefault;

  const SavedAddress({
    this.id = '',
    required this.label,
    required this.address,
    this.note = '',
    this.lat = 0,
    this.lng = 0,
    this.isDefault = false,
  });

  factory SavedAddress.fromJson(Map<String, dynamic> j) => SavedAddress(
        id: (j['id'] ?? '').toString(),
        label: (j['label'] ?? 'Alamat').toString(),
        address: (j['address'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        isDefault: j['is_primary'] == true ||
            j['is_primary'] == 1 ||
            j['is_default'] == true ||
            j['is_default'] == 1,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'address': address,
        'note': note,
        'lat': lat,
        'lng': lng,
        'is_default': isDefault,
      };
}

