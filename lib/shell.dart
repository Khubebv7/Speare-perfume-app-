import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'collection.dart';
import 'main.dart';
import 'profile.dart';
import 'settings.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  int _collectionVisits = 0; // remounts the Collection tab so it shows items added elsewhere

  static const _tabs = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.search, Icons.search, 'Discover'),
    (Icons.storefront_outlined, Icons.storefront, 'Shop'),
    (Icons.water_drop_outlined, Icons.water_drop, 'Collection'),
    (Icons.person_outline, Icons.person, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const HomePage(),
      const DiscoverPage(),
      const _Placeholder('Shop is coming in M04. Checkout stays off until payment checks pass.'),
      CollectionTab(key: ValueKey(_collectionVisits)),
      const ProfilePage(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: _index == 0 ? const Wordmark() : Text(_tabs[_index].$3.toUpperCase()),
        actions: [
          if (_index == 4)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
            ),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          if (i == 3 && _index != 3) _collectionVisits++;
          _index = i;
        }),
        destinations: [
          for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), selectedIcon: Icon(t.$2), label: t.$3),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

/// Catalogue search. RLS only returns published fragrances.
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  List<Map<String, dynamic>> _results = [];
  String? _error;

  Future<void> _search(String q) async {
    try {
      // ponytail: ilike on name only; move to a trigram/full-text RPC when notes/perfumers search lands (M02).
      final rows = await Supabase.instance.client
          .from('fragrances')
          .select('id, name, family, release_year, image_url, brands(name)')
          .ilike('name', '%${q.trim()}%')
          .order('name')
          .limit(50);
      setState(() {
        _results = rows;
        _error = null;
      });
    } catch (_) {
      setState(() => _error = 'Could not load the catalogue.');
    }
  }

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search fragrances'),
            onSubmitted: _search,
          ),
        ),
        if (_error != null) Text(_error!),
        Expanded(
          child: _results.isEmpty
              ? const Center(child: Text('No fragrances yet.'))
              : ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (context, i) {
                    final f = _results[i];
                    final brand = (f['brands'] as Map?)?['name'] ?? '';
                    final meta = [brand, f['family'], f['release_year']].where((x) => x != null && x != '').join(' · ');
                    return ListTile(
                      leading: FragranceImage(fragrance: f, size: 48),
                      title: Text(f['name'] as String),
                      subtitle: Text(meta),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => FragranceDetailPage(fragranceId: f['id'] as String))),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Home. Stage 2 turns this into the feed of SOTD posts and reviews.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SCENT OF THE DAY', style: TextStyle(color: theme.colorScheme.primary, letterSpacing: 2)),
                const SizedBox(height: 8),
                Text('Your feed is almost here', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Soon you will see what people are wearing today, reviews, and posts from people you follow.',
                ),
              ],
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.favorite_border),
            title: const Text('Wishlist'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openCollection(context, 'wishlist'),
          ),
        ),
      ],
    );
  }
}
