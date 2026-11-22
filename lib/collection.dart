import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _db = Supabase.instance.client;

const statusLabels = {
  'owned': 'Collection',
  'wishlist': 'Wishlist',
  'sampled': 'Sampled',
  'previously_owned': 'Previously owned',
};

String brandOf(Map f) => (f['brands'] as Map?)?['name'] as String? ?? '';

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
        'id, name, family, release_year, description, perfumers, brands(name), '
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
            ],
          );
        },
      ),
    );
  }
}

/// The signed-in user's own items for one status (collection, wishlist, ...).
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key, required this.status});
  final String status;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late Future<List<Map<String, dynamic>>> _items = _load();

  // RLS also returns other people's showcase items, so always filter to our own rows.
  Future<List<Map<String, dynamic>>> _load() => _db
      .from('user_collections')
      .select('id, is_showcase, fragrances(id, name, brands(name))')
      .eq('user_id', _db.auth.currentUser!.id)
      .eq('status', widget.status)
      .order('created_at', ascending: false);

  void _reload() => setState(() => _items = _load());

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
    final owned = widget.status == 'owned';
    return Scaffold(
      appBar: AppBar(title: Text(statusLabels[widget.status]!.toUpperCase())),
      body: FutureBuilder(
        future: _items,
        builder: (context, snap) {
          if (snap.hasError) return const Center(child: Text('Could not load.'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) {
            return const Center(child: Text('Nothing here yet. Find fragrances in Discover.'));
          }
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              final f = item['fragrances'] as Map;
              return ListTile(
                title: Text(f['name'] as String),
                subtitle: Text(brandOf(f)),
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => FragranceDetailPage(fragranceId: f['id'] as String))),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (owned)
                      IconButton(
                        tooltip: item['is_showcase'] == true ? 'Shown on your profile' : 'Hidden from your profile',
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
