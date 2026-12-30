import 'package:driver_app/models/order_model.dart';

const foodOrder = OrderModel(
  id: 'food-test',
  orderCode: 'I2E4S68',
  pickupPin: '4092',
  serviceType: 'FLEX_FOOD',
  status: 'DRIVER_ASSIGNED',
  customerName: 'Fikri',
  customerPhone: '',
  pickupAddress: 'Waroeng Bamboe',
  storeName: 'Waroeng Bamboe',
  deliveryAddress: 'Jl. Dumai, ARUN No. 101',
  driverNetEarning: 15000,
  driverCommission: 0,
  deliveryFee: 15000,
  distanceKm: 4.2,
  subtotal: 168000,
  totalPrice: 183000,
  createdAt: '5 Okt 2026 13:02 WIB',
  items: [
    OrderItem(name: 'Nasi Goreng Spesial (1 pedas, 1 tidak)', qty: 2, price: 60000),
    OrderItem(name: 'Nasi Goreng telur (pedas )', qty: 1, price: 48000),
  ],
);
