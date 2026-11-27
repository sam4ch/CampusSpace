import 'dart:async';

import '../models/catalog_model.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/room_model.dart';
import '../widgets/data_view.dart';
import '../widgets/room_card.dart';
import '../widgets/section_intro.dart';

class RoomCatalogScreen extends StatefulWidget {
  const RoomCatalogScreen({super.key});
  @override
  State<RoomCatalogScreen> createState() => _RoomCatalogScreenState();
}

class _RoomCatalogScreenState extends State<RoomCatalogScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void reload() {
    context.read<RoomModel>().load();
    context.read<CatalogModel>().search(_search.text);
  }

  bool _lab = false, _small = false, _projector = false;
  @override
  Widget build(BuildContext context) {
    final model = context.watch<RoomModel>();
    final catalog = context.watch<CatalogModel>();
    final rooms = catalog.items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Каталог помещений'),
        actions: [
          IconButton(
            tooltip: 'Обновить каталог',
            onPressed: model.isLoading || model.isSaving ? null : reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: DataView(
          models: [model],
          onRetry: reload,
          builder: (context) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionIntro(
                      eyebrow: 'Ваш кампус',
                      title: 'Место для ваших идей',
                      subtitle: 'Для учёбы, встреч и совместных проектов.',
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _search,
                      onChanged: (value) {
                        _debounce?.cancel();
                        _debounce = Timer(
                          const Duration(milliseconds: 350),
                          () {
                            if (mounted) {
                              context.read<CatalogModel>().search(value);
                            }
                          },
                        );
                      },
                      onSubmitted: (value) {
                        _debounce?.cancel();
                        catalog.search(value);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Поиск по названию',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilterChip(
                          label: const Text('Лаборатория'),
                          selected: _lab,
                          onSelected: (value) => setState(() {
                            _lab = value;
                            catalog.lab = value;
                            catalog.search(_search.text);
                          }),
                        ),
                        FilterChip(
                          label: const Text('До 20 мест'),
                          selected: _small,
                          onSelected: (value) => setState(() {
                            _small = value;
                            catalog.small = value;
                            catalog.search(_search.text);
                          }),
                        ),
                        FilterChip(
                          label: const Text('Проектор'),
                          selected: _projector,
                          onSelected: (value) => setState(() {
                            _projector = value;
                            catalog.projector = value;
                            catalog.search(_search.text);
                          }),
                        ),
                      ],
                    ),
                    Text(
                      'Загружено ${catalog.items.length} из ${catalog.total} · избранных ${model.favoriteCount}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (catalog.busy) const LinearProgressIndicator(),
              if (catalog.error != null)
                Row(
                  children: [
                    Expanded(child: Text(catalog.error!)),
                    TextButton(
                      onPressed: catalog.busy ? null : catalog.loadMore,
                      child: const Text('Повторить загрузку'),
                    ),
                  ],
                ),
              Expanded(
                child: rooms.isEmpty
                    ? const EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Помещения не найдены',
                        message:
                            'Попробуйте другое название или измените фильтры.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: rooms.length,
                        itemBuilder: (_, index) => RoomCard(
                          key: ValueKey(rooms[index].id),
                          room: rooms[index],
                          onTap: () =>
                              context.push('/rooms/${rooms[index].id}'),
                        ),
                      ),
              ),
              if (catalog.hasMore)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton(
                    onPressed: catalog.busy ? null : catalog.loadMore,
                    child: const Text('Загрузить ещё'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
