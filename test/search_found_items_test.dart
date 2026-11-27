import 'package:campusfind_flutter/core/data/found_item_repository.dart';
import 'package:campusfind_flutter/features/reports/presentation/search_found_items_screen.dart';
import 'package:campusfind_flutter/features/reports/viewmodel/search_found_items_view_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/firestore_fakes.dart';
import 'support/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  final sampleDate = DateTime.utc(2026, 10, 15, 12, 0);

  Map<String, dynamic> itemData({
    required String title,
    required String category,
    required String location,
    String status = 'available',
    String description = 'Some details',
  }) => {
    'reporterUid': 'user-1',
    'title': title,
    'category': category,
    'locationName': location,
    'publicDescription': description,
    'status': status,
    'semesterId': '2026-2',
    'donationEligible': false,
    'donationStatus': 'none',
    'createdAt': Timestamp.fromDate(sampleDate),
  };

  group('SearchFoundItemsViewModel', () {
    test('loads items and extracts unique categories prepending All', () async {
      final database = FakeFirestore(
        documents: {
          'foundItems/item-1': itemData(
            title: 'Scientific calculator',
            category: 'electronics',
            location: 'ML Building',
          ),
          'foundItems/item-2': itemData(
            title: 'Black USB-C charger',
            category: 'electronics',
            location: 'Library',
          ),
          'foundItems/item-3': itemData(
            title: 'Blue water bottle',
            category: 'accessories',
            location: 'SD Building',
          ),
          'foundItems/item-4': itemData(
            title: 'Notebook',
            category: 'stationery',
            location: 'AU Building',
          ),
          'foundItems/item-5': itemData(
            title: 'Old item',
            category: 'electronics',
            location: 'ML',
            status: 'claimed',
          ),
        },
      );

      final viewModel = SearchFoundItemsViewModel(
        repository: FoundItemRepository(firestore: database),
      );

      await viewModel.loadItems();

      expect(viewModel.items.length, 4); // Only available items
      expect(viewModel.categories, containsAll(['All', 'Electronics', 'Accessories', 'Stationery']));
      expect(viewModel.selectedCategory, 'All');
    });

    test('filters items by search query matching title, description or location', () async {
      final database = FakeFirestore(
        documents: {
          'foundItems/item-1': itemData(
            title: 'Scientific calculator',
            category: 'electronics',
            location: 'ML Building',
            description: 'Casio fx-991',
          ),
          'foundItems/item-2': itemData(
            title: 'Black USB-C charger',
            category: 'electronics',
            location: 'Library',
            description: 'Apple 20W charger',
          ),
          'foundItems/item-3': itemData(
            title: 'Blue bottle',
            category: 'accessories',
            location: 'SD Building',
            description: 'Hydro Flask with stickers',
          ),
        },
      );

      final viewModel = SearchFoundItemsViewModel(
        repository: FoundItemRepository(firestore: database),
      );

      await viewModel.loadItems();

      // Query matching title
      viewModel.setSearchQuery('calculator');
      expect(viewModel.items.length, 1);
      expect(viewModel.items.first.title, 'Scientific calculator');

      // Query matching description
      viewModel.setSearchQuery('Casio');
      expect(viewModel.items.length, 1);

      // Query matching location
      viewModel.setSearchQuery('library');
      expect(viewModel.items.length, 1);
      expect(viewModel.items.first.title, 'Black USB-C charger');

      // Clear query
      viewModel.setSearchQuery('');
      expect(viewModel.items.length, 3);
    });

    test('filters items by category selection', () async {
      final database = FakeFirestore(
        documents: {
          'foundItems/item-1': itemData(
            title: 'Scientific calculator',
            category: 'electronics',
            location: 'ML Building',
          ),
          'foundItems/item-2': itemData(
            title: 'Black USB-C charger',
            category: 'electronics',
            location: 'Library',
          ),
          'foundItems/item-3': itemData(
            title: 'Blue bottle',
            category: 'accessories',
            location: 'SD Building',
          ),
        },
      );

      final viewModel = SearchFoundItemsViewModel(
        repository: FoundItemRepository(firestore: database),
      );

      await viewModel.loadItems();

      viewModel.selectCategory('Accessories');
      expect(viewModel.items.length, 1);
      expect(viewModel.items.first.title, 'Blue bottle');

      viewModel.selectCategory('Electronics');
      expect(viewModel.items.length, 2);

      viewModel.selectCategory('All');
      expect(viewModel.items.length, 3);
    });
  });

  group('SearchFoundItemsScreen Widget', () {
    testWidgets('renders header, search bar, category pills, and item cards', (tester) async {
      final database = FakeFirestore(
        documents: {
          'foundItems/item-1': itemData(
            title: 'Scientific calculator',
            category: 'electronics',
            location: 'ML Building',
            description: 'Grey Casio calculator',
          ),
          'foundItems/item-2': itemData(
            title: 'Black USB-C charger',
            category: 'electronics',
            location: 'Library',
          ),
          'foundItems/item-3': itemData(
            title: 'Blue bottle',
            category: 'accessories',
            location: 'SD Building',
          ),
        },
      );

      final viewModel = SearchFoundItemsViewModel(
        repository: FoundItemRepository(firestore: database),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SearchFoundItemsScreen(viewModel: viewModel),
        ),
      );

      await tester.pumpAndSettle();

      // Header checks
      expect(find.text('Found items'), findsOneWidget);
      expect(find.text('Search before visiting the office'), findsOneWidget);

      // Search bar check
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Search by item or keyword'), findsOneWidget);

      // Category pills check
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Electronics'), findsOneWidget);
      expect(find.text('Accessories'), findsOneWidget);

      // Items list check
      expect(find.text('Scientific calculator'), findsOneWidget);
      expect(find.text('Black USB-C charger'), findsOneWidget);
      expect(find.text('Blue bottle'), findsOneWidget);
      expect(find.text('View details'), findsNWidgets(3));

      // Filter by category tap
      await tester.tap(find.text('Accessories'));
      await tester.pumpAndSettle();

      expect(find.text('Blue bottle'), findsOneWidget);
      expect(find.text('Scientific calculator'), findsNothing);

      // Search field input
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'flask');
      await tester.pumpAndSettle();

      expect(find.text('No items found'), findsOneWidget);

      // View details modal bottom sheet
      await tester.tap(find.text('All'));
      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();

      await tester.tap(find.text('View details').first);
      await tester.pumpAndSettle();

      expect(find.text('Description'), findsOneWidget);
      expect(find.text('Grey Casio calculator'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      // Close modal
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.text('Close'), findsNothing);
    });

    test('multithreading: computeFilteredFoundItems and worker filter correctly in background', () async {
      final database = FakeFirestore(
        documents: {
          'foundItems/item-1': itemData(
            title: 'Scientific calculator',
            category: 'electronics',
            location: 'ML Building',
          ),
          'foundItems/item-2': itemData(
            title: 'Blue water bottle',
            category: 'accessories',
            location: 'SD Building',
          ),
        },
      );

      bool workerCalled = false;
      final viewModel = SearchFoundItemsViewModel(
        repository: FoundItemRepository(firestore: database),
        filterWorker: (params) async {
          workerCalled = true;
          return computeFilteredFoundItems(params);
        },
      );

      await viewModel.loadItems();
      expect(workerCalled, isTrue);
      expect(viewModel.items.length, 2);

      workerCalled = false;
      await viewModel.selectCategory('Accessories');
      expect(workerCalled, isTrue);
      expect(viewModel.items.single.title, 'Blue water bottle');
    });
  });
}
