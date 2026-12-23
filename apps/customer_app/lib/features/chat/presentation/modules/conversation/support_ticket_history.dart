import 'package:flutter/material.dart';

String ticketStatusLabel(Object? status) => switch (status) {
  'OPEN' => 'Terbuka',
  'IN_PROGRESS' => 'Diproses',
  'RESOLVED' => 'Selesai',
  'CLOSED' => 'Ditutup',
  _ => 'Status tidak diketahui',
};

class SupportTicketHistory extends StatelessWidget {
  final Future<List<Map<String, dynamic>>?> tickets;
  final VoidCallback onBack;
  final VoidCallback onReload;

  const SupportTicketHistory({
    super.key,
    required this.tickets,
    required this.onBack,
    required this.onReload,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: const Text('Tiket saya'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang tiket',
            onPressed: onReload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>?>(
        future: tickets,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data;
          if (rows == null) {
            return Center(
              child: TextButton(
                onPressed: onReload,
                child: const Text('Gagal memuat tiket. Coba lagi'),
              ),
            );
          }
          if (rows.isEmpty) return const Center(child: Text('Belum ada tiket'));
          return ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              final reply = (row['admin_reply'] as String).trim();
              return ListTile(
                title: SelectableText('Tiket #${row['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ticketStatusLabel(row['status'])),
                    Text(row['body'] as String),
                    Text(
                      reply.isEmpty
                          ? 'Belum ada balasan'
                          : 'Balasan admin: $reply',
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
