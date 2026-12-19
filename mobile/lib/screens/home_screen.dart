import 'package:flutter/material.dart';

import '../core/api.dart';
import 'account_screen.dart';
import 'explore_screen.dart';
import 'price_screen.dart';
import 'trips_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        TripsScreen(api: api),
        ExploreScreen(api: api),
        PriceScreen(api: api),
        AccountScreen(api: api),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map), label: 'Trips'),
          NavigationDestination(icon: Icon(Icons.explore), label: 'Explore'),
          NavigationDestination(
              icon: Icon(Icons.currency_rupee), label: 'Price check'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Account'),
        ],
      ),
    );
  }
}
