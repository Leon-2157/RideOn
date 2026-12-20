import 'package:flutter/material.dart';
import 'package:rideon/core/constants/app_assets.dart';

class FavoritFallbackData {
  static List<Map<String, dynamic>> foodItems() => [
        {
          'title': 'Kebab Turki',
          'desc': 'Daging kebab rempah gurih',
          'resto': 'Kebab Turki Istanbul',
          'price': 'Rp 37.000',
          'image': AppAssets.foodKebabTurki,
          'isFav': true,
        },
        {
          'title': 'Nasi Ayam Bakar',
          'desc': 'Ayam bakar madu kecap manis',
          'resto': 'Ayam Madu Solo Juara',
          'price': 'Rp 19.000',
          'image': AppAssets.foodNasiAyam,
          'isFav': true,
        },
        {
          'title': 'Rendang Si Ujang',
          'desc': 'Rendang khas padang otentik',
          'resto': 'Warung Padang Si Ujang',
          'price': 'Rp 48.000',
          'image': AppAssets.foodRendang,
          'isFav': true,
        },
        {
          'title': 'Bakso Urat',
          'desc': 'Bakso sapi urat mantap',
          'resto': 'Bakso Urat Pak De',
          'price': 'Rp 25.000',
          'image': AppAssets.foodBaksoUrat,
          'isFav': true,
        },
        {
          'title': 'Nasi Goreng',
          'desc': 'Nasi goreng telur mata sapi',
          'resto': 'Banku City Resto & Cafe',
          'price': 'Rp 10.000',
          'image': AppAssets.foodNasiGoreng,
          'isFav': true,
        },
        {
          'title': 'Bakso Bakar',
          'desc': 'Bakso bakar kecap pedas',
          'resto': 'Bakso Urat Pak De',
          'price': 'Rp 13.000',
          'image': AppAssets.foodBaksoBakar,
          'isFav': true,
        },
      ];

  static List<Map<String, dynamic>> drinkItems() => [
        {
          'title': 'Es Teh Manis',
          'desc': 'Teh melati segar aroma wangi',
          'resto': 'Banku City Resto & Cafe',
          'price': 'Rp 5.000',
          'image': AppAssets.foodNasiGoreng,
          'isFav': true,
        },
        {
          'title': 'Kopi Gula Aren',
          'desc': 'Espresso susu gula aren asli',
          'resto': 'Banku City Resto & Cafe',
          'price': 'Rp 18.000',
          'image': AppAssets.foodBaksoBakar,
          'isFav': true,
        },
      ];

  static List<Map<String, dynamic>> snackItems() => [
        {
          'title': 'Donat Gula Halus',
          'desc': 'Donat kentang empuk tabur gula',
          'resto': 'Banku City Resto & Cafe',
          'price': 'Rp 8.000',
          'image': AppAssets.foodBaksoBakar,
          'category': 'Cemilan',
          'isFav': true,
        },
      ];

  static List<Map<String, dynamic>> restaurants() => [
        {
          'name': 'Banku City Resto & Cafe',
          'category': 'Aneka Nasi, Bakso, Kebab',
          'rating': '4.9',
          'distance': '1.2 km',
          'duration': '15-20 mnt',
          'image': AppAssets.foodNasiGoreng,
          'badge': 'Super Partner',
          'isFav': true,
        },
        {
          'name': 'Warung Padang Si Ujang',
          'category': 'Rendang Khas Padang, Gulai',
          'rating': '4.8',
          'distance': '2.1 km',
          'duration': '20-25 mnt',
          'image': AppAssets.foodRendang,
          'badge': 'Super Partner',
          'isFav': true,
        },
        {
          'name': 'Bakso Urat Pak De',
          'category': 'Bakso Urat, Bakso Bakar, Mie',
          'rating': '4.9',
          'distance': '0.8 km',
          'duration': '10-15 mnt',
          'image': AppAssets.foodBaksoUrat,
          'badge': 'Terlaris',
          'isFav': true,
        },
      ];

  static List<Map<String, dynamic>> rideLocations() => [
        {
          'label': 'Rute Rumah - Kantor',
          'pickup': 'Titik Jemput Rumah',
          'destination': 'Lokasi Kantor Utama',
          'notes': 'Pagar hitam depan pos satpam',
          'estimate': 'Rp 14.000',
          'distance': '3.4 km',
          'isFav': true,
        },
      ];

  static List<Map<String, dynamic>> sendLocations() => [
        {
          'storeName': 'Pasar Tradisional Terdekat',
          'category': 'Sayur Segar, Daging & Bumbu',
          'address': 'Pusat Pasar Bahan Segar & Sembako',
          'itemsCount': '5 Barang langganan',
          'icon': Icons.shopping_basket_rounded,
          'isFav': true,
        },
      ];
}

