import 'package:material_ui/material_ui.dart';

import '../meta/profile_store.dart';
import '../story/arcade.dart';
import '../story/story_store.dart';
import '../story/ui/round_screen.dart';
import '../story/ui/story_bag_screen.dart';
import '../story/ui/story_caddies_screen.dart';
import '../story/ui/story_clubhouse_screen.dart';
import '../story/ui/story_nav.dart';
import '../story/sim/round_sim.dart';
import 'bestiary_screen.dart';
import 'home_screen.dart';

/// Bottom-tab shell: Bag, Clubhouse, Play (home), Caddies, Bestiary.
class MainTabNav extends StatefulWidget {
  const MainTabNav({super.key, required this.store, required this.story});

  final ProfileStore store;
  final StoryStore story;

  @override
  State<MainTabNav> createState() => _MainTabNavState();
}

class _MainTabNavState extends State<MainTabNav> {
  static const _green = Color(0xFF33691E);
  static const _bestiaryTab = 4;

  int _currentIndex = 2; // start on the home screen

  StoryDeps get _deps => StoryDeps(profile: widget.store, story: widget.story);

  void _goToTab(int index) => setState(() => _currentIndex = index);

  void _welcomeTutorialSeen() {
    widget.store.update((p) {
      if (!p.tutorialSeen.contains('welcome')) p.tutorialSeen.add('welcome');
    });
  }

  void _openRange() {
    _welcomeTutorialSeen();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoundScreen(
          deps: _deps,
          mode: RoundMode.range,
          seed: DateTime.now().microsecondsSinceEpoch & 0x7fffffff,
        ),
      ),
    );
  }

  Widget _buildTutorialCard(BuildContext dialogContext) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Welcome to Fore! Last Stand',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: () {
                _welcomeTutorialSeen();
                Navigator.of(dialogContext).pop();
              },
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const Text(
          'The course is overrun with zombie animals and you are the last one standing. Two places to learn the ropes:\n\n'
          '⛳ Driving Range: a guided tutorial on swinging, clubs, towers and perks, then free practice on targets.\n\n'
          '📖 Bestiary: what every animal does and what counters it.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _openRange();
              },
              child: const Text('Open Driving Range'),
            ),
            OutlinedButton(
              onPressed: () {
                _welcomeTutorialSeen();
                Navigator.of(dialogContext).pop();
                _goToTab(_bestiaryTab);
              },
              child: const Text('Read animal guide'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    if (!widget.store.profile.tutorialSeen.contains('welcome')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (c) => AlertDialog(content: _buildTutorialCard(c)),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final courseId = arcadeCourse(widget.story);
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          StoryBagScreen(deps: _deps, courseId: courseId),
          StoryClubhouseScreen(deps: _deps, courseId: courseId),
          HomeScreen(store: widget.store, story: widget.story),
          StoryCaddiesScreen(deps: _deps),
          BestiaryScreen(store: widget.store, story: widget.story),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: _green,
        selectedItemColor: Colors.lightGreenAccent,
        unselectedItemColor: Colors.white70,
        currentIndex: _currentIndex,
        onTap: _goToTab,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.sports_golf), label: 'The Bag'),
          BottomNavigationBarItem(icon: Icon(Icons.house), label: 'Clubhouse'),
          BottomNavigationBarItem(icon: Icon(Icons.golf_course), label: 'Play'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Caddies'),
          BottomNavigationBarItem(icon: Icon(Icons.menu_book), label: 'Bestiary'),
        ],
      ),
    );
  }
}
