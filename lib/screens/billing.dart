import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/billing.dart';
import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

/// Charges for a calendar month; [back] 0 is this one.
(DateTime, DateTime) monthOf(int back) {
  final now = DateTime.now().toUtc();
  final from = DateTime.utc(now.year, now.month - back);
  return (from, back == 0 ? now : DateTime.utc(now.year, now.month - back + 1));
}

Future<Bill> loadBill(Api api, int back) async {
  final (from, to) = monthOf(back);
  // Vercel's billing day starts at midnight Pacific time, 7 or 8 hours into the UTC day.
  final text = await api.sendText(
    'GET',
    '/v1/billing/charges',
    query: {
      'from': iso(from.add(const Duration(hours: 7))),
      'to': iso(back == 0 ? to : to.add(const Duration(hours: 7))),
    },
  );
  return compute(parseCharges, (text, from, to));
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December', //
];
String monthName(int back) => _months[monthOf(back).$1.month - 1];

/// A bill is an object, not JSON, so it lives in memory for as long as the screen does.
class BillView extends StatefulWidget {
  const BillView({super.key, required this.back, required this.builder, this.round = 0, this.quiet = false});
  final int back, round;

  /// Leaves the space empty instead of explaining why there is nothing.
  final bool quiet;
  final Widget Function(BuildContext, Bill) builder;
  @override
  State<BillView> createState() => _BillViewState();
}

