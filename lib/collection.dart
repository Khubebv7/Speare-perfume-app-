import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'social.dart';

final _db = Supabase.instance.client;

const statusLabels = {
  'owned': 'Collection',
  'wishlist': 'Wishlist',
  'sampled': 'Sampled',
  'previously_owned': 'Previously owned',
};

String brandOf(Map f) => (f['brands'] as Map?)?['name'] as String? ?? '';

/// Curated catalogue photo, or a dark-gold placeholder with the fragrance initial.
class FragranceImage extends StatelessWidget {
  const FragranceImage({super.key, required this.fragrance, this.size = 56});
  final Map fragrance;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = fragrance['image_url'] as String?;
    final name = fragrance['name'] as String? ?? '?';
    final placeholder = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A2418), Color(0xFF0E0D0B)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        name.characters.first.toUpperCase(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w300,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 6),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? placeholder
            : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
      ),
    );
  }
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Fragrance detail with note pyramid and add-to-collection actions.
class FragranceDetailPage extends StatefulWidget {
  const FragranceDetailPage({super.key, required this.fragranceId});
  final String fragranceId;

  @override
  State<FragranceDetailPage> createState() => _FragranceDetailPageState();
}

class _FragranceDetailPageState extends State<FragranceDetailPage> {
  late final Future<Map<String, dynamic>> _fragrance = _db
      .from('fragrances')
      .select(
        'id, name, family, release_year, description, perfumers, image_url, brands(name), '
        'fragrance_note_links(position, fragrance_notes(name))',
      )
      .eq('id', widget.fragranceId)
      .single();

  Future<void> _add(String status) async {
    try {
      await _db.from('user_collections').insert({'fragrance_id': widget.fragranceId, 'status': status});
      if (mounted) _toast(context, 'Added to ${statusLabels[status]}');
    } on PostgrestException catch (e) {
      if (mounted) _toast(context, e.code == '23505' ? 'Already in ${statusLabels[status]}' : 'Could not save.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder(
        future: _fragrance,
        builder: (context, snap) {
          if (snap.hasError) return const Center(child: Text('Could not load this fragrance.'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final f = snap.data!;
          final links = (f['fragrance_note_links'] as List).cast<Map>();
          List<String> notesAt(String pos) => [
            for (final l in links)
              if (l['position'] == pos) (l['fragrance_notes'] as Map)['name'] as String,
          ];
          final perfumers = (f['perfumers'] as List).join(', ');
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(child: FragranceImage(fragrance: f, size: 220)),
              const SizedBox(height: 24),
              Text(brandOf(f).toUpperCase(), style: TextStyle(color: theme.colorScheme.primary, letterSpacing: 2)),
              const SizedBox(height: 4),
              Text(f['name'] as String, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                [
                  f['family'],
                  f['release_year'],
                  if (perfumers.isNotEmpty) 'by $perfumers',
                ].where((x) => x != null).join(' · '),
              ),
              if (f['description'] != null) ...[const SizedBox(height: 16), Text(f['description'] as String)],
              const SizedBox(height: 24),
              for (final pos in ['top', 'heart', 'base'])
                if (notesAt(pos).isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${pos[0].toUpperCase()}${pos.substring(1)} notes'),
                    subtitle: Text(notesAt(pos).join(', ')),
                  ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => _add('owned'),
                icon: const Icon(Icons.add),
                label: const Text('I own this'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _add('wishlist'),
                icon: const Icon(Icons.favorite_border),
                label: const Text('Add to wishlist'),
              ),
              TextButton(onPressed: () => _add('sampled'), child: const Text('I\'ve sampled this')),
              TextButton.icon(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => ComposePostPage(fragrance: Map<String, dynamic>.from(f)))),
                icon: const Icon(Icons.star_border),
                label: const Text('Review or wear today'),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A pushed page for one status (used from Profile).
class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key, required this.status});
  final String status;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(statusLabels[status]!.toUpperCase())),
    body: CollectionList(status: status),
  );
}

/// The Collection tab: one list per status.
class CollectionTab extends StatelessWidget {
  const CollectionTab({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: statusLabels.length,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [for (final l in statusLabels.values) Tab(text: l)],
        ),
        Expanded(
          child: TabBarView(children: [for (final s in statusLabels.keys) CollectionList(status: s)]),
        ),
      ],
    ),
  );
}

/// The signed-in user's own items for one status (collection, wishlist, ...).
class CollectionList extends StatefulWidget {
  const CollectionList({super.key, required this.status});
  final String status;

  @override
  State<CollectionList> createState() => _CollectionListState();
}

class _CollectionListState extends State<CollectionList> {
  late Future<List<Map<String, dynamic>>> _items = _load();

  // RLS also returns other people's showcase items, so always filter to our own rows.
  Future<List<Map<String, dynamic>>> _load() => _db
      .from('user_collections')
      .select('id, is_showcase, fragrances(id, name, image_url, brands(name))')
      .eq('user_id', _db.auth.currentUser!.id)
      .eq('status', widget.status)
      .order('created_at', ascending: false);

  Future<void> _reload() async {
    final next = _load();
    setState(() => _items = next);
    await next.catchError((_) => <Map<String, dynamic>>[]);
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) _toast(context, 'Could not save.');
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    // Owned bottles show on your profile; wishlist items show as "next buys".
    final shareable = widget.status == 'owned' || widget.status == 'wishlist';
    final shownLabel = widget.status == 'owned' ? 'Shown on your profile' : 'Shown as a next buy';
    return RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder(
        future: _items,
        builder: (context, snap) {
          if (snap.hasError) return const Center(child: Text('Could not load.'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) {
            return ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(48),
                  child: Text('Nothing here yet. Find fragrances in Discover.', textAlign: TextAlign.center),
                ),
              ],
            );
          }
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              final f = item['fragrances'] as Map;
              return ListTile(
                leading: FragranceImage(fragrance: f, size: 48),
                title: Text(f['name'] as String),
                subtitle: Text(brandOf(f)),
                onTap: () async {
                  await Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => FragranceDetailPage(fragranceId: f['id'] as String)));
                  _reload();
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (shareable)
                      IconButton(
                        tooltip: item['is_showcase'] == true ? shownLabel : 'Private',
                        icon: Icon(item['is_showcase'] == true ? Icons.visibility : Icons.visibility_off_outlined),
                        onPressed: () => _run(
                          () => _db
                              .from('user_collections')
                              .update({'is_showcase': item['is_showcase'] != true})
                              .eq('id', item['id']),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _run(() => _db.from('user_collections').delete().eq('id', item['id'])),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
