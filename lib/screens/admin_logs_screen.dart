// lib/screens/admin_logs_screen.dart
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../state/subscription.dart';

/// Лог-ийн үйлдлийн нэр → монгол тайлбар ба дүрс.
const _actions = <String, (String, IconData)>{
  'register': ('Бүртгүүлсэн', Icons.person_add_alt),
  'login': ('Нэвтэрсэн', Icons.login),
  'guest_login': ('Зочноор нэвтэрсэн', Icons.person_outline),
  'login_failed': ('Нэвтрэлт амжилтгүй', Icons.block),
  'logout': ('Гарсан', Icons.logout),
  'password_change': ('Нууц үг сольсон', Icons.lock_reset),
  'password_change_failed': ('Нууц үг солих амжилтгүй', Icons.lock_outline),
  'data_save': ('Өгөгдөл хадгалсан', Icons.save_outlined),
  'invoice_create': ('Нэхэмжлэх үүсгэсэн', Icons.receipt_long),
  'payment_paid': ('Төлбөр төлсөн', Icons.payments_outlined),
  'subscription_cancel': ('Захиалга цуцалсан', Icons.cancel_outlined),
};

/// Хадгалсан өгөгдлийн түлхүүр → монгол нэр.
const _dataKeys = {
  'favorites': 'Дуртай газар',
  'favoriteRoutes': 'Дуртай маршрут',
  'ratings': 'Үнэлгээ',
  'userPlaces': 'Нэмсэн газар',
  'trip': 'Миний аялал',
  'roadMarks': 'Замын тэмдэглэгээ',
  'placeOrder': 'Газрын дараалал',
  'wifiOnly': 'Wi-Fi тохиргоо',
};

/// Админ (багш): хэрэглэгчдийн үйлдлийн түүх MongoDB-ийн `activity_logs`
/// collection-оос. И-мэйл, үйлдлээр шүүж, доош татаж шинэчилнэ.
class AdminLogsScreen extends StatefulWidget {
  const AdminLogsScreen({super.key});

  @override
  State<AdminLogsScreen> createState() => _AdminLogsScreenState();
}

class _AdminLogsScreenState extends State<AdminLogsScreen> {
  final _email = TextEditingController();
  String? _action;
  List<Map<String, dynamic>> _logs = const [];
  Map<String, dynamic>? _stats;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final query = {
      'limit': '200',
      if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
      if (_action case final a?) 'action': a,
    };
    try {
      final results = await Future.wait([
        api.get('/api/admin/logs?${Uri(queryParameters: query).query}'),
        api.get('/api/admin/stats'),
      ]);
      if (!mounted) return;
      setState(() {
        _logs = [
          for (final l in results[0] as List)
            (l as Map).cast<String, dynamic>(),
        ];
        _stats = (results[1] as Map).cast<String, dynamic>();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Үйлдлийн түүх'),
        actions: [
          IconButton(
            tooltip: 'Шинэчлэх',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (stats != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Stat('Хэрэглэгч', '${stats['users']}'),
                    _Stat('Premium', '${stats['premium']}'),
                    _Stat('Төлбөр', '${stats['payments']}'),
                    _Stat(
                      'Орлого',
                      formatPrice((stats['revenue'] as num).toInt()),
                    ),
                    _Stat('Лог', '${stats['logs']}'),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  labelText: 'Хэрэглэгчийн и-мэйлээр шүүх',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: 'Цэвэрлэх',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _email.clear();
                      _load();
                    },
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final a in [null, ..._actions.keys])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(a == null ? 'Бүгд' : _actions[a]!.$1),
                        selected: _action == a,
                        onSelected: (_) {
                          setState(() => _action = a);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            else if (_logs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Лог олдсонгүй.', textAlign: TextAlign.center),
              )
            else
              for (final l in _logs) _LogTile(l),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: theme.textTheme.titleMedium),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile(this.log);

  final Map<String, dynamic> log;

  String get _details {
    final d = (log['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (log['action'] == 'data_save') {
      return '${_dataKeys[d['key']] ?? d['key']} · ${d['summary']}';
    }
    if (d.containsKey('amount')) {
      final amount = formatPrice((d['amount'] as num).toInt());
      return '${d['invoice']} · ${d['plan']} · $amount';
    }
    return d.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final action = log['action'] as String;
    final (label, icon) = _actions[action] ?? (action, Icons.info_outline);
    final at = DateTime.fromMillisecondsSinceEpoch((log['at'] as num).toInt());
    final details = _details;
    final failed = action.endsWith('_failed');
    return ListTile(
      leading: Icon(
        icon,
        color: failed ? Theme.of(context).colorScheme.error : null,
      ),
      title: Text(label),
      subtitle: Text(
        [log['email'] ?? '—', if (details.isNotEmpty) details].join('\n'),
      ),
      isThreeLine: details.isNotEmpty,
      trailing: Text(
        '${at.month}/${at.day}\n'
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
