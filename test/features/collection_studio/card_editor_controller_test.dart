import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/editor/card_editor_controller.dart';
import 'package:lifeos/features/collection_studio/models/card_design.dart';

void main() {
  CardDesign emptyDesign() =>
      CardDesign(id: 'design', name: 'টেস্ট', background: 0xFF000000);

  test('adding a layer creates an undo step', () {
    final controller = CardEditorController(emptyDesign());

    controller.addLayer(controller.newTextLayer());

    expect(controller.design.layers, hasLength(1));
    expect(controller.canUndo, isTrue);
    expect(controller.dirty, isTrue);

    controller.undo();
    expect(controller.design.layers, isEmpty);
    expect(controller.canRedo, isTrue);

    controller.redo();
    expect(controller.design.layers, hasLength(1));
  });

  test('layer edits are undoable', () {
    final controller = CardEditorController(emptyDesign());
    final layer = controller.newTextLayer();
    controller.addLayer(layer);

    controller.updateLayer(layer.copyWith(text: 'নতুন লেখা'));
    expect(controller.design.layers.single.text, 'নতুন লেখা');

    controller.undo();
    expect(controller.design.layers.single.text, isNot('নতুন লেখা'));
  });

  test('continuous gestures collapse into one undo step', () {
    final controller = CardEditorController(emptyDesign());
    final layer = controller.newTextLayer();
    controller.addLayer(layer);
    final undoStepsBefore = controller.canUndo;

    controller.beginContinuous();
    controller.applyDuringGesture(layer.copyWith(x: 10));
    controller.applyDuringGesture(layer.copyWith(x: 20));
    controller.applyDuringGesture(layer.copyWith(x: 30));
    controller.endContinuous();

    expect(controller.design.layers.single.x, 30);
    expect(undoStepsBefore, isTrue);

    controller.undo();
    expect(controller.design.layers.single.x, layer.x);
  });

  test('duplicate, reorder and delete keep the layer list consistent', () {
    final controller = CardEditorController(emptyDesign());
    final first = controller.newTextLayer();
    final second = controller.newSubtitleLayer();
    controller.addLayer(first);
    controller.addLayer(second);

    controller.duplicateLayer(first.id);
    expect(controller.design.layers, hasLength(3));

    controller.moveLayer(0, 2);
    expect(controller.design.layers.last.id, first.id);

    controller.removeLayer(first.id);
    expect(
      controller.design.layers.where((l) => l.id == first.id),
      isEmpty,
    );
    expect(controller.design.layers, hasLength(2));
  });

  test('background and gradient edits are recorded', () {
    final controller = CardEditorController(emptyDesign());

    controller.setBackgroundColor(0xFF112233);
    expect(controller.design.background, 0xFF112233);

    controller.setGradient(0xFFD90429, 0xFF0A0E14, angle: 90);
    expect(controller.design.gradientStart, 0xFFD90429);
    expect(controller.design.gradientEnd, 0xFF0A0E14);
    expect(controller.design.gradientAngle, 90);

    controller.undo();
    expect(controller.design.gradientStart, isNull);
  });

  test('replaceDesign is one undoable step (AI drafts)', () {
    final controller = CardEditorController(emptyDesign());
    final ai = CardDesign(
      id: 'ai',
      name: 'AI',
      layers: <CardLayer>[
        CardLayer.text(id: 'ai-title', name: 'শিরোনাম', text: 'AI', bind: 'title'),
      ],
    );

    controller.replaceDesign(ai);
    expect(controller.design.id, 'ai');

    controller.undo();
    expect(controller.design.id, 'design');
  });

  test('undo history is capped for low-end memory budgets', () {
    final controller = CardEditorController(emptyDesign());
    for (var i = 0; i < 60; i++) {
      controller.setBackgroundColor(0xFF000000 + i);
    }

    var undoCount = 0;
    while (controller.canUndo) {
      controller.undo();
      undoCount++;
      if (undoCount > 100) fail('undo history should be capped');
    }
    expect(undoCount, lessThanOrEqualTo(40));
  });
}