class _BillViewState extends State<BillView> {
  late Future<Bill> _bill = loadBill(session.api!, widget.back);
  @override
  void didUpdateWidget(BillView old) {
    super.didUpdateWidget(old);
    if (old.back != widget.back || old.round != widget.round) _bill = loadBill(session.api!, widget.back);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Bill>(
    future: _bill,
    builder: (context, s) {
      if (s.connectionState != ConnectionState.done) return Skeleton(height: widget.quiet ? 92 : 280, radius: 14);
      final e = s.error;
      if (e != null) {
        if (widget.quiet) return const SizedBox();
        return refused(e) || e is ApiException && e.status == 404
            ? Locked(
                'Charges are available for paid teams, to owners, members, developers and billing roles.',
                detail: messageOf(e),
              )
            : ErrorNote(e, onRetry: () => setState(() => _bill = loadBill(session.api!, widget.back)));
      }
      return widget.builder(context, s.data!);
    },
  );
}

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});
  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  int _back = 0, _round = 0;
  String _by = 'services';

  @override
  Widget build(BuildContext context) {
    final g = context.g, s = session.scope!;
    return Screen(
      title: 'Usage and billing',
      subtitle: s.name,
      body: Body(
        onRefresh: () async => setState(() => _round++),
        children: [
          Segments<int>(
            options: {
              for (final b in const [0, 1, 2]) b: monthName(b),
            },
            value: _back,
            onTap: (v) => setState(() => _back = v),
          ),
          const SizedBox(height: 12),
          BillView(
            back: _back,
            round: _round,
            builder: (context, b) {
              final rows = _by == 'services' ? b.services : b.projects;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ChartCard(
                    title: _back == 0 ? 'Used so far in ${monthName(0)}' : 'Used in ${monthName(_back)}',
                    value: b.usage,
                    chart: TimeChart(
                      key: ValueKey('$_back$_round'),
                      names: const ['Usage'],
                      step: const Duration(days: 1),
                      bars: true,
                      format: money,
                      points: b.days,
                    ),
                  ),
                  const SizedBox(height: 10),
                  StatGrid([
                    Stat('To be invoiced', b.billed, format: money, note: 'After included credit'),
                    Stat(
                      'Covered by credit',
                      (b.usage - b.billed).clamp(0, double.infinity).toDouble(),
                      format: money,
                      note: s.plan == null ? null : '${stateLabel(s.plan!.toUpperCase())} plan',
                    ),
                  ]),
                  const SizedBox(height: 24),
                  Segments<String>(
                    options: const {'services': 'By product', 'projects': 'By project'},
                    value: _by,
                    onTap: (v) => setState(() => _by = v),
                  ),
                  const SizedBox(height: 12),
                  rows.isEmpty
                      ? GCard(
                          child: Text('No charges in this month.', style: sans(14, color: g.muted)),
                        )
                      : RankList(rows, key: ValueKey('$_by$_back'), format: money, first: 10),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          GList(
            children: [
              NavRow(
                LucideIcons.externalLink,
                'Invoices and payment method',
                subtitle: 'Only on vercel.com',
                onTap: () => openUrl(context, 'https://vercel.com/${s.slug}/~/settings/billing'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Before tax. Vercel counts days in Pacific time, and the latest day can still change.',
            style: sans(12, color: g.g700),
          ),
        ],
      ),
    );
  }
}

/// Webhooks: where Vercel sends events.
const _events = {
  'deployment.created': 'Deployment started',
  'deployment.succeeded': 'Deployment succeeded',
  'deployment.error': 'Deployment failed',
  'deployment.canceled': 'Deployment canceled',
  'deployment.promoted': 'Deployment promoted',
  'project.created': 'Project created',
  'project.removed': 'Project removed',
};

class WebhooksScreen extends StatelessWidget {
  const WebhooksScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final url = TextEditingController();
    final on = {'deployment.succeeded', 'deployment.error'};
    final r = await sheet<Object>(
      context,
      'New webhook',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Create webhook',
          enabled: url.text.trim().startsWith('https://') && on.isNotEmpty,
          run: () => session.api!.post('/v1/webhooks', body: {'url': url.text.trim(), 'events': on.toList()}),
          children: [
            GInput(
              controller: url,
              label: 'Send events to',
              hint: 'https://example.com/hook',
              keyboard: TextInputType.url,
              onChanged: (_) => set(() {}),
            ),
            Chips<String>(
              options: _events,
              selected: on,
              onTap: (e) => set(() {
                if (!on.remove(e)) on.add(e);
              }),
            ),
          ],
        ),
      ),
      description: 'For every project in ${session.scope!.name}.',
    );
    if (r == null || !context.mounted) return;
    session.cache.invalidate('webhooks');
    final secret = r is Map ? r['secret'] : null;
    if (secret == null) return;
    await sheet<void>(
      context,
      'Signing secret',
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText('$secret', style: mono(13, color: context.g.fg)),
          const SizedBox(height: 16),
          GButton('Copy secret', kind: Kind.primary, expand: true, onTap: () => copy(c, '$secret', 'Secret copied')),
        ],
      ),
      description: 'Your server uses it to check that events come from Vercel. It is only shown now.',
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Webhooks',
    subtitle: session.scope!.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New webhook', onTap: () => _add(context))],
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'webhooks',
          needs: 'Webhooks need a Pro or Enterprise plan.',
          load: (api) async => await api.get('/v1/webhooks') as List? ?? const [],
          builder: (context, d, _) => d.isEmpty
              ? const Empty(
                  icon: LucideIcons.webhook,
                  title: 'No webhooks',
                  text: 'Vercel can call your server when something is deployed.',
                )
              : GList(
                  children: [
                    for (final w in listOf(d))
                      Row2(
                        '${w['url']}',
                        subtitle: [for (final e in w['events'] as List) _events[e] ?? '$e'].join(', '),
                        trailing: IconBtn(
                          LucideIcons.trash2,
                          label: 'Delete webhook',
                          size: 17,
                          color: context.g.muted,
                          onTap: () async {
                            final ok = await confirm(
                              context,
                              title: 'Delete this webhook?',
                              text: '${w['url']} stops receiving events.',
                              button: 'Delete webhook',
                              danger: true,
                              done: 'Webhook deleted',
                              run: () => session.api!.delete('/v1/webhooks/${w['id']}'),
                            );
                            if (ok) session.cache.invalidate('webhooks');
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}

class IntegrationsScreen extends StatelessWidget {
  const IntegrationsScreen({super.key});
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Integrations',
    subtitle: session.scope!.name,
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'integrations',
          needs: 'This token cannot list integrations.',
          load: (api) async =>
              await api.get('/v1/integrations/configurations', query: {'view': 'account'}) as List? ?? const [],
          builder: (context, d, _) => d.isEmpty
              ? const Empty(
                  icon: LucideIcons.blocks,
                  title: 'No integrations',
                  text: 'Databases, monitoring and other services connected to this scope appear here.',
                )
              : GList(
                  children: [
                    for (final i in listOf(d))
                      Row2(
                        '${i['slug'] ?? i['integrationId']}',
                        subtitle: [
                          i['projects'] is List && (i['projects'] as List).isNotEmpty
                              ? count((i['projects'] as List).length, 'project')
                              : 'All projects',
                          'added ${ago(i['createdAt'] as num?)}',
                        ].join('  ·  '),
                        leading: Tile('${i['slug'] ?? 'i'}', size: 28),
                        trailing: i['disabledAt'] != null
                            ? Badge2('Disabled', color: context.g.amber)
                            : Icon(LucideIcons.externalLink, size: 15, color: context.g.g700),
                        onTap: () => openUrl(
                          context,
                          'https://vercel.com/${session.scope!.slug}/~/integrations/${i['slug']}/${i['id']}',
                        ),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}
