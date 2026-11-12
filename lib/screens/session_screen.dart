import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/result.dart';
import '../models/auth_controller.dart';

class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: auth.status == AuthStatus.restoring
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Восстанавливаем вход…'),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        auth.error ?? 'Не удалось восстановить вход',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: auth.isBusy ? null : auth.restore,
                        child: const Text('Повторить подключение'),
                      ),
                      TextButton(
                        onPressed: auth.isBusy
                            ? null
                            : () async {
                                final result = await auth.logout();
                                if (!context.mounted) return;
                                if (result case Err(:final msg)) {
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(msg)));
                                }
                              },
                        child: const Text('Сбросить сохранённый вход'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
