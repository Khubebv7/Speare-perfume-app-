import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'collection.dart';
import 'profile.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  static const _tabs = [
    (Icons.home_outlined, 'Home'),
    (Icons.search, 'Discover'),
    (Icons.storefront_outlined, 'Shop'),
    (Icons.people_outline, 'Community'),
    (Icons.person_outline, 'Profile'),
  ];

  static const _pages = <Widget>[
    HomePage(),
    DiscoverPage(),
    _Placeholder('Shop is coming in M04. Checkout stays off until payment checks pass.'),
    _Placeholder('Community is coming in M05.'),
    ProfilePage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_tabs[_index].$2.toUpperCase())),
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2)],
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
          .select('id, name, family, release_year, brands(name)')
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

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.water_drop_outlined),
            title: const Text('My collection'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openCollection(context, 'owned'),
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
        const SizedBox(height: 24),
        const Text('Today\'s scent and recommendations arrive in later updates.', textAlign: TextAlign.center),
      ],
    );
  }
}
