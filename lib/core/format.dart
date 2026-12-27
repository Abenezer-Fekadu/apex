import 'api.dart';
import 'query.dart' show listOf;

String ago(num? ms) {
  if (ms == null) return '';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms.toInt()));
  if (d.inSeconds < 10) return 'just now';
  if (d.inMinutes < 1) return '${d.inSeconds}s ago';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return date(ms);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String date(num ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  final y = t.year == DateTime.now().year ? '' : ', ${t.year}';
  return '${_months[t.month - 1]} ${t.day}$y';
}

/// Today, Yesterday, or the date.
String dayName(num ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt()), n = DateTime.now();
  final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  return days <= 0 ? 'Today' : (days == 1 ? 'Yesterday' : date(ms));
}

String clock(num ms, {bool millis = false}) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  return '${p(t.hour)}:${p(t.minute)}:${p(t.second)}${millis ? '.${p(t.millisecond, 3)}' : ''}';
}

String duration(num ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '${s < 0 ? 0 : s}s';
  if (s < 3600) return '${s ~/ 60}m ${s % 60}s';
  return '${s ~/ 3600}h ${(s % 3600) ~/ 60}m';
}

final _ansi = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
String stripAnsi(String s) => s.replaceAll(_ansi, '').replaceAll('\r', '');

/// Read-only view over a deployment, from either the list (v7) or detail (v13) shape.
extension type Deployment(Json j) {
  String get id => '${j['uid'] ?? j['id']}';
  String get name => '${j['name'] ?? ''}';
  String get url => '${j['url'] ?? ''}';
  String? get projectId => j['projectId'] as String? ?? (j['project'] is Map ? j['project']['id'] as String? : null);
  String get state => '${j['readyState'] ?? j['state'] ?? j['status'] ?? 'QUEUED'}'.toUpperCase();
  String? get substate => j['readySubstate'] as String?;
  bool get production => j['target'] == 'production';
  String get environment {
    final custom = j['customEnvironment'];
    if (custom is Map && custom['slug'] != null) return '${custom['slug']}';
    return production ? 'Production' : 'Preview';
  }

  bool get active =>
      const {'QUEUED', 'INITIALIZING', 'BUILDING', 'ANALYZING', 'DEPLOYING', 'UPLOADING'}.contains(state);
  bool get ready => state == 'READY';
  num get created => (j['createdAt'] ?? j['created'] ?? 0) as num;
  num? get buildingAt => j['buildingAt'] as num?;
  num? get readyAt => j['ready'] as num?;
  Json get meta => j['meta'] is Map ? Json.from(j['meta'] as Map) : const {};
  Json? get gitSource => j['gitSource'] is Map ? Json.from(j['gitSource'] as Map) : null;

  String? _git(String suffix) {
    for (final p in const ['github', 'gitlab', 'bitbucket']) {
      final v = meta['$p$suffix'];
      if (v != null && '$v'.isNotEmpty) return '$v';
    }
    return null;
  }

  String? get commit => _git('CommitMessage')?.split('\n').first;
  String? get branch => _git('CommitRef') ?? gitSource?['ref'] as String?;
  String? get sha => _git('CommitSha') ?? gitSource?['sha'] as String?;
  String get shortSha => (sha ?? '').length > 7 ? sha!.substring(0, 7) : (sha ?? '');
  String? get commitUrl {
    final org = meta['githubCommitOrg'], repo = meta['githubCommitRepo'];
    return org != null && repo != null && sha != null ? 'https://github.com/$org/$repo/commit/$sha' : null;
  }

  String get creator {
    final c = j['creator'];
    return c is Map ? '${c['username'] ?? c['name'] ?? c['email'] ?? ''}' : '';
  }

  String get title => commit ?? (meta['action'] == 'redeploy' ? 'Redeploy of $name' : url);
  List<String> get aliases => [for (final a in (j['alias'] as List?) ?? const []) '$a'];
  String? get error => (j['errorMessage'] ?? (j['aliasError'] is Map ? j['aliasError']['message'] : null)) as String?;
  static const sources = {
    'git': 'Git push',
    'cli': 'Vercel CLI',
    'redeploy': 'Redeploy',
    'git-deploy-hook': 'Deploy hook',
    'api-trigger-git-deploy': 'API',
    'import': 'First import',
    'import/repo': 'First import',
    'clone/repo': 'Template',
    'drop': 'Upload',
    'v0-web': 'v0',
  };
  String? get source => j['source'] == null ? null : (sources[j['source']] ?? '${j['source']}');
  String? get commitAuthor => (_git('CommitAuthorLogin') ?? _git('CommitAuthorName'));
  String? get pullRequest => meta['githubPrId'] == null ? null : '${meta['githubPrId']}';
  String? get pullRequestUrl {
    final org = meta['githubCommitOrg'], repo = meta['githubCommitRepo'];
    return pullRequest == null || org == null || repo == null
        ? null
        : 'https://github.com/$org/$repo/pull/$pullRequest';
  }

  bool get rollbackCandidate => j['isRollbackCandidate'] == true;
}

/// Read-only view over a project.
extension type Project(Json j) {
  String get id => '${j['id']}';
  String get name => '${j['name']}';
  String? get framework => j['framework'] as String?;
  bool get paused => j['paused'] == true;
  Json? get link => j['link'] is Map ? Json.from(j['link'] as Map) : null;
  String? get repo {
    final l = link;
    if (l == null) return null;
    final owner = l['org'] ?? l['projectNamespace'] ?? l['owner'];
    final name = l['repo'] ?? l['projectName'] ?? l['slug'] ?? l['name'];
    return name == null ? null : (owner == null ? '$name' : '$owner/$name');
  }

