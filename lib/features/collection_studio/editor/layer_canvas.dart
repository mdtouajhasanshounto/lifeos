import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/collection_palette.dart';
import '../widgets/card_renderer.dart';
import 'card_editor_controller.dart';

/// Interactive preview of the card being edited.
///
/// The canvas keeps the design coordinate space (360x540 by default) and scales
/// it down to whatever room the screen has. Dragging and resizing therefore use
/// simple `delta / scale` maths and stay accurate on any screen size.
class LayerCanvas extends StatelessWidget {
  const LayerCanvas({
    super.key,
    required this.controller,
    this.item,
    this.category,
  });

  final CardEditorController controller;
  final CollectionItem? item;
  final CollectionCategory? category;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final design = controller.design;
        return LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : design.width;
            final availableHeight = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : design.height;
            final scale = math.min(
              (availableWidth - 8) / design.width,
              (availableHeight - 8) / design.height,
            );
            final safeScale = scale.isFinite && scale > 0 ? scale : 1.0;
            final width = design.width * safeScale;
            final height = design.height * safeScale;

            return Center(
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => controller.select(null),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: CollectionPalette.borderStrong,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: CardRenderer(
                            design: design,
                            item: item,
                            category: category,
                            selectedLayerId: controller.selectedLayerId,
                            showEmptyPlaceholders: true,
                          ),
                        ),
                      ),
                    ),
                    for (final layer in design.layers)
                      if (layer.visible)
                        _layerOverlay(layer, safeScale),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _layerOverlay(CardLayer layer, double scale) {
    final selected = controller.selectedLayerId == layer.id;
    final left = layer.x * scale;
    final top = layer.y * scale;
    final width = math.max(1, layer.width) * scale;
    final height = math.max(1, layer.height) * scale;

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Transform.rotate(
        angle: layer.rotation * math.pi / 180,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onTap: () => controller.select(layer.id),
                onPanStart: layer.locked
                    ? null
                    : (_) {
                        controller.select(layer.id);
                        controller.beginContinuous();
                      },
                onPanUpdate: layer.locked
                    ? null
                    : (details) {
                        final current =
                            controller.design.layerById(layer.id) ?? layer;
                        controller.applyDuringGesture(
                          current.copyWith(
                            x: current.x + details.delta.dx / scale,
                            y: current.y + details.delta.dy / scale,
                          ),
                        );
                      },
                onPanEnd: layer.locked ? null : (_) => controller.endContinuous(),
                onPanCancel:
                    layer.locked ? null : () => controller.endContinuous(),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: selected
                        ? Border.all(
                            color: CollectionPalette.accent,
                            width: 1.5,
                          )
                        : Border.all(color: Colors.transparent, width: 1.5),
                  ),
                ),
              ),
            ),
            if (selected && !layer.locked)
              Positioned(
                right: -12,
                bottom: -12,
                child: GestureDetector(
                  onPanStart: (_) => controller.beginContinuous(),
                  onPanUpdate: (details) {
                    final current =
                        controller.design.layerById(layer.id) ?? layer;
                    controller.applyDuringGesture(
                      current.copyWith(
                        width: math.max(16, current.width + details.delta.dx / scale),
                        height:
                            math.max(16, current.height + details.delta.dy / scale),
                      ),
                    );
                  },
                  onPanEnd: (_) => controller.endContinuous(),
                  onPanCancel: () => controller.endContinuous(),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: CollectionPalette.accent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: const Icon(
                      Icons.open_in_full_rounded,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
