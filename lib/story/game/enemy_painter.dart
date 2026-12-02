import 'dart:math' as math;
import 'dart:ui';

import '../../sim/vec.dart';
import '../sim/layout.dart';
import '../sim/round_sim.dart';
import 'sprites.dart';

/// Per-enemy animation state the simulation does not keep: smoothed
/// velocity, facing, walk phase.
class _Vis {
  _Vis(this.e) : last = e.pos;

  final SEnemy e;
  V2 last;
  V2 vel = V2.zero;
  V2 facing = const V2(0, 1);
  bool side = false;
  bool flip = false;
  double walk = 0;
  double stride = 0;
  bool seen = true;
}

/// A killed enemy tipping over and fading.
class _Ghost {
  _Ghost(this.sprite, this.frame, this.feet, this.width, this.flier);

  final CharacterSprite sprite;
  final SpriteFrame frame;
  final Offset feet;
  final double width;
  final bool flier;
  double t = 0;
  static const double life = 0.4;
}

/// Draws enemies and bosses as animated low-poly sprites, with a pose or
/// overlay for each ability and status: honks, thefts, dives, fuses,
/// charges, gas, packs, submerging, tunnelling and traps.
class EnemyPainter {
  final Map<int, _Vis> _vis = {};
  final List<_Ghost> _ghosts = [];
  double _t = 0;

  /// Sprite width per unit of radius.
  static const double widthPerRadius = 2.3;

  static String spriteId(SEnemy e) => e.bossSpec?.id ?? e.spec.id;

  /// Whether [e] has a sprite (practice targets keep their plain shapes).
  static bool hasSprite(SEnemy e) => CharacterSprite.has(spriteId(e));

  void update(RoundSim sim, double dt) {
    _t += dt;
    for (final v in _vis.values) {
      v.seen = false;
    }
    for (final e in sim.enemies) {
      if (!e.alive) continue;
      final v = _vis.putIfAbsent(e.id, () => _Vis(e));
      v.seen = true;
      if (dt <= 0) continue;
      final inst = (e.pos - v.last) / dt;
      v.last = e.pos;
      final k = math.min(1.0, dt * 10);
      v.vel = v.vel + (inst - v.vel) * k;
      final speed = v.vel.length;
      V2? want;
      if (e.chargeDir != null) {
        want = e.chargeDir;
      } else if (speed > 4) {
        want = v.vel;
      } else if (e.attacking != null) {
        want = e.attacking!.pos - e.pos;
      } else if (e.atBall) {
        want = StoryLayout.golfer - e.pos;
      } else if (e.pauseTimer > 0) {
        want = StoryLayout.golfer - e.pos;
      }
      if (want != null && want.length > 0.01) v.facing = want.normalized();
      final f = v.facing;
      // Side-on when moving across or up the screen; face the camera when coming down it.
      if (v.side) {
        if (f.y > 0 && f.x.abs() < f.y * 0.45) v.side = false;
      } else {
        if (f.y < -0.2 || f.x.abs() > f.y * 0.85) v.side = true;
      }
      if (f.x.abs() > 0.15) v.flip = f.x > 0;
      final moving = speed > 4 && e.snareTimer <= 0;
      v.stride += ((moving ? (speed / 30).clamp(0.4, 1.0) : 0.0) - v.stride) * k;
      if (moving) v.walk += dt * math.min(24, speed / (e.radius * 0.5));
    }
    // Killed since last frame: leave a ghost.
    _vis.removeWhere((id, v) {
      if (v.seen) return false;
      final e = v.e;
      if (e.hp <= 0) {
        final sprite = CharacterSprite.of(spriteId(e));
        if (sprite != null) {
          final frame = SpriteFrame()
            ..side = v.side
            ..flip = v.flip;
          _ghosts.add(_Ghost(sprite, frame, _feet(e, sprite, v.side), e.radius * widthPerRadius, e.flier));
        }
      }
      return true;
    });
    for (final g in _ghosts) {
      g.t += dt;
    }
    _ghosts.removeWhere((g) => g.t >= _Ghost.life);
  }

  Offset _feet(SEnemy e, CharacterSprite s, bool side) {
    final w = e.radius * widthPerRadius;
    final h = w * s.pose(side).aspect;
    return Offset(e.pos.x, e.pos.y + h / 2 - (e.flier ? 12 : 0));
  }

