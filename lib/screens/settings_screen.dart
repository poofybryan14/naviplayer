import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/history_widgets.dart';
import '../widgets/offline_widgets.dart';
import '../widgets/sync_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.firstRun = false});
  final bool firstRun;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _local;
  late final TextEditingController _public;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  bool _busy = false;
  String? _error;
  String? _report;

  @override
  void initState() {
    super.initState();
    final cur = context.read<AppState>().current;
    _local = TextEditingController(text: cur?.localUrl ?? '');
    _public = TextEditingController(text: cur?.publicUrl ?? '');
    _user = TextEditingController(text: cur?.user ?? '');
    _pass = TextEditingController(text: cur?.pass ?? '');
  }

  @override
  void dispose() {
    _local.dispose();
    _public.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
    });
    final err = await app.saveAndTest(
      localUrl: _local.text,
      publicUrl: _public.text,
      user: _user.text,
      pass: _pass.text,
    );
    // Après un enregistrement réussi, l'écran peut avoir été reconstruit
    if (err == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Connexion réussie')));
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
      _report = app.testReport;
    });
  }

  Widget _addressStatus(AppState app) {
    return ValueListenableBuilder<AddressState>(
      valueListenable: app.address,
      builder: (context, a, _) {
        final icon = a.kind == 'locale'
            ? Icons.home_outlined
            : a.kind == 'publique'
                ? Icons.public
                : Icons.cloud_off;
        return Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Adresse utilisée : ${a.text}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (app.api != null)
              TextButton(
                onPressed: () => app.resolveAddress(),
                child: const Text('Retester'),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final library = app.library;
    final text = Theme.of(context).textTheme;
    final errorColor = Theme.of(context).colorScheme.error;

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (app.initError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(app.initError!, style: TextStyle(color: errorColor)),
            ),
          Text('Serveur Navidrome', style: text.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _local,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Adresse locale (facultative)',
              hintText: 'http://192.168.1.20:4533',
              helperText: 'Testée en premier, sur votre réseau Wi‑Fi',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _public,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Adresse publique (facultative)',
              hintText: 'https://musique.mondomaine.be',
              helperText: 'Utilisée en dehors de chez vous',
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
              child: Text(_error!, style: TextStyle(color: errorColor)),
            ),
          if (_report != null && _error == null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_report!, style: text.bodySmall),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Tester et enregistrer'),
          ),
          if (app.api != null) ...[
            const SizedBox(height: 12),
            _addressStatus(app),
          ],
          if (library != null) SyncSection(repo: library),
          if (library != null) OfflineSection(offline: library.offline),
          if (library != null)
            RandomPlaySettings(
              repo: library,
              attentiveAvailable: app.history != null,
            ),
          if (library != null) const HistorySection(),
          if (library != null) PlaybackDiagnostics(handler: app.handler),
        ],
      ),
    );
  }
}
