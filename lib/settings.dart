import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _db = Supabase.instance.client;

const _switches = {
  'notify_likes': 'Likes on my posts',
  'notify_comments': 'Comments and replies',
  'notify_follows': 'New followers and requests',
  'notify_messages': 'Messages',
  'notify_price_drops': 'Price drops on my wishlist',
};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // Defaults match the table defaults until the user's row exists.
  Map<String, bool> _values = {for (final k in _switches.keys) k: true};

  @override
  void initState() {
    super.initState();
    _db.from('user_settings').select().maybeSingle().then((row) {
      if (row != null && mounted) setState(() => _values = {for (final k in _switches.keys) k: row[k] as bool});
    }, onError: (_) {});
  }

  Future<void> _set(String key, bool value) async {
    final before = _values[key]!;
    setState(() => _values[key] = value);
    try {
      await _db.from('user_settings').upsert({'user_id': _db.auth.currentUser!.id, ..._values});
    } catch (_) {
      if (!mounted) return;
      setState(() => _values[key] = before);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: const Text('SETTINGS')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('NOTIFICATIONS', style: TextStyle(color: gold, letterSpacing: 2)),
          ),
          for (final e in _switches.entries)
            SwitchListTile(title: Text(e.value), value: _values[e.key]!, onChanged: (v) => _set(e.key, v)),
          const ListTile(
            dense: true,
            subtitle: Text('Your choices are saved now. Notifications start arriving with messages in a later update.'),
          ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              _db.auth.signOut();
            },
          ),
        ],
      ),
    );
  }
}
