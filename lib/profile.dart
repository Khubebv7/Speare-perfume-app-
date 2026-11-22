import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'collection.dart';

final _db = Supabase.instance.client;

/// Same rule as the database check constraint on profiles.username.
final usernamePattern = RegExp(r'^[a-z0-9_]{3,30}$');

String? validateUsername(String? v) {
  final value = v?.trim() ?? '';
  if (value.isEmpty) return null; // optional until the user picks one
  return usernamePattern.hasMatch(value) ? null : '3 to 30 characters: lowercase letters, numbers and _';
}

void openCollection(BuildContext context, String status) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionPage(status: status)));

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _bio = TextEditingController();
  bool _private = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await _db
          .from('profiles')
          .select('username, display_name, bio, visibility')
          .eq('id', _db.auth.currentUser!.id)
          .single();
      _username.text = p['username'] ?? '';
      _displayName.text = p['display_name'] ?? '';
      _bio.text = p['bio'] ?? '';
      _private = p['visibility'] == 'private';
    } catch (_) {
      // leave fields empty; saving will surface any real problem
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    String message = 'Profile saved';
    try {
      String? orNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      await _db
          .from('profiles')
          .update({
            'username': orNull(_username),
            'display_name': orNull(_displayName),
            'bio': orNull(_bio),
            'visibility': _private ? 'private' : 'public',
          })
          .eq('id', _db.auth.currentUser!.id);
    } on PostgrestException catch (e) {
      message = e.code == '23505' ? 'That username is taken' : 'Could not save your profile';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_db.auth.currentUser?.email ?? '', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          TextFormField(
            controller: _username,
            decoration: const InputDecoration(labelText: 'Username', prefixText: '@'),
            validator: validateUsername,
          ),
          TextFormField(
            controller: _displayName,
            decoration: const InputDecoration(labelText: 'Display name'),
            maxLength: 60,
          ),
          TextFormField(
            controller: _bio,
            decoration: const InputDecoration(labelText: 'Bio'),
            maxLength: 500,
            maxLines: 3,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Private account'),
            subtitle: const Text('Only followers you approve see your posts and showcased bottles.'),
            value: _private,
            onChanged: (v) => setState(() => _private = v),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _saving ? null : _save, child: const Text('Save profile')),
          const Divider(height: 40),
          for (final s in statusLabels.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.value),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openCollection(context, s.key),
            ),
          const SizedBox(height: 24),
          OutlinedButton(onPressed: () => _db.auth.signOut(), child: const Text('Sign out')),
        ],
      ),
    );
  }
}
