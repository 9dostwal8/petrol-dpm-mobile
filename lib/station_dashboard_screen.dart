import 'dart:async';
import 'package:flutter/material.dart';
import 'api_service.dart';
import 'distribute_screen.dart';
import 'main.dart';

class StationDashboardScreen extends StatefulWidget {
  const StationDashboardScreen({super.key});

  @override
  State<StationDashboardScreen> createState() => _StationDashboardScreenState();
}

class _StationDashboardScreenState extends State<StationDashboardScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _station;
  List<Map<String, dynamic>> _rules = [];
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDashboard();
    _autoRefreshTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _loadDashboard(silent: true),
    );
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadDashboard(silent: true);
    }
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await StationApiService.getDashboard();
      if (!mounted) return;
      if (data['status'] == 'unauthorized') {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
        );
        return;
      }
      if (data['status'] == 'success') {
        setState(() {
          _station = Map<String, dynamic>.from(data['station'] ?? {});
          _rules = List<Map<String, dynamic>>.from(
            (data['rules'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
          );
          _loading = false;
          _error = null;
        });
      } else if (!silent) {
        setState(() {
          _error = data['message'] ?? 'نەتوانرا زانیاری بهێنرێت';
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _error = 'پەیوەندی ئینتەرنێت نییە. ئەم ئەپە تەنها بە ئۆنلاین کار دەکات.';
        _loading = false;
      });
    }
  }

  Future<void> _showHistory() async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => const _StationHistorySheet(),
    );
  }

  Future<void> _logout() async {
    await StationApiService.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  IconData _vehicleIcon(String type) {
    switch (type) {
      case 'Taxi':
        return Icons.local_taxi;
      case 'Bus':
        return Icons.directions_bus;
      case 'Governmental':
        return Icons.account_balance;
      default:
        return Icons.directions_car;
    }
  }

  Color _vehicleColor(String type) {
    switch (type) {
      case 'Taxi':
        return const Color(0xFFF59E0B);
      case 'Bus':
        return const Color(0xFFA855F7);
      case 'Governmental':
        return const Color(0xFF10B981);
      default:
        return const Color(0xFF3B82F6);
    }
  }

  String _fmtNum(dynamic v) {
    final d = (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0;
    if (d == d.roundToDouble()) return d.toInt().toString();
    return d.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final stName = _station?['name'] ?? 'وێستگەی بەنزین';
    final stCode = _station?['station_code'] ?? '';
    final totalBalance = _station?['total_received'] ?? 0;
    final distributed = _station?['total_distributed'] ?? 0;
    final todayDistributed = _station?['today_distributed'] ?? 0;
    final remaining = _station?['remaining_liters'] ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              stName,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            if (stCode.isNotEmpty)
              Text(
                'کۆدی وێستگە: $stCode  •  ئۆنلاین',
                style: const TextStyle(fontSize: 12, color: Color(0xFF34D399)),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'مێژوو',
            icon: const Icon(Icons.history),
            onPressed: _showHistory,
          ),
          IconButton(
            tooltip: 'نوێکردنەوە',
            icon: const Icon(Icons.refresh),
            onPressed: _loadDashboard,
          ),
          IconButton(
            tooltip: 'دەرچوون',
            icon: const Icon(Icons.logout, color: Color(0xFFF87171)),
            onPressed: _logout,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF10B981)))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi_off, color: Color(0xFFF87171), size: 54),
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 16),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton.icon(
                          onPressed: _loadDashboard,
                          icon: const Icon(Icons.refresh),
                          label: const Text('هەوڵدانەوە'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadDashboard,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Station Balance Summary Card
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                            begin: Alignment.topRight,
                            end: Alignment.bottomLeft,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white.withOpacity(0.08)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.local_gas_station, color: Color(0xFFF59E0B), size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'باڵانسی وێستگە: $stName',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: _statTile(
                                    label: 'کۆی باڵانس',
                                    value: '${_fmtNum(totalBalance)} ل',
                                    color: const Color(0xFF60A5FA),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _statTile(
                                    label: 'دابەشکراو',
                                    value: '${_fmtNum(distributed)} ل',
                                    color: const Color(0xFFFBBF24),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _statTile(
                                    label: 'ماوە',
                                    value: '${_fmtNum(remaining)} ل',
                                    color: const Color(0xFF34D399),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'دابەشکراوی ئەمڕۆ: ${_fmtNum(todayDistributed)} لیتر (${_station?['today_count'] ?? 0} ئۆتۆمبێل)',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),
                      const Text(
                        'سەرەتا جۆری ئۆتۆمبێل هەڵبژێرە بۆ دابەشکردن:',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),

                      ..._rules.map((rule) {
                        final vt = rule['vehicle_type']?.toString() ?? 'Private';
                        final label = rule['label']?.toString() ?? vt;
                        final enabled = rule['enabled'] == true;
                        final liters = _fmtNum(rule['liters'] ?? 0);
                        final interval = rule['interval_days'] ?? 0;
                        final weekly = rule['max_per_week'] ?? 0;
                        final color = _vehicleColor(vt);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Material(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () async {
                                if (!enabled) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('دابەشکردن بۆ ($label) لە یاساکاندا ڕاگیراوە'),
                                      backgroundColor: Colors.red,
                                    ),
                                  );
                                  return;
                                }
                                await Navigator.push<bool>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DistributeScreen(
                                      stationName: stName,
                                      rule: rule,
                                    ),
                                  ),
                                );
                                _loadDashboard(silent: true);
                              },
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: enabled
                                        ? color.withOpacity(0.45)
                                        : Colors.white.withOpacity(0.08),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: color.withOpacity(0.16),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(_vehicleIcon(vt), color: color, size: 28),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                label,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: enabled
                                                      ? const Color(0xFF10B981).withOpacity(0.18)
                                                      : const Color(0xFFEF4444).withOpacity(0.18),
                                                  borderRadius: BorderRadius.circular(20),
                                                ),
                                                child: Text(
                                                  enabled ? 'چالاک' : 'ڕاگیراو',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: enabled
                                                        ? const Color(0xFF34D399)
                                                        : const Color(0xFFF87171),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            'بڕ: $liters لیتر  •  ماوە: ${interval == 0 ? 'بێ چاوەڕوانی' : '$interval ڕۆژ'}  •  هەفتانە: ${weekly == 0 ? 'بێ سنوور' : '$weekly جار'}',
                                            style: TextStyle(
                                              color: Colors.white.withOpacity(0.7),
                                              fontSize: 12.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_back_ios_new,
                                      size: 16,
                                      color: Colors.white.withOpacity(0.5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
    );
  }

  Widget _statTile({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _StationHistorySheet extends StatefulWidget {
  const _StationHistorySheet();

  @override
  State<_StationHistorySheet> createState() => _StationHistorySheetState();
}

class _StationHistorySheetState extends State<_StationHistorySheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await StationApiService.getHistory();
      if (!mounted) return;
      setState(() {
        _items = List<Map<String, dynamic>>.from(
          (res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'دوایین دابەشکردنەکانی وێستگە',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF10B981)))
                : _items.isEmpty
                    ? const Center(
                        child: Text('هیچ تۆمارێک نییە', style: TextStyle(color: Colors.white54)),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                        itemBuilder: (_, i) {
                          final it = _items[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(
                              backgroundColor: Color(0x2210B981),
                              child: Icon(Icons.local_gas_station, color: Color(0xFF34D399)),
                            ),
                            title: Row(
                              children: [
                                Text(
                                  '${it['plate_number'] ?? '-'}',
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                ),
                                if (it['family_name'] != null)
                                  Expanded(
                                    child: Text(
                                      '  •  ${it['family_name']}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${it['vehicle_type']}  •  ${it['distributed_at']}',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: Text(
                              '${it['liters']} ل',
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
