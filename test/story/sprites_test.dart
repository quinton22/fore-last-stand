import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fore_last_stand/sim/vec.dart';
import 'package:fore_last_stand/story/game/enemy_painter.dart';
import 'package:fore_last_stand/story/game/sprites.dart';

import 'helpers.dart';

void main() {
  test('every animal and boss has a front and side sprite', () async {
    final c = await loadContent();
    final ids = [
      for (final e in c.enemies.values)
        if (!e.target) e.id,
      for (final b in c.bosses) b.id,
    ];
    for (final id in ids) {
      final s = CharacterSprite.of(id);
      expect(s, isNotNull, reason: id);
      expect(s!.front.bounds.width, greaterThan(0), reason: id);
      expect(s.side.bounds.width, greaterThan(0), reason: id);
    }
  });

  test('enemies paint through a round, in every state, without errors', () async {
    final c = await loadContent();
    final s = sim(c, hole: 9, round: 3)..teeOff();
    for (final id in ['goose', 'raccoon', 'gator', 'crow', 'squirrel', 'boar', 'skunk', 'coyote']) {
      s.spawnEnemy(id, at: const V2(195, 300));
    }
    s.spawnFinalBoss().submergeTimer = 1;
    final p = EnemyPainter();
    for (var f = 0; f < 600; f++) {
      s.update(1 / 60);
      p.update(s, 1 / 60);
      if (f % 50 == 0) {
        for (final e in s.enemies) {
          e.hitFlash = 0.1;
          e.wetTimer = 1;
          e.burnTimer = 0.5;
          e.snareTimer = 0.2;
          e.markTimer = 0.5;
        }
        final rec = PictureRecorder();
        p.paint(Canvas(rec), s);
        rec.endRecording().dispose();
      }
      if (f == 300) {
        for (final e in s.enemies) {
          if (!e.boss) s.damageEnemy(e, 1e9);
        }
      }
    }
  });
}
