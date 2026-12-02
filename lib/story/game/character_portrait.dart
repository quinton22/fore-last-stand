import 'package:material_ui/material_ui.dart';

import 'sprites.dart';

/// A still of a character's front pose, for lists like the Bestiary. Falls
/// back to a plain swatch of [color] when the design has no sprite for [id].
class CharacterPortrait extends StatelessWidget {
  const CharacterPortrait({super.key, required this.id, required this.color, this.size = 40});

  final String id;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final sprite = CharacterSprite.of(id);
    if (sprite == null) return CircleAvatar(radius: size / 2, backgroundColor: color);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _PortraitPainter(sprite)),
    );
  }
}

class _PortraitPainter extends CustomPainter {
  _PortraitPainter(this.sprite);

  final CharacterSprite sprite;

  @override
  void paint(Canvas canvas, Size size) {
    final aspect = sprite.front.aspect;
    final w = aspect > 1 ? size.width / aspect : size.width;
    final h = w * aspect;
    SpritePainter.paint(canvas, sprite, SpriteFrame(), Offset(size.width / 2, size.height / 2 + h / 2), w * 0.92);
  }

  @override
  bool shouldRepaint(_PortraitPainter old) => old.sprite != sprite;
}
