import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'social.dart';

final _db = Supabase.instance.client;

/// Same rule as the database check constraint on profiles.username.
final usernamePattern = RegExp(r'^[a-z0-9_]{3,30}$');

String? validateUsername(String? v) {
  final value = v?.trim() ?? '';
  if (value.isEmpty) return null; // optional until the user picks one
  return usernamePattern.hasMatch(value) ? null : '3 to 30 characters: lowercase letters, numbers and _';
}

/// Avatars live in a private bucket, so we show them through short-lived signed URLs.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.path, this.radius = 24});
  final String? path;
  final double radius;

  // One signed URL per path per app run, so a feed doesn't re-sign on every rebuild.
  // ponytail: URLs last 1h; long sessions may show the fallback until restart. Refresh on expiry if that bites.
  static final _urls = <String, Future<String>>{};
  static void forget(String path) => _urls.remove(path);

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: radius,
      child: Icon(Icons.person, size: radius),
    );
    if (path == null) return fallback;
    return FutureBuilder(
      future: _urls.putIfAbsent(
        path!,
        () => _db.storage.from('avatars').createSignedUrl(path!, 3600).catchError((Object e) {
          _urls.remove(path); // don't cache failures
          throw e;
        }),
      ),
      builder: (context, snap) =>
          snap.hasData ? CircleAvatar(radius: radius, backgroundImage: NetworkImage(snap.data!)) : fallback,
    );
  }
}

/// Re-encodes to a 512px PNG so camera metadata (GPS, device) never leaves the phone.
Future<Uint8List?> _pickAvatarPng() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024);
  if (file == null) return null;
  final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 512);
  final frame = await codec.getNextFrame();
  final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
  return png?.buffer.asUint8List();
}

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
  String? _avatarPath;
  bool _uploading = false;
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
          .select('username, display_name, bio, visibility, avatar_path')
          .eq('id', _db.auth.currentUser!.id)
          .single();
      _username.text = p['username'] ?? '';
      _displayName.text = p['display_name'] ?? '';
      _bio.text = p['bio'] ?? '';
      _private = p['visibility'] == 'private';
      _avatarPath = p['avatar_path'];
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

  Future<void> _changeAvatar() async {
    setState(() => _uploading = true);
    String? message;
    try {
      final png = await _pickAvatarPng();
      if (png != null) {
        final path = '${_db.auth.currentUser!.id}/avatar.png';
        await _db.storage
            .from('avatars')
            .uploadBinary(path, png, fileOptions: const FileOptions(contentType: 'image/png', upsert: true));
        await _db.from('profiles').update({'avatar_path': path}).eq('id', _db.auth.currentUser!.id);
        imageCache.clear(); // same path, new picture
        Avatar.forget(path);
        _avatarPath = path;
        message = 'Profile picture updated';
      }
    } catch (_) {
      message = 'Could not upload that picture (images up to 2 MB).';
    }
    if (!mounted) return;
    setState(() => _uploading = false);
    if (message != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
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
          Center(
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                Avatar(key: ValueKey(_avatarPath), path: _avatarPath, radius: 48),
                IconButton.filled(
                  tooltip: 'Change profile picture',
                  onPressed: _uploading ? null : _changeAvatar,
                  icon: _uploading
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.photo_camera_outlined, size: 18),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(_db.auth.currentUser?.email ?? '', textAlign: TextAlign.center),
          TextButton(
            onPressed: () => openProfile(context, _db.auth.currentUser!.id),
            child: const Text('View my public profile'),
          ),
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
        ],
      ),
    );
  }
}
