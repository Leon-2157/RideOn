import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/models/customer_models.dart';

/// Model data satu destinasi wisata di section Rekomendasi Wisata.
class WisataItemModel {
  final String id;
  final String title;
  final String subtitle;
  final String locationLabel;
  final String description;
  final String imageAsset;
  final bool isBestseller;
  final double? lat;
  final double? lng;

  const WisataItemModel({
    this.id = '',
    required this.title,
    this.subtitle = '',
    this.locationLabel = '',
    required this.description,
    required this.imageAsset,
    this.isBestseller = false,
    this.lat,
    this.lng,
  });

  factory WisataItemModel.fromDestination(TourismDestination d) =>
      WisataItemModel(
        id: d.id,
        title: d.title,
        subtitle: d.subtitle,
        locationLabel: d.locationLabel,
        description: d.description,
        imageAsset: d.imageUrl,
        isBestseller: d.isBestseller,
        lat: OrderLocation.validPoint(d.lat, d.lng) ? d.lat : null,
        lng: OrderLocation.validPoint(d.lat, d.lng) ? d.lng : null,
      );

  factory WisataItemModel.fromJson(Map<String, dynamic> json) =>
      WisataItemModel(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? json['name'] ?? '').toString(),
        subtitle: (json['subtitle'] ?? '').toString(),
        locationLabel: (json['location_label'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        imageAsset: (json['image_url'] ?? '').toString(),
        isBestseller: json['is_bestseller'] == true,
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
      );
}
