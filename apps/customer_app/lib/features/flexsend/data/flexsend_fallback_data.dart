import '../presentation/modules/models/flexsend_item_model.dart';

class FlexSendFallbackData {
  static List<FlexSendLocation> initialLocations() => [
        FlexSendLocation(
          name: 'Pasar Tradisional Terdekat',
          address: 'Pusat Pasar Bahan Segar & Sembako',
          items: [
            FlexSendItem(
              name: 'Daging Sapi (1 kg)',
              qty: 1,
              price: 120000,
              notes: 'Potong rendang',
            ),
            FlexSendItem(
              name: 'Cabai Merah (1/2 kg)',
              qty: 1,
              price: 20000,
              notes: 'Pilih yang segar',
            ),
            FlexSendItem(
              name: 'Bawang Merah (1/4 kg)',
              qty: 1,
              price: 10000,
            ),
            FlexSendItem(
              name: 'Santan Instan (2 bks)',
              qty: 2,
              price: 6000,
            ),
          ],
        ),
        FlexSendLocation(
          name: 'Apotek Kimia Farma',
          address: 'Jl. Perdagangan No. 8',
          items: [
            FlexSendItem(
              name: 'Minyak Kayu Putih 120ml (1 btl)',
              qty: 1,
              price: 25000,
            ),
          ],
        ),
      ];
}

