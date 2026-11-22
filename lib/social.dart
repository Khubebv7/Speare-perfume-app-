import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'collection.dart';
import 'profile.dart';

final _db = Supabase.instance.client;
String get _me => _db.auth.currentUser!.id;

const _postSelect =
    'id, author_id, caption, rating, is_todays_scent, created_at, '
    'profiles(id, username, display_name, avatar_path), '
    'fragrances(id, name, image_url, brands(name)), post_likes(count), post_comments(count)';

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String nameOf(Map? p) => (p?['display_name'] ?? p?['username'] ?? 'Someone') as String;

/// "now", "5m", "3h", "2d", then a date.
String timeAgo(DateTime t, [DateTime? now]) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return '${t.day}/${t.month}/${t.year}';
}

/// Only letters, digits, _ and spaces reach the PostgREST filter string.
String cleanQuery(String q) => q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_ ]'), '').trim();

int _count(dynamic embedded) => (embedded is List && embedded.isNotEmpty) ? embedded.first['count'] as int : 0;

void openProfile(BuildContext context, String userId) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => UserProfilePage(userId: userId)));

// ------------------------------------------------------------------ safety

Future<void> reportContent(BuildContext context, String type, String id) async {
  const reasons = ['Spam', 'Harassment or hate', 'Nudity or violence', 'Fake or misleading', 'Something else'];
  final reason = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Why are you reporting this?')),
          for (final r in reasons) ListTile(title: Text(r), onTap: () => Navigator.pop(c, r)),
        ],
      ),
    ),
  );
  if (reason == null) return;
  try {
    await _db.from('content_reports').insert({'target_type': type, 'target_id': id, 'reason': reason});
    if (context.mounted) _toast(context, 'Thanks. Our team will review it.');
  } catch (_) {
    if (context.mounted) _toast(context, 'Could not send the report.');
  }
}

/// Returns true if the user was blocked.
Future<bool> blockUser(BuildContext context, String userId, String name) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Block $name?'),
      content: const Text('They won\'t see your profile or posts, and you won\'t see theirs. They are not told.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Block')),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await _db.from('user_blocks').insert({'blocked_id': userId});
    if (context.mounted) _toast(context, '$name is blocked');
    return true;
  } catch (_) {
    if (context.mounted) _toast(context, 'Could not block.');
    return false;
  }
}

// ------------------------------------------------------------------ feed

/// Home: posts from everyone you can see ("For you") or only people you follow.
class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      body: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'For you'),
              Tab(text: 'Following'),
            ],
          ),
          const Expanded(child: TabBarView(children: [PostList(), PostList(followingOnly: true)])),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ComposePostPage())),
        icon: const Icon(Icons.water_drop_outlined),
        label: const Text('Today\'s scent'),
      ),
    ),
  );
}

/// A list of posts. RLS only returns posts the viewer may see (public, followed, not blocked).
class PostList extends StatefulWidget {
  const PostList({super.key, this.followingOnly = false, this.authorId});
  final bool followingOnly;
  final String? authorId;

  @override
  State<PostList> createState() => _PostListState();
}

class _PostListState extends State<PostList> {
  late Future<List<Map<String, dynamic>>> _posts = _load();
  Set<String> _liked = {};

