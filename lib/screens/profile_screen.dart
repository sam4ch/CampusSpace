import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/result.dart';
import '../models/auth_controller.dart';
import '../models/room_model.dart';
import '../models/booking_model.dart';
import '../widgets/data_view.dart';
import '../widgets/labeled_value_row.dart';
import '../widgets/section_intro.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text(
          'Сохранённый вход будет удалён с этого устройства.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Нет'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Да, выйти'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final result = await context.read<AuthController>().logout();
    if (!mounted) return;
    if (result case Err(:final msg)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = context.watch<RoomModel>();
    final bookings = context.watch<BookingModel>();
    final auth = context.watch<AuthController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Профиль')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SectionIntro(
              eyebrow: 'Личное пространство',
              title: 'Всё под рукой',
              subtitle: 'Ваш аккаунт и бронирования кампуса.',
            ),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                      child: Icon(
                        Icons.person_outline_rounded,
                        size: 32,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      auth.user?.name ?? 'CampusSpace',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      auth.user?.email ?? '',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Divider(height: 1),
                    ),
                    LabeledValueRow(
                      label: 'Учебная группа',
                      value: auth.user?.studyGroup.isNotEmpty == true
                          ? auth.user!.studyGroup
                          : 'Не указана',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Мой CampusSpace',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 100),
              child: DataView(
                models: [rooms, bookings],
                onRetry: () {
                  context.read<RoomModel>().load();
                  context.read<BookingModel>().load();
                },
                builder: (_) => LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final item in [
                        (
                          Icons.meeting_room_outlined,
                          'Помещений',
                          '${rooms.rooms.length}',
                        ),
                        (
                          Icons.favorite_border,
                          'В избранном',
                          '${rooms.favoriteCount}',
                        ),
                        (
                          Icons.event_note_outlined,
                          'Всего заявок',
                          '${bookings.bookings.length}',
                        ),
                        (
                          Icons.schedule_outlined,
                          'Активных заявок',
                          '${bookings.activeCount}',
                        ),
                      ])
                        SizedBox(
                          width: (constraints.maxWidth - 12) / 2,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    item.$1,
                                    size: 21,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    item.$3,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.$2,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: auth.isBusy ? null : _logout,
              icon: const Icon(Icons.logout),
              label: const Text('Выйти из аккаунта'),
            ),
          ],
        ),
      ),
    );
  }
}
