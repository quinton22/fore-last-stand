import 'dart:math' as math;
import 'dart:ui';

part 'sprite_data.dart';

/// One filled polygon of a design pose: an ARGB color and flat x, y pairs.
class _P {
  const _P(this.color, this.pts);
  final int color;
  final List<double> pts;
}

/// A character's two poses from the design: facing the camera and side-on.
/// Side poses face left.
class _SpriteDef {
  const _SpriteDef({required this.front, required this.side});
  final List<_P> front;
  final List<_P> side;
}

/// What a polygon is, so it can move on its own.
enum SpritePart { body, footA, footB, wing, head, tail, spark, puddle, spikes, dirt, tool, jaw }

/// Part roles per polygon, one letter each, for the front and side poses:
/// A/B feet in alternating step groups, W wing, H head, T tail, S spark or
/// glow, P water puddle (shown only around a submerge), K spikes that stay
/// above water, D dirt mound (never bobs), R held tool, J lower jaw.
const Map<String, (String, String)> _roles = {
  'goose': ('WWAB.HHH', '..HHA'),
  'raccoon': ('........', 'TT.....'),
  'gator': ('AB........J', 'T...J..AB'),
  'crow': ('WW..', '.W...'),
  'squirrel': ('TT.......S', 'TT....S'),
  'boar': ('..AB......', '.....AB'),
  'skunk': ('.......SS', 'TT....S'),
  'coyote': ('..ABAB.....', 'T....AB'),
  'coyote_pup': ('..ABAB....', 'T...AB'),
  'goose_king': ('WWAB....HHH', '..HH.HA'),
  'alpha_gator': ('PABKKK.........', '.....KKKABP'),
  'mutant_groundhog': ('...........ABD', '.........AD'),
  'grizzly_greenskeeper': ('....AB........RR', '..AB......RR'),
};

SpritePart _part(String code) => switch (code) {
  'A' => SpritePart.footA,
  'B' => SpritePart.footB,
  'W' => SpritePart.wing,
  'H' => SpritePart.head,
  'T' => SpritePart.tail,
  'S' => SpritePart.spark,
  'P' => SpritePart.puddle,
  'K' => SpritePart.spikes,
  'D' => SpritePart.dirt,
  'R' => SpritePart.tool,
  'J' => SpritePart.jaw,
  _ => SpritePart.body,
};

class _Poly {
  _Poly(this.path, this.color, this.part, this.centroid, this.pivot);
  final Path path;
  final Color color;
  final SpritePart part;
  final Offset centroid;

  /// Where a wing or tail hinges: its point nearest the body's middle.
  final Offset pivot;
}

/// One pose, built into paths once.
class SpritePose {
  SpritePose._(this._polys, this.bounds, this.toolPivot);

  final List<_Poly> _polys;

  /// Bounds of everything but the puddle, in design units.
  final Rect bounds;
  final Offset toolPivot;

  /// Height over width, for placing bars and crowns.
  double get aspect => bounds.height / bounds.width;

