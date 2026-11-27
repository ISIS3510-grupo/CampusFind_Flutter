import 'package:flutter/material.dart';

import '../../auth/data/auth_service.dart';
import '../data/firestore_found_inventory_repository.dart';
import '../domain/found_inventory_item.dart';
import '../domain/found_inventory_repository.dart';
import 'found_inventory_detail_screen.dart';

/// A small entry point from the current staff dashboard until inventory has
/// its own navigation screen. It reads real foundItems; it is not A04 or A06.
class FoundInventoryEntry extends StatelessWidget {
  const FoundInventoryEntry({
    super.key,
    this.authService = const AuthService(),
    this.repository,
  });

  final AuthService authService;
  final FoundInventoryRepository? repository;

  Future<List<FoundInventoryItem>> _load(
    FoundInventoryRepository source,
  ) async {
    final error = await authService.verifyAdminRole();
    if (error != null) throw StateError('Administrator access is required.');
    return source.listItems();
  }

  Future<void> _open(BuildContext context) async {
    final source = repository ?? FirestoreFoundInventoryRepository();
    final items = _load(source);
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: FutureBuilder<List<FoundInventoryItem>>(
            future: items,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Unable to load inventory. Check your connection and retry.',
                    ),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final records = snapshot.data!;
              if (records.isEmpty) {
                return const Center(
                  child: Text('No found items in inventory.'),
                );
              }
              return ListView(
                children: [
                  const ListTile(title: Text('Found inventory')),
                  for (final item in records)
                    ListTile(
                      title: Text(item.title),
                      subtitle: Text('${item.locationName} · ${item.status}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).pop(item.id),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (id == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FoundInventoryDetailScreen(itemId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => _open(context),
    icon: const Icon(Icons.inventory_2_outlined),
    label: const Text('Found inventory'),
  );
}