  // ponytail: newest first, 50 posts, no paging or ranking yet. Add cursor paging when feeds get long.
  Future<List<Map<String, dynamic>>> _load() async {
    var q = _db.from('social_posts').select(_postSelect);
    if (widget.authorId != null) q = q.eq('author_id', widget.authorId!);
    if (widget.followingOnly) {
      final follows = await _db
          .from('user_follows')
          .select('followee_id')
          .eq('follower_id', _me)
          .eq('status', 'approved');
      q = q.inFilter('author_id', [_me, for (final f in follows) f['followee_id']]);
    }
    final posts = await q.order('created_at', ascending: false).limit(50);
    if (posts.isNotEmpty) {
      final likes = await _db.from('post_likes').select('post_id').eq('user_id', _me).inFilter('post_id', [
        for (final p in posts) p['id'],
      ]);
      _liked = {for (final l in likes) l['post_id'] as String};
    }
    return posts;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _posts = next);
    await next.catchError((_) => <Map<String, dynamic>>[]);
  }

  @override
  Widget build(BuildContext context) {
    final list = FutureBuilder(
      future: _posts,
      builder: (context, snap) {
        if (snap.hasError) return const Center(child: Text('Could not load posts.'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final posts = snap.data!;
        if (posts.isEmpty) {
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(48),
                child: Text(
                  widget.followingOnly
                      ? 'Follow people to see their scents here. Find them in Discover.'
                      : 'No posts yet. Share what you\'re wearing today!',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: posts.length,
          itemBuilder: (context, i) =>
              PostCard(post: posts[i], liked: _liked.contains(posts[i]['id']), onChanged: _reload),
        );
      },
    );
    return RefreshIndicator(onRefresh: _reload, child: list);
  }
}

class PostCard extends StatefulWidget {
  const PostCard({super.key, required this.post, required this.liked, required this.onChanged});
  final Map<String, dynamic> post;
  final bool liked;
  final VoidCallback onChanged;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late bool _liked = widget.liked;
  late int _likes = _count(widget.post['post_likes']);

  Future<void> _toggleLike() async {
    final id = widget.post['id'];
    setState(() {
      _liked = !_liked;
      _likes += _liked ? 1 : -1;
    });
    try {
      if (_liked) {
        await _db.from('post_likes').insert({'post_id': id});
      } else {
        await _db.from('post_likes').delete().eq('post_id', id).eq('user_id', _me);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _liked = !_liked;
        _likes += _liked ? 1 : -1;
      });
      _toast(context, 'Could not save.');
    }
  }

  Future<void> _menu(String action) async {
    final p = widget.post;
    final author = p['profiles'] as Map?;
    switch (action) {
      case 'delete':
        try {
          await _db.from('social_posts').delete().eq('id', p['id']);
          widget.onChanged();
        } catch (_) {
          if (mounted) _toast(context, 'Could not delete.');
        }
      case 'report':
        await reportContent(context, 'post', p['id']);
      case 'block':
        if (await blockUser(context, p['author_id'], nameOf(author))) widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final author = p['profiles'] as Map?;
    final f = p['fragrances'] as Map?;
    final rating = p['rating'] as int?;
    final gold = Theme.of(context).colorScheme.primary;
    final mine = p['author_id'] == _me;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.only(left: 12),
              leading: Avatar(path: author?['avatar_path'], radius: 20),
              title: Text(nameOf(author)),
              subtitle: Text(
                [
                  if (author?['username'] != null) '@${author!['username']}',
                  timeAgo(DateTime.parse(p['created_at'])),
                ].join(' · '),
              ),
              onTap: () => openProfile(context, p['author_id']),
              trailing: PopupMenuButton<String>(
                onSelected: _menu,
                itemBuilder: (_) => mine
                    ? const [PopupMenuItem(value: 'delete', child: Text('Delete post'))]
                    : const [
                        PopupMenuItem(value: 'report', child: Text('Report post')),
                        PopupMenuItem(value: 'block', child: Text('Block user')),
                      ],
              ),
            ),
            if (f != null)
              InkWell(
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => FragranceDetailPage(fragranceId: f['id'] as String))),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      FragranceImage(fragrance: f, size: 64),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rating != null
                                  ? 'REVIEW'
                                  : p['is_todays_scent'] == true
                                  ? 'SCENT OF THE DAY'
                                  : brandOf(f).toUpperCase(),
                              style: TextStyle(color: gold, fontSize: 11, letterSpacing: 1.5),
                            ),
                            Text(f['name'] as String, style: Theme.of(context).textTheme.titleMedium),
                            if (rating != null)
                              Row(
                                children: [
                                  for (var i = 1; i <= 5; i++)
                                    Icon(i <= rating ? Icons.star : Icons.star_border, size: 16, color: gold),
                                ],
                              )
                            else
                              Text(brandOf(f)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if ((p['caption'] as String?)?.isNotEmpty ?? false)
              Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: Text(p['caption'] as String)),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _toggleLike,
                  icon: Icon(_liked ? Icons.favorite : Icons.favorite_border, color: _liked ? gold : null),
                  label: Text('$_likes'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => CommentsPage(postId: p['id'] as String)));
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.mode_comment_outlined),
                  label: Text('${_count(p['post_comments'])}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ compose

class ComposePostPage extends StatefulWidget {
  const ComposePostPage({super.key, this.fragrance});
  final Map<String, dynamic>? fragrance;

  @override
  State<ComposePostPage> createState() => _ComposePostPageState();
}

class _ComposePostPageState extends State<ComposePostPage> {
  final _caption = TextEditingController();
  late Map<String, dynamic>? _fragrance = widget.fragrance;
  bool _review = false;
  int _rating = 0;
  bool _busy = false;

  Future<void> _pickFragrance() async {
    final picked = await Navigator.of(context)
        .push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => const _FragrancePicker()));
    if (picked != null) setState(() => _fragrance = picked);
  }

  Future<void> _post() async {
    setState(() => _busy = true);
    try {
      await _db.from('social_posts').insert({
        'fragrance_id': _fragrance!['id'],
        'caption': _caption.text.trim().isEmpty ? null : _caption.text.trim(),
        'is_todays_scent': !_review,
        'rating': _review ? _rating : null,
      });
      if (mounted) Navigator.of(context).pop();
    } on PostgrestException catch (e) {
      if (mounted) _toast(context, e.code == 'P0001' ? e.message : 'Could not post.');
    } catch (_) {
      if (mounted) _toast(context, 'Could not post.');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.primary;
    final ready = _fragrance != null && (!_review || _rating > 0) && !_busy;
    return Scaffold(
      appBar: AppBar(
        title: const Text('NEW POST'),
        actions: [TextButton(onPressed: ready ? _post : null, child: const Text('Post'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Scent of the day'), icon: Icon(Icons.water_drop_outlined)),
              ButtonSegment(value: true, label: Text('Review'), icon: Icon(Icons.star_border)),
            ],
            selected: {_review},
            onSelectionChanged: (s) => setState(() => _review = s.first),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: _fragrance == null ? const Icon(Icons.search) : FragranceImage(fragrance: _fragrance!, size: 44),
              title: Text(_fragrance?['name'] as String? ?? 'Choose a fragrance'),
              subtitle: _fragrance == null ? null : Text(brandOf(_fragrance!)),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickFragrance,
            ),
          ),
          if (_review) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i stars',
                    onPressed: () => setState(() => _rating = i),
                    icon: Icon(i <= _rating ? Icons.star : Icons.star_border, color: gold, size: 32),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _caption,
            maxLength: 2000,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: _review ? 'What did you think? Longevity, projection, vibe…' : 'How are you wearing it today?',
            ),
          ),
        ],
      ),
    );
  }
}

