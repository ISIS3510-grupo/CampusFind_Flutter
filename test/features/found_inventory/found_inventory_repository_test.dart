import 'package:campusfind_flutter/features/found_inventory/data/firestore_found_inventory_repository.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_cache.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/firestore_fakes.dart';

void main() {
  test(
    'cache aside avoids repeated item reads; refresh fetches server data',
    () async {
      final firestore = FakeFirestore(
        documents: {
          'foundItems/one': {
            ...foundItemData(),
            'privateOwnershipDetail': 'must never be cached',
          },
          'foundItemPrivate/one': {
            'privateOwnershipDetail': 'Scratch near screen',
          },
        },
      );
      final repository = FirestoreFoundInventoryRepository(
        firestore: firestore,
        cache: FoundInventoryCache(),
      );

      expect((await repository.getById('one'))!.title, 'Black Calculator');
      expect(firestore.documentReads, ['foundItems/one']);
      expect(firestore.documentReadOptions.single!.source, Source.server);
      firestore.documents['foundItems/one']!['title'] = 'Updated calculator';
      expect((await repository.getById('one'))!.title, 'Black Calculator');
      expect(firestore.documentReads, ['foundItems/one']);

      expect(
        await repository.getPrivateOwnershipDetail('one'),
        'Scratch near screen',
      );
      expect(
        await repository.getPrivateOwnershipDetail('one'),
        'Scratch near screen',
      );
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItemPrivate/one')
            .length,
        2,
      );
      expect(repository.getCached('one')!.title, 'Black Calculator');

      expect(
        (await repository.getById('one', refresh: true))!.title,
        'Updated calculator',
      );
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItems/one')
            .length,
        2,
      );
      repository.invalidate('one');
      await repository.getById('one');
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItems/one')
            .length,
        3,
      );
    },
  );
}