  String? get repoUrl => switch (link?['type']) {
    'github' => 'https://github.com/$repo',
    'gitlab' => '${link?['projectUrl'] ?? 'https://gitlab.com/$repo'}',
    'bitbucket' => 'https://bitbucket.org/$repo',
    _ => null,
  };
  String get productionBranch => '${link?['productionBranch'] ?? 'main'}';
  Deployment? get production {
    final t = j['targets'];
    final p = t is Map ? t['production'] : null;
    return p is Map ? Deployment(Json.from(p)) : null;
  }

  Deployment? get latest {
    final l = listOf(j['latestDeployments']);
    return l.isEmpty ? production : Deployment(l.first);
  }

  /// The nicest public hostname: a custom domain first, then the shortest vercel.app one.
  String? get domain {
    final a = [...?production?.aliases]
      ..sort((x, y) {
        final cx = x.endsWith('.vercel.app') ? 1 : 0, cy = y.endsWith('.vercel.app') ? 1 : 0;
        return cx != cy ? cx - cy : x.length - y.length;
      });
    return a.firstOrNull ?? production?.url;
  }

  num get updated => (latest?.created ?? j['updatedAt'] ?? 0) as num;
  bool get attackMode => j['security'] is Map && j['security']['attackModeEnabled'] == true;

  /// The `gitSource` body that deploys [ref] of the connected repository.
  Json? gitSourceFor(String ref) {
    final l = link;
    return switch (l?['type']) {
      'github' => {'type': 'github', 'repoId': l!['repoId'], 'ref': ref},
      'github-limited' => {'type': 'github-limited', 'repoId': l!['repoId'], 'ref': ref},
      'gitlab' => {'type': 'gitlab', 'projectId': l!['projectId'], 'ref': ref},
      'bitbucket' => {'type': 'bitbucket', 'repoUuid': l!['uuid'], 'workspaceUuid': l['workspaceUuid'], 'ref': ref},
      _ => null,
    };
  }
}

const frameworks = <String, String>{
  'nextjs': 'Next.js',
  'vite': 'Vite',
  'react-router': 'React Router',
  'remix': 'Remix',
  'astro': 'Astro',
  'sveltekit': 'SvelteKit',
  'nuxtjs': 'Nuxt',
  'create-react-app': 'Create React App',
  'tanstack-start': 'TanStack Start',
  'angular': 'Angular',
  'vue': 'Vue.js',
  'svelte': 'Svelte',
  'solidstart-1': 'SolidStart',
  'gatsby': 'Gatsby',
  'docusaurus-2': 'Docusaurus',
  'vitepress': 'VitePress',
  'eleventy': 'Eleventy',
  'hugo': 'Hugo',
  'jekyll': 'Jekyll',
  'hexo': 'Hexo',
  'preact': 'Preact',
  'ember': 'Ember.js',
  'redwoodjs': 'RedwoodJS',
  'hydrogen': 'Hydrogen',
  'storybook': 'Storybook',
  'sanity': 'Sanity',
  'nitro': 'Nitro',
  'express': 'Express',
  'hono': 'Hono',
  'fastify': 'Fastify',
  'nestjs': 'NestJS',
  'koa': 'Koa',
  'elysia': 'Elysia',
  'fastapi': 'FastAPI',
  'flask': 'Flask',
  'django': 'Django',
  'python': 'Python',
  'node': 'Node.js',
  'bun': 'Bun',
  'go': 'Go',
  'rust': 'Rust',
  'ruby': 'Ruby',
};
String frameworkName(String? slug) => slug == null ? 'Other' : (frameworks[slug] ?? slug);

/// Parses pasted .env text into key/value pairs.
Map<String, String> parseDotenv(String text) {
  final out = <String, String>{};
  final re = RegExp(
    r'''^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=[ \t]*("(?:\\.|[^"\\])*"|'[^']*'|`[^`]*`|[^\r\n]*)''',
    multiLine: true,
  );
  for (final m in re.allMatches(text)) {
    var v = m[2]!.trim();
    if (v.length >= 2 && v[0] == v[v.length - 1] && '"\'`'.contains(v[0])) {
      final quote = v[0];
      v = v.substring(1, v.length - 1);
      if (quote == '"') {
        v = v.replaceAllMapped(
          RegExp(r'\\(.)'),
          (e) => switch (e[1]) {
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            final c => c!,
          },
        );
      }
    } else {
      v = v.replaceFirst(RegExp(r'(^|\s+)#.*$'), '');
    }
    out[m[1]!] = v;
  }
  return out;
}

const regions = {
  'iad1': 'Washington, D.C.',
  'cle1': 'Cleveland',
  'pdx1': 'Portland',
  'sfo1': 'San Francisco',
  'gru1': 'São Paulo',
  'lhr1': 'London',
  'dub1': 'Dublin',
  'cdg1': 'Paris',
  'fra1': 'Frankfurt',
  'arn1': 'Stockholm',
  'cpt1': 'Cape Town',
  'dxb1': 'Dubai',
  'bom1': 'Mumbai',
  'sin1': 'Singapore',
  'hkg1': 'Hong Kong',
  'icn1': 'Seoul',
  'kix1': 'Osaka',
  'hnd1': 'Tokyo',
  'syd1': 'Sydney',
};
String regionName(String id) => regions[id] == null ? id : '${regions[id]} ($id)';

String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
