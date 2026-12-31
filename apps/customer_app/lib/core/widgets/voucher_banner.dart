import 'package:flutter/material.dart';

typedef VoucherData = Map<String, dynamic>;

String voucherRp(int amount) =>
    'Rp ${amount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.')}';

class VoucherBanner extends StatelessWidget {
  const VoucherBanner(
    this.data, {
    super.key,
    required this.resolve,
    this.onTap,
  });
  final VoucherData data;
  final String Function(String) resolve;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final url = data['banner_url'] as String? ?? '';
    final percent = data['percentage'] == true;
    final minimum = data['minimum'] as int;
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 118),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xff5532e9),
                  Color(0xff6b48fc),
                  Color(0xff9f88fd),
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor: .38,
                      heightFactor: 1,
                      child: url.isEmpty
                          ? const Icon(
                              Icons.local_activity_outlined,
                              size: 68,
                              color: Colors.white38,
                            )
                          : Image.network(
                              resolve(url),
                              fit: BoxFit.cover,
                              errorBuilder: (_, e, st) => const Icon(
                                Icons.local_activity_outlined,
                                color: Colors.white,
                                size: 50,
                              ),
                            ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xff5532e9),
                          const Color(0xff5532e9).withValues(alpha: .94),
                          Colors.transparent,
                        ],
                        stops: const [0, .56, 1],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: FractionallySizedBox(
                    widthFactor: .72,
                    alignment: Alignment.centerLeft,
                    child: DefaultTextStyle(
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        height: 1.35,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data['title'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              percent
                                  ? 'Diskon ${data['amount']}%'
                                  : 'Hemat ${voucherRp(data['amount'])}',
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (percent)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('Maks. ${voucherRp(data['cap'])}'),
                            ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              minimum == 0
                                  ? 'Tanpa minimum'
                                  : 'Min. belanja ${voucherRp(minimum)}',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class VoucherSlides extends StatefulWidget {
  const VoucherSlides(
    this.entries, {
    required this.resolve,
    required this.onTap,
    super.key,
  });
  final List<VoucherData> entries;
  final String Function(String) resolve;
  final ValueChanged<VoucherData> onTap;
  @override
  State<VoucherSlides> createState() => _VoucherSlidesState();
}

class _VoucherSlidesState extends State<VoucherSlides> {
  final controller = PageController(viewportFraction: .92);
  int current = 0;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    Widget ticket(VoucherData v) =>
        VoucherBanner(v, resolve: widget.resolve, onTap: () => widget.onTap(v));
    if (entries.isEmpty) return const SizedBox.shrink();
    if (entries.length == 1) return ticket(entries.first);
    return Column(
      children: [
        SizedBox(
          height: 36 + MediaQuery.textScalerOf(context).scale(108),
          child: PageView.builder(
            controller: controller,
            padEnds: false,
            itemCount: entries.length,
            onPageChanged: (i) => setState(() => current = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ticket(entries[i]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 5,
          children: List.generate(
            entries.length,
            (i) => Container(
              height: 6,
              width: i == current ? 16 : 6,
              decoration: BoxDecoration(
                color: i == current
                    ? const Color(0xff6b48fc)
                    : const Color(0xffebe7fd),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
