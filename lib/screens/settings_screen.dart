import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/history_widgets.dart';
import '../widgets/sync_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.firstRun = false});
  final bool firstRun;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cur = context.read<AppState>().current;
    _url = TextEditingController(text: cur?.url ?? '');
    _user = TextEditingController(text: cur?.user ?? '');
    _pass = TextEditingController(text: cur?.pass ?? '');
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await context
        .read<AppState>()
        .saveAndTest(_url.text, _user.text, _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Connexion réussie')));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Récupération de la bibliothèque locale depuis AppState
    final library = context.read<AppState>().library;

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages du serveur')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'URL du serveur Navidrome',
              hintText: 'https://musique.mondomaine.be',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _user,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: "Nom d'utilisateur",
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Mot de passe',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Tester et enregistrer'),
          ),

          // --- Sections de synchronisation, lecture aléatoire, historique et diagnostics ---
          if (library != null) ...[
            const SizedBox(height: 32),
            const Divider(),
            const SizedBox(height: 8),
            SyncSection(repo: library),
            const SizedBox(height: 16),
            RandomPlaySettings(
              repo: library,
              attentiveAvailable: context.read<AppState>().history != null,
            ),
            const SizedBox(height: 16),
            const HistorySection(),
            const SizedBox(height: 16),
            PlaybackDiagnostics(handler: context.read<AppState>().handler),
          ],
        ],
      ),
    );
  }
}