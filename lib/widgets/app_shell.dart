import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/room_model.dart';
import '../models/booking_model.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: navigationShell,
    bottomNavigationBar: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: navigationShell.goBranch,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.meeting_room_outlined),
            selectedIcon: Icon(Icons.meeting_room),
            label: 'Каталог',
          ),
          NavigationDestination(
            icon: Consumer<BookingModel>(
              builder: (_, model, child) => Badge(
                isLabelVisible: model.activeCount > 0,
                label: Text('${model.activeCount}'),
                child: child!,
              ),
              child: const Icon(Icons.event_note_outlined),
            ),
            label: 'Мои заявки',
          ),
          NavigationDestination(
            icon: Consumer<RoomModel>(
              builder: (_, model, child) => Badge(
                isLabelVisible: model.favoriteCount > 0,
                label: Text('${model.favoriteCount}'),
                child: child!,
              ),
              child: const Icon(Icons.favorite_border),
            ),
            label: 'Избранное',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Профиль',
          ),
        ],
      ),
    ),
  );
}
