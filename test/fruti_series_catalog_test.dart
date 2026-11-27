import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/data/catalog_item.dart';
import 'package:streaming_app/data/fruti_series_catalog.dart';
import 'package:streaming_app/state/app_state.dart';
import 'package:streaming_app/widgets/catalog_artwork.dart';

void main() {
  test('keeps the ten illustrated 2026 series and the Cocardo artwork',
      () {
    expect(frutiSeriesCatalog, hasLength(10));
    expect(
      sampleCatalog
          .singleWhere((item) => item.title == 'Cocardo y sus helados')
          .posterUrl,
      'assets/series/cocardo.jpg',
    );

    expect(frutiSeriesCatalog.every((item) => item.posterUrl.isNotEmpty && item.year == 2026), isTrue);
    final state = AppState();
    expect(
      state.catalog.map((item) => item.title),
      contains('La Rosa de Frutilupe'),
    );
    expect(
      state.catalog.map((item) => item.title),
      isNot(contains('Amor prohibido en el supermercado')),
    );
    state.dispose();
  });

  testWidgets('shows an original titled cover when poster URL is missing',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: SizedBox(
        width: 140,
        height: 210,
        child: CatalogArtwork(url: '', title: 'La Rosa de Frutilupe'),
      ),
    ));

    expect(find.text('FRUTISERIE'), findsOneWidget);
    expect(find.text('La Rosa de Frutilupe'), findsOneWidget);
  });
}
