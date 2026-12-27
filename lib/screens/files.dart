import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

/// The deployment's source and build output, as a folder browser.
class FilesTab extends StatefulWidget {
  const FilesTab(this.deployment, {super.key});
  final Deployment deployment;
  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  final _path = <String>[];

  @override
  Widget build(BuildContext context) {
    final id = widget.deployment.id;
    return PopScope(
      canPop: _path.isEmpty,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(_path.removeLast);
      },
      child: Body(
        children: [
          Panel<List<dynamic>>(
            cacheKey: 'files:$id',
            height: 320,
            needs: 'This token cannot read the files of this deployment.',
            load: (api) async => await api.get('/v6/deployments/$id/files') as List? ?? const [],
            builder: (context, root, _) {
              final g = context.g;
              var here = listOf(root);
              for (final p in _path) {
                here = listOf(here.where((f) => f['name'] == p).firstOrNull?['children']);
              }
              bool folder(Json f) => f['type'] == 'directory';
              here.sort((a, b) {
                if (folder(a) != folder(b)) return folder(a) ? -1 : 1;
                return '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase());
              });
              if (root.isEmpty) {
                return const Empty(
                  icon: LucideIcons.folder,
                  title: 'No files listed',
                  text: 'Vercel does not keep a file list for every deployment.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_path.isNotEmpty)
                    Press(
                      onTap: () => setState(_path.removeLast),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Icon(LucideIcons.cornerLeftUp, size: 16, color: g.muted),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _path.join(' / '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: mono(13, color: g.fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (here.isEmpty)
                    GCard(
                      child: Text('This folder is empty.', style: sans(14, color: g.muted)),
                    )
                  else
                    GList(
                      children: [
                        for (final f in here)
                          Row2(
                            '${f['name']}',
                            titleStyle: mono(13, color: g.fg),
                            leading: Icon(
                              folder(f)
                                  ? LucideIcons.folder
                                  : (f['type'] == 'lambda' || f['type'] == 'middleware'
                                        ? LucideIcons.squareFunction
                                        : LucideIcons.file),
                              size: 17,
                              color: folder(f) ? g.blue : g.muted,
                            ),
                            trailing: folder(f) ? Icon(LucideIcons.chevronRight, size: 16, color: g.g700) : null,
                            onTap: folder(f)
                                ? () => setState(() => _path.add('${f['name']}'))
                                : f['type'] == 'file' && f['uid'] != null
                                ? () => push<void>(
                                    context,
                                    FileScreen(id, '${f['uid']}', [..._path, '${f['name']}'].join('/')),
                                  )
                                : null,
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class FileScreen extends StatefulWidget {
  const FileScreen(this.deployment, this.file, this.path, {super.key});
  final String deployment, file, path;
  @override
  State<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends State<FileScreen> {
  final _api = session.api!;
  late Future<String?> _text = _load();

  /// Null when it is not text. Never cached: source can hold secrets.
  Future<String?> _load() async {
    final r = await _api.get('/v8/deployments/${widget.deployment}/files/${widget.file}');
    final data = r is Map ? r['data'] : null;
    if (data is! String) return r is String ? r : null;
    try {
      return utf8.decode(base64.decode(data));
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _text,
    builder: (context, s) {
      final g = context.g, done = s.connectionState == ConnectionState.done, text = s.data;
      final lines = text?.split('\n') ?? const [];
      return Screen(
        title: widget.path.split('/').last,
        subtitle: widget.path,
        actions: [
          if (text != null)
            IconBtn(LucideIcons.copy, label: 'Copy file', size: 18, onTap: () => copy(context, text, 'File copied')),
        ],
        body: !done
            ? const Center(child: Spinner())
            : s.hasError || text == null
            ? Body(
                children: [
                  if (s.hasError)
                    ErrorNote(s.error!, onRetry: () => setState(() => _text = _load()))
                  else
                    const Empty(icon: LucideIcons.file, title: 'Not a text file'),
                ],
              )
            : SelectionArea(
                child: ListView.builder(
                  padding: EdgeInsets.only(top: 10, bottom: 24 + MediaQuery.paddingOf(context).bottom),
                  itemCount: lines.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 48,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              '${i + 1}',
                              textAlign: TextAlign.right,
                              style: mono(12, color: g.g500),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(lines[i], style: mono(12, color: g.fg)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