  /// Draws enemies under the golfer layer: ghosts first, then the living.
  void paint(Canvas canvas, RoundSim sim) {
    for (final g in _ghosts) {
      _paintGhost(canvas, g);
    }
    // Lower on screen draws on top.
    final list = [
      for (final e in sim.enemies)
        if (e.alive && hasSprite(e)) e,
    ]..sort((a, b) => a.pos.y.compareTo(b.pos.y));
    for (final e in list) {
      final v = _vis[e.id] ?? _Vis(e);
      _paintEnemy(canvas, sim, e, v);
    }
  }

  void _paintGhost(Canvas canvas, _Ghost g) {
    final p = g.t / _Ghost.life;
    final f = g.frame
      ..flash = p < 0.25
      ..lean = (g.frame.flip ? 1 : -1) * p * 1.3
      ..squashY = 1 - p * 0.35
      ..squashX = 1 + p * 0.15
      ..bob = g.flier ? -p * 30 : 0;
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, 1 - p * p));
    SpritePainter.paint(canvas, g.sprite, f, g.feet, g.width);
    canvas.restore();
  }

  void _paintEnemy(Canvas canvas, RoundSim sim, SEnemy e, _Vis v) {
    final sprite = CharacterSprite.of(spriteId(e))!;
    final type = e.bossSpec?.ability.type ?? e.abilityType;
    final r = e.radius;
    final w = r * widthPerRadius;
    final f = SpriteFrame()
      ..side = v.side
      ..flip = v.flip
      ..walk = v.walk
      ..stride = v.stride
      ..bob = (math.sin(v.walk).abs() * 5 * v.stride)
      ..lean = v.side ? -0.05 * v.stride : math.sin(v.walk) * 0.07 * v.stride
      ..tail = math.sin(_t * 6 + e.id) * 0.12
      ..flash = e.hitFlash > 0;
    final feet0 = _feet(e, sprite, v.side);
    var feet = feet0;
    final h = w * sprite.pose(v.side).aspect;
    final c = Offset(e.pos.x, e.pos.y);

    // Spawn pop.
    if (e.age < 0.2 && !(e.spec.spawnFromWater)) {
      final k = 0.6 + 2 * e.age;
      f
        ..squashX = k
        ..squashY = k;
    }
    // Hit squash.
    if (e.hitFlash > 0) {
      f
        ..squashX = 1.12
        ..squashY = 0.88;
    }

    // Status tints.
    if (e.wetTimer > 0) {
      f
        ..tint = const Color(0xFF4FC3F7)
        ..tintAmount = 0.35;
    }
    if (e.slowTimer > 0 && !e.spec.immuneSlow) {
      f
        ..tint = const Color(0xFF81D4FA)
        ..tintAmount = math.max(f.tintAmount, 0.25);
    }
    if (e.burnTimer > 0) {
      f
        ..tint = const Color(0xFFFF7043)
        ..tintAmount = 0.2 + 0.1 * math.sin(_t * 20);
    }

    // Attack lunge: a quick jab toward the target just after each hit.
    final attackTarget = e.attacking?.pos ?? (e.atBall ? StoryLayout.golfer : null);
    if (attackTarget != null && v.vel.length < 6) {
      final interval = sim.rules.n(e.boss ? 'attack.bossInterval' : 'attack.interval');
      final since = interval - e.attackTimer;
      final jab = since >= 0 && since < 0.3 ? math.sin(since / 0.3 * math.pi) : 0.0;
      final d = (attackTarget - e.pos).normalized();
      feet = feet.translate(d.x * r * 0.45 * jab, d.y * r * 0.45 * jab);
      f
        ..headForward = jab
        ..jaw = jab
        ..lean = f.lean + (v.side ? -0.18 * jab : 0)
        ..walk = _t * 8
        ..stride = 0.3;
    }

    var warning = false;
    final flier = e.flier;

    // ---- abilities
    switch (type) {
      case 'honk':
        final every = e.spec.ability?.every ?? 6;
        if (e.abilityTimer < 0.7) {
          warning = true;
          f.headUp = -0.5 + math.sin(_t * 30) * 0.3;
          _dashedRing(canvas, c, (e.spec.ability?.radius ?? 80) * 0.45, const Color(0xFFFFEB3B), _t);
        } else if (e.age > 0.5 && e.abilityTimer > every - 0.45) {
          final p = (every - e.abilityTimer) / 0.45;
          f
            ..headUp = 1.2 * math.sin(p * math.pi)
            ..flap = math.sin(p * math.pi * 4)
            ..squashY = 1.08;
          _honkLines(canvas, Offset(c.dx, feet.dy - h), v, p);
        }
      case 'thief':
        if (e.stolen > 0) _coins(canvas, Offset(c.dx, feet.dy - h - 6), _t);
      case 'dive':
        f.flap = math.sin(_t * 16 + e.id);
        if (!e.dived && e.attacking == null) {
          final t = _nearestTower(sim, e.pos);
          if (t != null) {
            final d = t.pos.distanceTo(e.pos);
            if (d < 90) {
              // Wings tucked, nose down, dropping toward the tower.
              final k = 1 - d / 90;
              f
                ..flap = 0.6
                ..side = true
                ..lean = -0.6 * k
                ..squashX = 1.1;
              feet = feet.translate(0, 12 * k);
              _dashedRing(canvas, Offset(t.pos.x, t.pos.y), StoryLayout.towerRadius + 6, const Color(0xFFFFEB3B), _t);
            }
          }
        }
      case 'bomber':
        f.spark = 0.5 + 0.5 * math.sin(_t * 25);
        if (e.attacking != null || (e.pos.y > StoryLayout.teeBox.top - 80 && !e.atBall)) {
          warning = true;
          f
            ..tint = const Color(0xFFFF1744)
            ..tintAmount = 0.25 + 0.25 * math.sin(_t * 18)
            ..lean = f.lean + math.sin(_t * 40) * 0.06;
        }
      case 'charge':
        if (e.pauseTimer > 0) {
          warning = true;
          // Pawing the ground before the charge.
          final scrape = math.sin(_t * 26);
          f
            ..side = true
            ..walk = _t * 26
            ..stride = 0.6
            ..lean = 0.08;
          feet = feet.translate(scrape * 1.2, 0);
          final back = v.flip ? -1.0 : 1.0;
          _dust(canvas, feet.translate(back * w * 0.4, 0), _t, const Color(0xFF8D6E63));
        } else if (e.chargeDir != null) {
          f
            ..side = true
            ..lean = -0.14
            ..stride = 1
            ..walk = v.walk * 1.6
            ..headForward = 0.6;
          _speedLines(canvas, Offset(c.dx, feet.dy - h * 0.5), e.chargeDir!, w, _t);
          _dust(canvas, feet.translate(-e.chargeDir!.x * w * 0.5, 0), _t * 1.5, const Color(0xFF8D6E63));
        }
      case 'gas':
        f
          ..tail = 0.15 * math.sin(_t * 3)
          ..spark = 0.3 + 0.3 * math.sin(_t * 5 + e.id);
        if (e.attacking != null || e.atBall) {
          f
            ..tail = -0.35
            ..spark = 1;
        }
        _stink(canvas, Offset(c.dx, feet.dy - h * 0.9), _t + e.id * 0.13);
      case 'summon':
        if (e.abilityTimer < 1.2) {
          warning = true;
          f
            ..flap = math.sin(_t * 18)
            ..headUp = 0.6;
          _dashedRing(canvas, Offset(c.dx, feet.dy), w * 0.8, const Color(0xFFFFEB3B), _t, squash: 0.45);
        } else if (e.abilityTimer > (e.bossSpec!.ability.every - 0.5)) {
          f
            ..flap = math.sin(_t * 30)
            ..headUp = 1;
        }
      case 'submerge':
        if (e.submerged) {
          f.submerged = true;
          _ripples(canvas, Offset(c.dx, feet.dy - h * 0.05), w * 0.55, _t);
        } else if (e.abilityTimer < 1.2) {
          warning = true;
          f
            ..puddle = true
            ..squashY = 0.92 + 0.04 * math.sin(_t * 20);
          _ripples(canvas, Offset(c.dx, feet.dy - h * 0.05), w * 0.55, _t);
        }
      case 'disablePlots':
        final digger = e.bossSpec?.id == 'mutant_groundhog';
        if (e.abilityTimer < 1.2) {
          warning = true;
          if (digger) {
            f
              ..side = true
              ..lean = 0.25 + math.sin(_t * 30) * 0.08
              ..walk = _t * 30
              ..stride = 1;
            _dirtSpray(canvas, Offset(c.dx, feet.dy), v.flip, _t, w);
          } else {
            f
              ..tool = 0.6 + 0.4 * math.sin(_t * 10)
              ..lean = 0.06;
          }
        } else if (!digger && e.abilityTimer > (e.bossSpec?.ability.every ?? 10) - 0.4) {
          f.tool = -0.6;
        }
    }

    // Gators climb out of the water they spawn in.
    if (e.spec.spawnFromWater && e.age < 0.9) {
      f.reveal = (e.age / 0.9).clamp(0.05, 1.0);
      _ripples(canvas, Offset(c.dx, feet.dy), w * 0.5, _t);
    }

    // ---- ground marks under the sprite
    if (!f.submerged) {
      final sh = flier ? Offset(c.dx, e.pos.y + r + 10) : feet0;
      final shadowW = flier ? w * 0.6 : w * 0.8;
      canvas.drawOval(Rect.fromCenter(center: sh, width: shadowW, height: shadowW * 0.28), Paint()..color = const Color(0x40000000));
    }
    if (e.leader != null && e.leader!.alive) {
      _dashedRing(canvas, feet0, w * 0.55, const Color(0xFFE5283C), _t * 0.5, squash: 0.4);
    }
    if (e.snareTimer > 0) {
      _snare(canvas, feet0, w * 0.5);
    }

    SpritePainter.paint(canvas, sprite, f, feet, w);

    // ---- overlays above the sprite
    final top = feet.dy - (f.submerged ? h * 0.3 : h);
    if (e.burnTimer > 0) _flames(canvas, Offset(c.dx, feet.dy - h * 0.55), w, _t);
    if (e.markTimer > 0 || e.sniperMarkTimer > 0) {
      final m = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFFFF1744);
      final mc = Offset(c.dx, feet.dy - h / 2);
      final mr = math.max(w, h) / 2 + 3;
      canvas.drawCircle(mc, mr, m);
      canvas.drawLine(mc.translate(-mr - 4, 0), mc.translate(mr + 4, 0), m);
      canvas.drawLine(mc.translate(0, -mr - 4), mc.translate(0, mr + 4), m);
    }
    if (e.snareTimer > 0) _stars(canvas, Offset(c.dx, top - 4), _t, small: true);
    if (e.boss && !e.finalBoss) _crown(canvas, Offset(c.dx, top - 1), const Color(0xFFB0BEC5));
    var barY = top - 5;
    if (e.boss && !e.finalBoss) barY -= 12;
    if (e.hp < e.maxHp || e.boss) _bar(canvas, Offset(c.dx, barY), math.max(22, w * 0.9), e.hp / e.maxHp);
    if (warning) _warning(canvas, Offset(c.dx, barY - 11), _t);
  }

  STower? _nearestTower(RoundSim sim, V2 p) {
    STower? best;
    var bd = double.infinity;
    for (final t in sim.towers) {
      if (t.destroyed) continue;
      final d = t.pos.distanceTo(p);
      if (d < bd) {
        bd = d;
        best = t;
      }
    }
    return best;
  }

  // ------------------------------------------------------------------ overlays

  static void _bar(Canvas canvas, Offset center, double width, double fraction) {
    final rect = Rect.fromCenter(center: center, width: width, height: 3);
    canvas.drawRect(rect.inflate(0.5), Paint()..color = const Color(0xAA000000));
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, width * fraction.clamp(0, 1), 3), Paint()..color = const Color(0xFFE53935));
  }

  /// Yellow warning triangle with a "!" in it, bouncing.
  static void _warning(Canvas canvas, Offset at, double t) {
    final c = at.translate(0, -math.sin(t * 10).abs() * 2);
    final tri = Path()
      ..moveTo(c.dx, c.dy - 8)
      ..lineTo(c.dx + 8, c.dy + 6)
      ..lineTo(c.dx - 8, c.dy + 6)
      ..close();
    canvas.drawPath(
      tri,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = SpritePainter.outlineColor,
    );
    canvas.drawPath(tri, Paint()..color = const Color(0xFFFFD600));
    final ink = Paint()..color = SpritePainter.outlineColor;
    canvas.drawRect(Rect.fromLTWH(c.dx - 1, c.dy - 3, 2, 5), ink);
    canvas.drawRect(Rect.fromLTWH(c.dx - 1, c.dy + 3, 2, 2), ink);
  }

  static void _dashedRing(Canvas canvas, Offset c, double r, Color color, double t, {double squash = 1}) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;
    const n = 14;
    final rect = Rect.fromCenter(center: c, width: r * 2, height: r * 2 * squash);
    for (var i = 0; i < n; i++) {
      final a = i / n * math.pi * 2 + t * 1.5;
      canvas.drawArc(rect, a, math.pi / n, false, p);
    }
  }

  static void _honkLines(Canvas canvas, Offset head, _Vis v, double p) {
    final dir = v.side ? (v.flip ? 1.0 : -1.0) : 0.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Color.fromRGBO(255, 255, 255, 1 - p);
    final o = head.translate(dir * 8, 2);
    for (var i = 0; i < 3; i++) {
      final rr = 5.0 + i * 4 + p * 6;
      final start = v.side ? (dir < 0 ? math.pi * 0.75 : -math.pi * 0.25) : -math.pi * 0.85;
      canvas.drawArc(Rect.fromCircle(center: o, radius: rr), start, v.side ? math.pi / 2 : math.pi * 0.7, false, paint);
    }
  }

  static void _coins(Canvas canvas, Offset at, double t) {
    for (var i = 0; i < 3; i++) {
      final ph = i * 2.1;
      final x = at.dx + (i - 1) * 6.0;
      final y = at.dy - (math.sin(ph + t * 6).abs() * 4) - (i == 1 ? 3 : 0);
      final rect = Rect.fromCenter(center: Offset(x, y), width: 5.5 * (0.6 + 0.4 * math.cos(t * 5 + i).abs()), height: 5.5);
      canvas.drawOval(rect.inflate(1), Paint()..color = SpritePainter.outlineColor);
      canvas.drawOval(rect, Paint()..color = const Color(0xFFFFC107));
    }
  }

  static void _speedLines(Canvas canvas, Offset c, V2 dir, double w, double t) {
    final back = Offset(-dir.x, -dir.y);
    final perp = Offset(-dir.y, dir.x);
    final p = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xCCFFFFFF);
    for (var i = -1; i <= 1; i++) {
      final jitter = (t * 20 + i * 3) % 1.0;
      final start = c + back * (w * 0.55 + jitter * 3) + perp * (i * 5.0);
      canvas.drawLine(start, start + back * (8 + (i == 0 ? 5 : 0)), p);
    }
  }

  static void _dust(Canvas canvas, Offset at, double t, Color color) {
    for (var i = 0; i < 3; i++) {
      final p = (t * 2.5 + i / 3) % 1.0;
      final pos = at.translate((i - 1) * 4.0, -p * 6);
      final s = 2.5 + p * 2.5;
      final tri = Path()
        ..moveTo(pos.dx - s, pos.dy)
        ..lineTo(pos.dx, pos.dy - s)
        ..lineTo(pos.dx + s, pos.dy)
        ..close();
      canvas.drawPath(tri, Paint()..color = color.withValues(alpha: 1 - p));
    }
  }

  static void _dirtSpray(Canvas canvas, Offset feet, bool flip, double t, double w) {
    final back = flip ? -1.0 : 1.0;
    for (var i = 0; i < 4; i++) {
      final p = (t * 2 + i / 4) % 1.0;
      final x = feet.dx + back * (w * 0.3 + p * 16 + i * 2);
      final y = feet.dy - math.sin(p * math.pi) * 14;
      const s = 3.0;
      canvas.drawRect(Rect.fromCenter(center: Offset(x, y), width: s, height: s), Paint()..color = const Color(0xFF7A4A22).withValues(alpha: 1 - p * 0.5));
    }
  }

  static void _stink(Canvas canvas, Offset at, double t) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 2; i++) {
      final ph = (t * 0.8 + i * 0.5) % 1.0;
      p.color = Color.fromRGBO(198, 92, 255, (1 - ph) * 0.8);
      final base = at.translate((i == 0 ? -5 : 5), -ph * 10);
      final path = Path()..moveTo(base.dx, base.dy);
      for (var k = 1; k <= 3; k++) {
        path.lineTo(base.dx + (k.isOdd ? 2.5 : -2.5), base.dy - k * 3);
      }
      canvas.drawPath(path, p);
    }
  }

  static void _ripples(Canvas canvas, Offset c, double r, double t) {
    canvas.drawOval(Rect.fromCenter(center: c, width: r * 2.2, height: r * 0.8), Paint()..color = const Color(0xCC4FC3F7));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < 2; i++) {
      final k = (t * 0.8 + i * 0.5) % 1.0;
      p.color = Color.fromRGBO(255, 255, 255, 0.9 * (1 - k));
      canvas.drawOval(Rect.fromCenter(center: c, width: r * (0.6 + k * 1.6), height: r * (0.22 + k * 0.6)), p);
    }
  }

  static void _snare(Canvas canvas, Offset feet, double r) {
    canvas.drawOval(
      Rect.fromCenter(center: feet, width: r * 2.2, height: r * 0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = const Color(0xFFE6D29A),
    );
  }

  static void _flames(Canvas canvas, Offset c, double w, double t) {
    for (var i = 0; i < 3; i++) {
      final x = c.dx + (i - 1) * w * 0.25;
      final hgt = 6 + 3 * math.sin(t * 18 + i * 2);
      final base = c.dy + (i == 1 ? -3 : 0);
      final flame = Path()
        ..moveTo(x - 3, base)
        ..lineTo(x, base - hgt)
        ..lineTo(x + 3, base)
        ..close();
      canvas.drawPath(flame, Paint()..color = const Color(0xFFFF7043));
      canvas.drawPath(
        Path()
          ..moveTo(x - 1.5, base)
          ..lineTo(x, base - hgt * 0.55)
          ..lineTo(x + 1.5, base)
          ..close(),
        Paint()..color = const Color(0xFFFFEB3B),
      );
    }
  }

  /// Circling yellow stars over a dazed enemy or a disabled tower.
  static void _stars(Canvas canvas, Offset c, double t, {bool small = false}) {
    const n = 3;
    final rx = small ? 8.0 : 11.0;
    for (var i = 0; i < n; i++) {
      final a = t * 4 + i / n * math.pi * 2;
      final p = Offset(c.dx + math.cos(a) * rx, c.dy + math.sin(a) * rx * 0.35);
      star(canvas, p, small ? 3 : 4);
    }
  }

  /// A four-point sparkle.
  static void star(Canvas canvas, Offset p, double s) {
    final path = Path()
      ..moveTo(p.dx, p.dy - s)
      ..lineTo(p.dx + s * 0.3, p.dy - s * 0.3)
      ..lineTo(p.dx + s, p.dy)
      ..lineTo(p.dx + s * 0.3, p.dy + s * 0.3)
      ..lineTo(p.dx, p.dy + s)
      ..lineTo(p.dx - s * 0.3, p.dy + s * 0.3)
      ..lineTo(p.dx - s, p.dy)
      ..lineTo(p.dx - s * 0.3, p.dy - s * 0.3)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = SpritePainter.outlineColor,
    );
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFE11A));
  }

  /// Stars circling above a disabled or stunned tower.
  static void towerDazed(Canvas canvas, Offset top, double t) => _stars(canvas, top, t);

  static void _crown(Canvas canvas, Offset base, Color color) {
    final c = base;
    final path = Path()
      ..moveTo(c.dx - 9, c.dy)
      ..lineTo(c.dx - 9, c.dy - 8)
      ..lineTo(c.dx - 4.5, c.dy - 3)
      ..lineTo(c.dx, c.dy - 10)
      ..lineTo(c.dx + 4.5, c.dy - 3)
      ..lineTo(c.dx + 9, c.dy - 8)
      ..lineTo(c.dx + 9, c.dy)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = SpritePainter.outlineColor,
    );
    canvas.drawPath(path, Paint()..color = color);
  }
}
