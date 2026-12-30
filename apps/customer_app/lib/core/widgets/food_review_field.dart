import 'package:flutter/material.dart';

class FoodReviewField extends StatelessWidget {
  const FoodReviewField({super.key, required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    onChanged: onChanged,
    maxLength: 300,
    maxLines: 3,
    minLines: 1,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(
      labelText: 'Komentar makanan (opsional)',
      helperText: 'Tampil publik tanpa nama di menu pesanan ini.',
      helperMaxLines: 3,
      border: OutlineInputBorder(),
    ),
  );
}
