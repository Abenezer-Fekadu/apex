import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

final _keyShape = RegExp(r'^[\w-]+$');

/// What the user typed, as JSON when it is JSON and as plain text otherwise.
Object? configValue(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return text;
  }
}

/// Text that [configValue] reads back as the same value: '"true"' stays a string.
String configText(Object? v) {
  if (v is! String) return const JsonEncoder.withIndent('  ').convert(v);
  return configValue(v) == v ? v : jsonEncode(v);
}

/// Global Config, called Edge Config until Vercel renamed it: small values sites read without a deployment.
class ConfigStoresScreen extends StatelessWidget {
  const ConfigStoresScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController();
    final r = await sheet<Object>(
      context,
      'New Global Config',
      (_) => ListenableBuilder(
        listenable: name,
        builder: (_, _) => ActionForm(
          button: 'Create',
          enabled: _keyShape.hasMatch(name.text.trim()),
          run: () => session.api!.post('/v1/global-config', body: {'slug': name.text.trim()}),
          children: [
            GInput(
              controller: name,
              label: 'Name',
              hint: 'my-store',
              help: 'Letters, numbers, - and _.',
              monospace: true,
            ),
          ],
        ),
      ),
    );
    if (r != null) session.cache.invalidate('configs');
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Global Config',
    subtitle: session.scope!.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New Global Config', onTap: () => _add(context))],
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'configs',
          needs: 'This token cannot read Global Config.',
          load: (api) async => await api.get('/v1/global-config') as List? ?? const [],
          builder: (context, d, _) => d.isEmpty
              ? const Empty(
                  icon: LucideIcons.braces,
                  title: 'Nothing here yet',
                  text: 'Global Config (once Edge Config) holds values your sites can read without a new deployment.',
                )
              : GList(
                  children: [
                    for (final c in listOf(d))
                      Row2(
                        '${c['slug']}',
                        subtitle:
                            '${count((c['itemCount'] as num?)?.toInt() ?? 0, 'item')}  ·  changed ${ago(c['updatedAt'] as num?)}',
                        leading: Tile('${c['slug']}', size: 28),
                        onTap: () => push<void>(context, _ConfigScreen(c)),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}

class _ConfigScreen extends StatelessWidget {
  const _ConfigScreen(this.store);
  final Json store;
  String get _path => '/v1/global-config/${store['id']}';

  Future<Object?> _write(Json item) async {
    final r = await session.api!.patch(
      '$_path/items',
      body: {
        'items': [item],
      },
    );
    session.cache.invalidate('config:${store['id']}');
    session.cache.invalidate('configs');
    return r;
  }

  Future<void> _edit(BuildContext context, [Json? item]) async {
    final key = TextEditingController(text: '${item?['key'] ?? ''}');
    final value = TextEditingController(text: item == null ? '' : configText(item['value']));
    await sheet<Object>(
      context,
      item == null ? 'New item' : '${item['key']}',
      (c) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Save',
          enabled: _keyShape.hasMatch(key.text.trim()) && value.text.isNotEmpty,
          run: () => _write({
            'operation': item == null ? 'create' : 'update',
            'key': key.text.trim(),
            'value': configValue(value.text),
          }),
          secondary: item == null
              ? null
              : GButton(
                  'Delete item',
                  kind: Kind.danger,
                  expand: true,
                  onTap: () async {
                    final nav = Navigator.of(c);
                    final ok = await confirm(
                      c,
                      title: 'Delete ${item['key']}?',
                      text: 'Sites that read it get nothing back from now on.',
                      button: 'Delete item',
                      danger: true,
                      done: 'Item deleted',
                      run: () => _write({'operation': 'delete', 'key': item['key']}),
                    );
                    if (ok) nav.pop();
                  },
                ),
          children: [
            if (item == null)
              GInput(controller: key, label: 'Key', hint: 'greeting', monospace: true, onChanged: (_) => set(() {})),
            GInput(
              controller: value,
              label: 'Value',
              hint: 'true, 42, "text" or {"json": "too"}',
              lines: 6,
              monospace: true,
              help: value.text.isEmpty
                  ? 'Sites see the change within seconds.'
                  : 'Saved as ${switch (configValue(value.text)) {
                      String() => 'text',
                      num() => 'a number',
                      bool() => 'true or false',
                      null => 'null',
                      List() => 'a list',
                      _ => 'an object',
                    }}.',
              onChanged: (_) => set(() {}),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: '${store['slug']}',
    subtitle: 'Global Config',
    actions: [
      IconBtn(LucideIcons.plus, label: 'New item', onTap: () => _edit(context)),
      IconBtn(
        LucideIcons.ellipsis,
        label: 'More',
        onTap: () => menu(context, '${store['slug']}', [
          MenuAction(LucideIcons.copy, 'Copy ID', () => copy(context, '${store['id']}')),
          MenuAction(LucideIcons.trash2, 'Delete Global Config', () async {
            final nav = Navigator.of(context);
            final ok = await confirm(
              context,
              title: 'Delete ${store['slug']}?',
              text: 'Every item goes with it, and sites that read it will fail to.',
              button: 'Delete Global Config',
              danger: true,
              typeToConfirm: '${store['slug']}',
              run: () => session.api!.delete(_path),
            );
            if (!ok) return;
            session.cache.invalidate('configs');
            nav.pop();
          }, danger: true),
        ]),
      ),
    ],
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'config:${store['id']}',
          needs: 'This token cannot read the items.',
          load: (api) async => await api.get('$_path/items') as List? ?? const [],
          builder: (context, d, _) => d.isEmpty
              ? const Empty(icon: LucideIcons.braces, title: 'No items', text: 'Add one with the plus button.')
              : GList(
                  children: [
                    for (final i in listOf(d))
                      Row2(
                        '${i['key']}',
                        subtitle: i['value'] is String ? '${i['value']}' : jsonEncode(i['value']),
                        onTap: () => _edit(context, i),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}