  factory SpritePose._build(List<_P> src, String roles) {
    assert(roles.isEmpty || roles.length == src.length, 'one role letter per polygon');
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    final parts = [for (var i = 0; i < src.length; i++) _part(i < roles.length ? roles[i] : '.')];
    for (var i = 0; i < src.length; i++) {
      if (parts[i] == SpritePart.puddle) continue;
      final p = src[i].pts;
      for (var k = 0; k < p.length; k += 2) {
        l = math.min(l, p[k]);
        r = math.max(r, p[k]);
        t = math.min(t, p[k + 1]);
        b = math.max(b, p[k + 1]);
      }
    }
    final bounds = Rect.fromLTRB(l, t, r, b);
    final mid = bounds.center;
    final polys = <_Poly>[];
    var tl = double.infinity, tt = double.infinity, tr = -double.infinity, tb = -double.infinity;
    for (var i = 0; i < src.length; i++) {
      final p = src[i].pts;
      final path = Path()..moveTo(p[0], p[1]);
      var cx = 0.0, cy = 0.0;
      var pivot = Offset(p[0], p[1]);
      for (var k = 0; k < p.length; k += 2) {
        if (k > 0) path.lineTo(p[k], p[k + 1]);
        cx += p[k];
        cy += p[k + 1];
        final o = Offset(p[k], p[k + 1]);
        if ((o - mid).distanceSquared < (pivot - mid).distanceSquared) pivot = o;
        if (parts[i] == SpritePart.tool) {
          tl = math.min(tl, p[k]);
          tr = math.max(tr, p[k]);
          tt = math.min(tt, p[k + 1]);
          tb = math.max(tb, p[k + 1]);
        }
      }
      path.close();
      final n = p.length / 2;
      polys.add(_Poly(path, Color(src[i].color), parts[i], Offset(cx / n, cy / n), pivot));
    }
    final toolPivot = tl.isFinite ? Offset((tl + tr) / 2, tt + (tb - tt) * 0.65) : mid;
    return SpritePose._(polys, bounds, toolPivot);
  }
}

/// A character drawn from the low-poly design: a front and a side pose.
class CharacterSprite {
  CharacterSprite._(this.front, this.side);

  final SpritePose front;
  final SpritePose side;

  static final Map<String, CharacterSprite?> _cache = {};

  /// The sprite for an enemy or boss id, or null when the design has none.
  static CharacterSprite? of(String id) => _cache.putIfAbsent(id, () {
    final d = _spriteDefs[id];
    if (d == null) return null;
    final roles = _roles[id] ?? ('', '');
    return CharacterSprite._(SpritePose._build(d.front, roles.$1), SpritePose._build(d.side, roles.$2));
  });

  static bool has(String id) => _spriteDefs.containsKey(id);

  SpritePose pose(bool side) => side ? this.side : front;
}

/// How to draw one frame. Motion amounts are in design units (a pose is about
/// 100 wide) or radians; 0 leaves a part as drawn.
class SpriteFrame {
  bool side = false;

  /// Mirror a side pose so it faces right.
  bool flip = false;

  /// Walk cycle phase in radians and step size 0-1.
  double walk = 0;
  double stride = 0;

  /// Whole-body lift, lean (radians, about the feet) and squash (1 = none).
  double bob = 0;
  double lean = 0;
  double squashX = 1;
  double squashY = 1;

  /// Wing flap -1..1, head lift (up) and thrust (forward), tail wag (radians),
  /// spark pulse 0-1, jaw drop, tool raise 0-1.
  double flap = 0;
  double headUp = 0;
  double headForward = 0;
  double tail = 0;
  double spark = 0;
  double jaw = 0;
  double tool = 0;

  /// Everything white (a hit) or tinted toward [tint] by [tintAmount].
  bool flash = false;
  Color? tint;
  double tintAmount = 0;

  /// Show the water puddle (P parts), or show only the puddle and spikes.
  bool puddle = false;
  bool submerged = false;

  /// How much of the body shows above the ground line, 0-1 (rising out of water).
  double reveal = 1;
}

/// Paints [CharacterSprite] poses: a dark outline pass, then the fills.
class SpritePainter {
  static const Color outlineColor = Color(0xFF10151F);
  static final Paint _outline = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 7
    ..strokeJoin = StrokeJoin.round
    ..color = outlineColor;
  static final Paint _fill = Paint()..style = PaintingStyle.fill;

