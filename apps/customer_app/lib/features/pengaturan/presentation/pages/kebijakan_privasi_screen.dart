import '../../../../core/services/customer_policy.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../modules/shared/sub_header_widget.dart';

class KebijakanPrivasiScreen extends StatelessWidget {
  const KebijakanPrivasiScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          buildSubHeader(context, 'Kebijakan Privasi & syarat'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(0xFFE2DCFE),
                    width: 1.2,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: Color(0xFFC7BCFE),
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Syarat & Privasi RideOn',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            CustomerPolicy.description,
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              color: const Color(0xFF4C4566),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Body Terms
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (CustomerPolicy.available)
                            for (final section
                                in CustomerPolicy.sections.entries) ...[
                              _buildSectionTitle(section.key),
                              for (final point in section.value)
                                _buildSectionBody(point),
                              const SizedBox(height: 16),
                            ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: GoogleFonts.roboto(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF17152B),
      ),
    );
  }

  Widget _buildSectionBody(String body) {
    return Padding(
      padding: const EdgeInsets.only(top: 4.0),
      child: Text(
        body,
        style: GoogleFonts.roboto(
          fontSize: 10.5,
          color: const Color(0xFF4C4566),
          height: 1.45,
        ),
      ),
    );
  }
}
