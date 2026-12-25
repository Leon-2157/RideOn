import 'package:flutter/material.dart';

import '../../../../core/services/customer_environment.dart';
import '../../../../core/services/customer_push_service.dart';
import '../../../main/presentation/pages/main_screen.dart';

void openCustomerHome(BuildContext context) {
  if (CustomerEnvironment.firebase) CustomerPushService.instance.start();
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const MainScreen()),
    (_) => false,
  );
}

void showGoogleFailure(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        CustomerEnvironment.firebase
            ? 'Tidak dapat masuk dengan Google. Coba lagi atau masuk dengan email atau nomor WhatsApp.'
            : 'Masuk dengan Google belum tersedia. Gunakan email atau nomor WhatsApp.',
      ),
      backgroundColor: Colors.red,
    ),
  );
}
