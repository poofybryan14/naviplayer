import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/mini_player.dart';
import '../widgets/sync_widgets.dart';
import 'albums_tab.dart';
import 'artists_tab.dart';
import 'search_tab.dart';
import 'settings_screen.dart';
import 'songs_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final Set<int> _visited = {0}; // onglets déjà ouverts (création paresseuse)

  static const _pages = <Widget>[
    SongsTab(),
    AlbumsTab(),
    ArtistsTab(),
    SearchTab(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    Permission.notification.request();
    final app = context.read<AppState>();
    unawaited(app.waitForAddress().then((_) {
      app.library?.offline.start();
    }));
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.read<AppState>().library;
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _visited.contains(i) ? _pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lib != null) SyncBanner(repo: lib),
          const MiniPlayer(safeBottom: false),
          NavigationBar(
            selectedIndex: _index,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => setState(() {
              _index = i;
              _visited.add(i);
            }),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.music_note_outlined),
                selectedIcon: Icon(Icons.music_note),
                label: 'Morceaux',
              ),
              NavigationDestination(
                icon: Icon(Icons.album_outlined),
                selectedIcon: Icon(Icons.album),
                label: 'Albums',
              ),
              NavigationDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people),
                label: 'Artistes',
              ),
              NavigationDestination(
                icon: Icon(Icons.search),
                label: 'Recherche',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Réglages',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