class _FragrancePicker extends StatefulWidget {
  const _FragrancePicker();

  @override
  State<_FragrancePicker> createState() => _FragrancePickerState();
}

class _FragrancePickerState extends State<_FragrancePicker> {
  List<Map<String, dynamic>> _results = [];

  Future<void> _search(String q) async {
    try {
      final rows = await _db
          .from('fragrances')
          .select('id, name, image_url, brands(name)')
          .ilike('name', '%${q.trim()}%')
          .order('name')
          .limit(30);
      if (mounted) setState(() => _results = rows);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TextField(
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Search fragrances', filled: false, border: InputBorder.none),
        onChanged: _search,
      ),
    ),
    body: ListView(
      children: [
        for (final f in _results)
          ListTile(
            leading: FragranceImage(fragrance: f, size: 44),
            title: Text(f['name'] as String),
            subtitle: Text(brandOf(f)),
            onTap: () => Navigator.of(context).pop(f),
          ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ comments

class CommentsPage extends StatefulWidget {
  const CommentsPage({super.key, required this.postId});
  final String postId;

  @override
  State<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends State<CommentsPage> {
  final _input = TextEditingController();
  late Future<List<Map<String, dynamic>>> _comments = _load();

  Future<List<Map<String, dynamic>>> _load() => _db
      .from('post_comments')
      .select('id, author_id, body, created_at, profiles(username, display_name, avatar_path)')
      .eq('post_id', widget.postId)
      .order('created_at');

  void _reload() => setState(() => _comments = _load());

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty) return;
    try {
      await _db.from('post_comments').insert({'post_id': widget.postId, 'body': body});
      _input.clear();
      _reload();
    } on PostgrestException catch (e) {
      if (mounted) _toast(context, e.code == 'P0001' ? e.message : 'Could not comment.');
    }
  }

  Future<void> _actions(Map c) async {
    final mine = c['author_id'] == _me;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mine) ListTile(title: const Text('Delete comment'), onTap: () => Navigator.pop(s, 'delete')),
            if (!mine) ListTile(title: const Text('Report comment'), onTap: () => Navigator.pop(s, 'report')),
            if (!mine) ListTile(title: const Text('Block user'), onTap: () => Navigator.pop(s, 'block')),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      await _db.from('post_comments').delete().eq('id', c['id']).catchError((_) {});
    } else if (action == 'report') {
      await reportContent(context, 'comment', c['id']);
    } else if (action == 'block') {
      await blockUser(context, c['author_id'], nameOf(c['profiles']));
    }
    _reload();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('COMMENTS')),
    body: Column(
      children: [
        Expanded(
          child: FutureBuilder(
            future: _comments,
            builder: (context, snap) {
              if (snap.hasError) return const Center(child: Text('Could not load comments.'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              if (snap.data!.isEmpty) return const Center(child: Text('Be the first to comment.'));
              return ListView(
                children: [
                  for (final c in snap.data!)
                    ListTile(
                      leading: Avatar(path: c['profiles']?['avatar_path'], radius: 16),
                      title: Text(nameOf(c['profiles'])),
                      subtitle: Text(c['body'] as String),
                      trailing: Text(timeAgo(DateTime.parse(c['created_at']))),
                      onTap: () => openProfile(context, c['author_id']),
                      onLongPress: () => _actions(c),
                    ),
                ],
              );
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              controller: _input,
              maxLength: 1000,
              decoration: InputDecoration(
                hintText: 'Add a comment',
                counterText: '',
                suffixIcon: IconButton(icon: const Icon(Icons.send), onPressed: _send),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ people

/// Search people by username or display name. Blocked users never come back (RLS).
class PeopleSearch extends StatefulWidget {
  const PeopleSearch({super.key});

  @override
  State<PeopleSearch> createState() => _PeopleSearchState();
}

class _PeopleSearchState extends State<PeopleSearch> {
  List<Map<String, dynamic>> _results = [];
  String? _error;

  Future<void> _search(String raw) async {
    final q = cleanQuery(raw);
    if (q.isEmpty) return setState(() => _results = []);
    try {
      final rows = await _db
          .from('profiles')
          .select('id, username, display_name, avatar_path')
          .not('username', 'is', null)
          .or('username.ilike.%$q%,display_name.ilike.%$q%')
          .neq('id', _me)
          .limit(30);
      if (mounted) {
        setState(() {
          _results = rows;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not search right now.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.person_search), hintText: 'Search people'),
          onChanged: _search,
        ),
      ),
      if (_error != null) Text(_error!),
      Expanded(
        child: ListView(
          children: [
            for (final p in _results)
              ListTile(
                leading: Avatar(path: p['avatar_path']),
                title: Text(nameOf(p)),
                subtitle: Text('@${p['username']}'),
                onTap: () => openProfile(context, p['id'] as String),
              ),
          ],
        ),
      ),
    ],
  );
}

/// Someone's public profile: posts, showcased bottles and next buys, follow button.
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({super.key, required this.userId});
  final String userId;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  late Future<Map<String, dynamic>> _data = _load();

  Future<Map<String, dynamic>> _load() async {
    final id = widget.userId;
    final profile = await _db
        .from('profiles')
        .select('id, username, display_name, bio, visibility, avatar_path')
        .eq('id', id)
        .maybeSingle();
    if (profile == null) return {}; // blocked or gone
    final results = await Future.wait<dynamic>([
      _db.from('user_follows').select('status').eq('follower_id', _me).eq('followee_id', id).maybeSingle(),
      _db.from('user_follows').select('follower_id').eq('followee_id', id).eq('status', 'approved').count(),
      _db.from('user_follows').select('followee_id').eq('follower_id', id).eq('status', 'approved').count(),
      _db
          .from('user_collections')
          .select('status, fragrances(id, name, image_url, brands(name))')
          .eq('user_id', id)
          .inFilter('status', ['owned', 'wishlist'])
          .eq('is_showcase', true)
          .order('created_at', ascending: false),
    ]);
    return {
      'profile': profile,
      'follow': (results[0] as Map?)?['status'],
      'followers': (results[1] as PostgrestResponse).count,
      'following': (results[2] as PostgrestResponse).count,
      'items': results[3],
    };
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _follow(String? status) async {
    try {
      if (status == null) {
        await _db.from('user_follows').insert({'followee_id': widget.userId});
      } else {
        await _db.from('user_follows').delete().eq('follower_id', _me).eq('followee_id', widget.userId);
      }
    } on PostgrestException catch (e) {
      if (mounted) _toast(context, e.code == 'P0001' ? e.message : 'Could not update.');
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Could not load.')),
          );
        }
        if (!snap.hasData) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final d = snap.data!;
        if (d.isEmpty) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('This profile isn\'t available.')),
          );
        }
        final p = d['profile'] as Map;
        final me = p['id'] == _me;
        final status = d['follow'] as String?;
        final locked = !me && p['visibility'] == 'private' && status != 'approved';
        final items = (d['items'] as List).cast<Map>();
        final owned = [
          for (final i in items)
            if (i['status'] == 'owned') i['fragrances'] as Map,
        ];
        final wishlist = [
          for (final i in items)
            if (i['status'] == 'wishlist') i['fragrances'] as Map,
        ];
        final theme = Theme.of(context);

        Widget stat(Object? n, String label) => Column(
          children: [
            Text('${n ?? 0}', style: theme.textTheme.titleLarge),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        );
        Widget shelf(List<Map> list, String empty) => list.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(32),
                child: Text(empty, textAlign: TextAlign.center),
              )
            : GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.72,
                children: [
                  for (final f in list)
                    InkWell(
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => FragranceDetailPage(fragranceId: f['id'] as String))),
                      child: Column(
                        children: [
                          FragranceImage(fragrance: f, size: 96),
                          const SizedBox(height: 4),
                          Text(
                            f['name'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                ],
              );

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Text(p['username'] != null ? '@${p['username']}' : ''),
              actions: [
                if (!me)
                  PopupMenuButton<String>(
                    onSelected: (a) async {
                      final nav = Navigator.of(context);
                      if (a == 'report') await reportContent(context, 'profile', p['id']);
                      if (a == 'block' && context.mounted && await blockUser(context, p['id'], nameOf(p))) nav.pop();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'report', child: Text('Report profile')),
                      PopupMenuItem(value: 'block', child: Text('Block user')),
                    ],
                  ),
              ],
            ),
            body: NestedScrollView(
              headerSliverBuilder: (_, _) => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Avatar(path: p['avatar_path'], radius: 44),
                        const SizedBox(height: 12),
                        Text(nameOf(p), style: theme.textTheme.titleLarge),
                        if ((p['bio'] as String?)?.isNotEmpty ?? false)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(p['bio'] as String, textAlign: TextAlign.center),
                          ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            stat(d['followers'], 'Followers'),
                            stat(d['following'], 'Following'),
                            stat(owned.length, 'Bottles'),
                          ],
                        ),
                        if (!me) ...[
                          const SizedBox(height: 16),
                          status == null
                              ? FilledButton(onPressed: () => _follow(null), child: const Text('Follow'))
                              : OutlinedButton(
                                  onPressed: () => _follow(status),
                                  child: Text(status == 'pending' ? 'Requested' : 'Following'),
                                ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!locked)
                  const SliverToBoxAdapter(
                    child: TabBar(
                      tabs: [
                        Tab(text: 'Posts'),
                        Tab(text: 'Collection'),
                        Tab(text: 'Next buys'),
                      ],
                    ),
                  ),
              ],
              body: locked
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'This account is private. Follow to see their posts and collection.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : TabBarView(
                      children: [
                        PostList(authorId: p['id'] as String),
                        SingleChildScrollView(child: shelf(owned, 'No bottles on show yet.')),
                        SingleChildScrollView(child: shelf(wishlist, 'No next buys shared yet.')),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}
