import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/models/card_design.dart';
import 'package:lifeos/features/collection_studio/models/collection_category.dart';
import 'package:lifeos/features/collection_studio/models/collection_item.dart';
import 'package:lifeos/features/collection_studio/widgets/card_renderer.dart';
import 'package:lifeos/features/collection_studio/widgets/item_card.dart';
import 'package:lifeos/theme/app_theme.dart';

void main() {
  final category = CollectionCategory(
    id: 'movie',
    name: 'সিনেমা',
    iconKey: 'movie',
    colorValue: 0xFFFF3B5C,
  );

  testWidgets('a missing cover file degrades to a placeholder', (tester) async {
    final item = CollectionItem(
      id: 'missing-cover',
      categoryId: 'movie',
      title: 'হারানো ছবি',
      coverImagePath: r'C:\does\not\exist\cover.jpg',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.obsidian]),
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 270,
            child: CollectionItemCard(item: item, category: category),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('হারানো ছবি'), findsWidgets);
  });

  testWidgets('a card design with a missing image layer still renders',
      (tester) async {
    final design = CardDesign(
      id: 'missing-layer',
      name: 'টেস্ট কার্ড',
      layers: <CardLayer>[
        CardLayer.image(
          id: 'cover',
          name: 'কভার',
          imagePath: r'C:\does\not\exist\poster.jpg',
          bind: 'cover',
          width: 360,
          height: 540,
        ),
        CardLayer.text(
          id: 'title',
          name: 'শিরোনাম',
          text: 'বিকল্প শিরোনাম',
          bind: 'title',
          y: 430,
          width: 300,
        ),
      ],
    );
    final item = CollectionItem(
      id: 'item',
      categoryId: 'movie',
      title: 'আসল শিরোনাম',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 270,
            child: CardRenderer(design: design, item: item, category: category),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('আসল শিরোনাম'), findsOneWidget);
  });
}
