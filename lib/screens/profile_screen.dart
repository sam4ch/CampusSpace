import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/result.dart';
import '../models/auth_controller.dart';
import '../models/room_model.dart';
import '../models/booking_model.dart';
import '../widgets/data_view.dart';
import '../widgets/labeled_value_row.dart';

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
            const Icon(Icons.person_outline, size: 64),
            const SizedBox(height: 12),
            Text(auth.user?.name ?? 'CampusSpace', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(auth.user?.email ?? '', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            LabeledValueRow(
              label: 'Учебная группа',
              value: auth.user?.studyGroup.isNotEmpty == true
                  ? auth.user!.studyGroup
                  : 'Не указана',
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 100),
              child: DataView(
                models: [rooms, bookings],
                onRetry: () {
                  context.read<RoomModel>().load();
                  context.read<BookingModel>().load();
                },
                builder: (_) => Column(
                  children: [
                    LabeledValueRow(
                      label: 'Помещений',
                      value: '${rooms.rooms.length}',
                    ),
                    LabeledValueRow(
                      label: 'В избранном',
                      value: '${rooms.favoriteCount}',
                    ),
                    LabeledValueRow(
                      label: 'Всего заявок',
                      value: '${bookings.bookings.length}',
                    ),
                    LabeledValueRow(
                      label: 'Активных заявок',
                      value: '${bookings.activeCount}',
                    ),
                  ],
                ),
              ),
            ),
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