  /// Draws [sprite] with its feet at [feet], [width] logical px wide.
  static void paint(Canvas canvas, CharacterSprite sprite, SpriteFrame f, Offset feet, double width) {
    final pose = sprite.pose(f.side);
    final b = pose.bounds;
    final s = width / b.width;
    canvas.save();
    canvas.translate(feet.dx, feet.dy);
    canvas.scale(f.flip ? -s : s, s);
    canvas.translate(-b.center.dx, -b.bottom);
    final foot = Offset(b.center.dx, b.bottom);
    if (f.reveal < 1) {
      canvas.clipRect(Rect.fromLTRB(b.left - 40, b.top - 60, b.right + 40, b.bottom + 4));
    }
    for (final outline in [true, false]) {
      for (final p in pose._polys) {
        if (f.submerged && p.part != SpritePart.puddle && p.part != SpritePart.spikes) continue;
        if (p.part == SpritePart.puddle && !f.puddle && !f.submerged) continue;
        final ground = p.part == SpritePart.puddle || p.part == SpritePart.dirt;
        canvas.save();
        if (!ground) {
          if (f.submerged) {
            canvas.translate(0, b.height * 0.42);
          } else {
            canvas.translate(0, -f.bob + b.height * (1 - f.reveal));
            if (f.lean != 0 || f.squashX != 1 || f.squashY != 1) {
              canvas.translate(foot.dx, foot.dy);
              canvas.rotate(f.lean);
              canvas.scale(f.squashX, f.squashY);
              canvas.translate(-foot.dx, -foot.dy);
            }
            _partMotion(canvas, p, f, pose);
          }
        }
        if (outline) {
          canvas.drawPath(p.path, _outline);
        } else {
          var c = p.color;
          if (f.tint != null && f.tintAmount > 0) c = Color.lerp(c, f.tint, f.tintAmount)!;
          if (p.part == SpritePart.spark && f.spark > 0) c = Color.lerp(c, const Color(0xFFFFFFFF), f.spark * 0.6)!;
          if (f.flash && !ground) c = const Color(0xFFFFFFFF);
          _fill.color = c;
          canvas.drawPath(p.path, _fill);
        }
        canvas.restore();
      }
    }
    canvas.restore();
  }

  static void _partMotion(Canvas canvas, _Poly p, SpriteFrame f, SpritePose pose) {
    final mid = pose.bounds.center;
    switch (p.part) {
      case SpritePart.footA:
      case SpritePart.footB:
        if (f.stride <= 0) return;
        final ph = f.walk + (p.part == SpritePart.footB ? math.pi : 0);
        if (f.side) {
          canvas.translate(math.sin(ph) * 8 * f.stride, -math.max(0, math.cos(ph)) * 6 * f.stride);
        } else {
          canvas.translate(0, -math.max(0, math.sin(ph)) * 9 * f.stride);
        }
      case SpritePart.wing:
        if (f.flap == 0) return;
        final dir = p.centroid.dx < mid.dx ? -1.0 : 1.0;
        canvas.translate(p.pivot.dx, p.pivot.dy);
        canvas.rotate(f.side ? f.flap * 0.5 : dir * f.flap * 0.55);
        canvas.translate(-p.pivot.dx, -p.pivot.dy);
      case SpritePart.head:
        // Side poses face left, so forward is -x.
        canvas.translate(f.side ? -f.headForward * 7 : 0, -f.headUp * 7 + (f.side ? 0 : f.headForward * 3));
      case SpritePart.tail:
        if (f.tail == 0) return;
        canvas.translate(p.pivot.dx, p.pivot.dy);
        canvas.rotate(f.tail);
        canvas.translate(-p.pivot.dx, -p.pivot.dy);
      case SpritePart.spark:
        if (f.spark == 0) return;
        final k = 1 + f.spark * 0.45;
        canvas.translate(p.centroid.dx, p.centroid.dy);
        canvas.scale(k, k);
        canvas.translate(-p.centroid.dx, -p.centroid.dy);
      case SpritePart.jaw:
        canvas.translate(0, f.jaw * 7);
      case SpritePart.tool:
        if (f.tool == 0) return;
        final t = pose.toolPivot;
        canvas.translate(0, -f.tool * 12);
        canvas.translate(t.dx, t.dy);
        canvas.rotate(-f.tool * 0.5);
        canvas.translate(-t.dx, -t.dy);
      case SpritePart.body:
      case SpritePart.puddle:
      case SpritePart.spikes:
      case SpritePart.dirt:
        return;
    }
  }
}
