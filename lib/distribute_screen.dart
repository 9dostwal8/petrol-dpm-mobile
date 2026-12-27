import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'api_service.dart';
import 'plate_ocr_helper.dart';

class DistributeScreen extends StatefulWidget {
  final String stationName;
  final Map<String, dynamic> rule;

  const DistributeScreen({
    super.key,
    required this.stationName,
    required this.rule,
  });

  @override
  State<DistributeScreen> createState() => _DistributeScreenState();
}

class _DistributeScreenState extends State<DistributeScreen> {
  final TextEditingController _litersCtrl = TextEditingController();

  late Map<String, dynamic> _liveRule;
  String _scannedPlate = '';
  String _scannedCard = '';

  bool _nfcListening = false;
  bool _checking = false;
  bool _submitting = false;
  bool _didDistribute = false;

  Map<String, dynamic>? _eligibilityResult;

  String get _vehicleType => _liveRule['vehicle_type']?.toString() ?? 'Private';
  String get _label => _liveRule['label']?.toString() ?? _vehicleType;
  double get _ruleLiters =>
      (_liveRule['liters'] is num) ? (_liveRule['liters'] as num).toDouble() : 40.0;

  @override
  void initState() {
    super.initState();
    _liveRule = Map<String, dynamic>.from(widget.rule);
    _syncLitersFromRule();
    _refreshLiveRule();
    _startNfcListener();
  }

  void _syncLitersFromRule() {
    _litersCtrl.text = _ruleLiters == _ruleLiters.roundToDouble()
        ? _ruleLiters.toInt().toString()
        : _ruleLiters.toString();
  }

  Future<void> _refreshLiveRule() async {
    try {
      final data = await StationApiService.getDashboard();
      if (!mounted || data['status'] != 'success') return;
      final rules = (data['rules'] as List? ?? []);
      for (final r in rules) {
        if (r is Map && r['vehicle_type']?.toString() == _vehicleType) {
          setState(() {
            _liveRule = Map<String, dynamic>.from(r);
            _syncLitersFromRule();
          });
          break;
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_nfcListening) {
      try {
        NfcManager.instance.stopSession();
      } catch (_) {}
    }
    _litersCtrl.dispose();
    super.dispose();
  }

  Future<void> _startNfcListener() async {
    try {
      final available = await NfcManager.instance.isAvailable();
      if (!available) return;
      _nfcListening = true;
      NfcManager.instance.startSession(
        pollingOptions: {
          NfcPollingOption.iso14443,
          NfcPollingOption.iso15693,
          NfcPollingOption.iso18092,
        },
        onDiscovered: (NfcTag tag) async {
          final uid = _extractUidDecimal(tag);
          if (uid.isNotEmpty && mounted) {
            setState(() {
              _scannedCard = uid;
              _eligibilityResult = null;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('کارت بە سەرکەوتوویی خوێندرایەوە'),
                backgroundColor: Color(0xFF10B981),
                duration: Duration(seconds: 2),
              ),
            );
            _checkEligibility();
          }
        },
      );
    } catch (_) {}
  }

  // Convert raw NFC tag identifier (little-endian 4-byte MIFARE UID -> Decimal string)
  String _extractUidDecimal(NfcTag tag) {
    try {
      final dynamic data = tag.data;
      List<int>? idBytes;
      if (data is Map) {
        for (final key in [
          'nfca',
          'mifareclassic',
          'mifareultralight',
          'isodep',
          'nfcb',
          'nfcf',
          'nfcv'
        ]) {
          final entry = data[key];
          if (entry is Map && entry['identifier'] is List) {
            idBytes = List<int>.from(entry['identifier']);
            break;
          }
        }
      }
      if (idBytes == null || idBytes.isEmpty) return '';
      if (idBytes.length == 4) {
        final rev = idBytes.reversed.toList();
        int val = 0;
        for (final b in rev) {
          val = (val << 8) | (b & 0xFF);
        }
        return val.toString();
      }
      return idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    } catch (_) {
      return '';
    }
  }

  Future<void> _scanCarPlateOcr() async {
    try {
      final result = await PlateOcrHelper.scanPlateWithCamera(
        expectedVehicleType: _vehicleType,
      );
      if (result.cancelled || !mounted) return;

      if (result.plate.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تابلۆکە بە ڕوونی نەخوێندرایەوە، تکایە دووبارە وێنەی تابلۆکە بگرە.'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      if (result.mismatchMessage != null) {
        setState(() {
          _scannedPlate = '';
          _eligibilityResult = {
            'eligible': false,
            'message': result.mismatchMessage!,
          };
        });
        await showDialog(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.block, color: Color(0xFFF87171)),
                SizedBox(width: 8),
                Text('جۆری تابلۆ گونجاو نییە', style: TextStyle(color: Colors.white, fontSize: 17)),
              ],
            ),
            content: Text(
              result.mismatchMessage!,
              style: const TextStyle(color: Colors.white70, fontSize: 14.5),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                ),
                child: const Text('باشە'),
              ),
            ],
          ),
        );
        return;
      }

      setState(() {
        _scannedPlate = result.plate;
        _eligibilityResult = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تابلۆ خوێندرایەوە: ${result.plate}'),
          backgroundColor: const Color(0xFF3B82F6),
          duration: const Duration(seconds: 2),
        ),
      );
      _checkEligibility();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('کێشە لە کامێرا یان خوێندنەوەی تابلۆ هەبوو، تکایە دووبارە هەوڵبدە.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _openCardQrScanner() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const _CameraScannerPage(
          title: 'سکانکردنی QRـی کارت',
        ),
      ),
    );
    if (scanned != null && scanned.trim().isNotEmpty && mounted) {
      setState(() {
        _scannedCard = scanned.trim();
        _eligibilityResult = null;
      });
      _checkEligibility();
    }
  }

  Future<void> _checkEligibility() async {
    if (_scannedPlate.isEmpty && _scannedCard.isEmpty) return;

    setState(() {
      _checking = true;
      _eligibilityResult = null;
    });
    try {
      final res = await StationApiService.checkEligibility(
        vehicleType: _vehicleType,
        plateNumber: _scannedPlate,
        cardNo: _scannedCard,
      );
      if (!mounted) return;
      setState(() {
        if (res['rule'] is Map) {
          _liveRule = Map<String, dynamic>.from(res['rule']);
          _syncLitersFromRule();
        }
        _eligibilityResult = res;
        _checking = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _eligibilityResult = {
          'eligible': false,
          'message': 'پەیوەندی ئینتەرنێت نییە. ئەم ئەپە تەنها بە ئۆنلاین کار دەکات.',
        };
      });
    }
  }

  Future<void> _submitDistribute() async {
    final liters = double.tryParse(_litersCtrl.text.trim()) ?? 0;
    if (liters <= 0 || liters > _ruleLiters) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('بڕی لیتر دەبێت لە نێوان 1 تا $_ruleLiters لیتر بێت'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final famName = _eligibilityResult?['family_name']?.toString();
    final litersText = liters == liters.roundToDouble()
        ? liters.toInt().toString()
        : liters.toStringAsFixed(1);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.help_outline, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Text('دڵنیابوونەوە لە دابەشکردن', style: TextStyle(color: Colors.white, fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('جۆری ئۆتۆمبێل: $_label', style: const TextStyle(color: Colors.white70)),
            if (_scannedPlate.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text('تابلۆ: ', style: TextStyle(color: Colors.white70)),
                  Text(
                    _scannedPlate,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ],
            if (famName != null && famName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('خاوەن کارت: $famName', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ],
            const SizedBox(height: 10),
            Text(
              'ئایا دڵنیایت لە دابەشکردنی $litersText لیتر بەنزین؟',
              style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('پاشگەزبوونەوە', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('بەڵێ، دابەش بکە', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final res = await StationApiService.distribute(
        vehicleType: _vehicleType,
        liters: liters,
        plateNumber: _scannedPlate,
        cardNo: _scannedCard,
      );
      if (!mounted) return;
      setState(() => _submitting = false);

      if (res['status'] == 'success') {
        _didDistribute = true;
        await showDialog(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Color(0xFF34D399)),
                SizedBox(width: 8),
                Text('سەرکەوتوو بوو', style: TextStyle(color: Colors.white)),
              ],
            ),
            content: Text(
              '${res['message'] ?? 'دابەشکردن تۆمار کرا'}\nژمارەی پسوڵە: #${res['receipt_id'] ?? '-'}',
              style: const TextStyle(color: Colors.white70),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                ),
                child: const Text('باشە'),
              ),
            ],
          ),
        );
        if (mounted) {
          setState(() {
            _scannedPlate = '';
            _scannedCard = '';
            _eligibilityResult = null;
          });
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? 'نەتوانرا دابەش بکرێت'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('پەیوەندی ئینتەرنێت نییە. تکایە دڵنیاببەرەوە لە ئینتەرنێت.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligibilityResult?['eligible'] == true;
    final interval = _liveRule['interval_days'] ?? 0;
    final weekly = _liveRule['max_per_week'] ?? 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _didDistribute);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1120),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          title: Text('دابەشکردن — $_label'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_forward),
            onPressed: () => Navigator.pop(context, _didDistribute),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Active Rule Banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF10B981).withOpacity(0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'یاسای چالاک بۆ $_label',
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'زۆرترین بڕ: $_ruleLiters لیتر  •  ماوەی چاوەڕوانی: ${interval == 0 ? 'بێ چاوەڕوانی' : '$interval ڕۆژ'}  •  هەفتانە: ${weekly == 0 ? 'بێ سنوور' : '$weekly جار'}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // Scan Car Plate (Scan Only - No Manual Input)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _scannedPlate.isNotEmpty
                      ? const Color(0xFF3B82F6)
                      : Colors.white.withOpacity(0.08),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withOpacity(0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.directions_car, color: Color(0xFF60A5FA)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'تابلۆی ئۆتۆمبێل',
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _scannedPlate.isNotEmpty ? _scannedPlate : 'سکان نەکراوە',
                          textDirection: _scannedPlate.isNotEmpty ? TextDirection.ltr : TextDirection.rtl,
                          style: TextStyle(
                            color: _scannedPlate.isNotEmpty ? Colors.white : Colors.white38,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _scanCarPlateOcr,
                    icon: const Icon(Icons.camera_alt, size: 18),
                    label: const Text('سکان'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Scan Card via NFC or QR (Card number strictly hidden for security)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _scannedCard.isNotEmpty
                      ? const Color(0xFF10B981)
                      : Colors.white.withOpacity(0.08),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (_scannedCard.isNotEmpty
                              ? const Color(0xFF10B981)
                              : const Color(0xFF8B5CF6))
                          .withOpacity(0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _scannedCard.isNotEmpty ? Icons.verified : Icons.nfc,
                      color: _scannedCard.isNotEmpty
                          ? const Color(0xFF34D399)
                          : const Color(0xFFA78BFA),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'کارتی هاوڵاتی (NFC / QR)',
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _scannedCard.isNotEmpty
                              ? 'کارت سکان کرا ✓'
                              : 'کارت لە پشت مۆبایل بدە یان QR سکان بکە',
                          style: TextStyle(
                            color: _scannedCard.isNotEmpty
                                ? const Color(0xFF34D399)
                                : Colors.white38,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _openCardQrScanner,
                    icon: const Icon(Icons.qr_code, size: 18),
                    label: const Text('QR'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8B5CF6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Liters input (capped by rule)
            const Text(
              'بڕی بەنزین (لیتر)',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _litersCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFF1E293B),
                suffixText: 'لیتر',
                suffixStyle: const TextStyle(color: Color(0xFF34D399)),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),

            // Automatic checking indicator
            if (_checking) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Color(0xFF0EA5E9), strokeWidth: 2.5),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'خەریکی پشکنینی یاسایە...',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],

            if (_eligibilityResult != null) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: eligible
                      ? const Color(0xFF10B981).withOpacity(0.14)
                      : const Color(0xFFEF4444).withOpacity(0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: eligible ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          eligible ? Icons.check_circle : Icons.block,
                          color: eligible ? const Color(0xFF34D399) : const Color(0xFFF87171),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          eligible ? 'ڕێگەپێدراوە بۆ وەرگرتنی بەنزین' : 'ڕەتکرایەوە بەپێی یاسا',
                          style: TextStyle(
                            color: eligible ? const Color(0xFF34D399) : const Color(0xFFF87171),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!eligible)
                      Text(
                        _eligibilityResult?['message']?.toString() ?? '',
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                      )
                    else ...[
                      if (_eligibilityResult?['family_name'] != null)
                        Text(
                          'خاوەن کارت: ${_eligibilityResult!['family_name']}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      Text(
                        'بڕی ڕێگەپێدراو: ${_eligibilityResult?['allowed_liters'] ?? _ruleLiters} لیتر',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            if (eligible) ...[
              const SizedBox(height: 16),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : _submitDistribute,
                  icon: _submitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.local_gas_station),
                  label: const Text(
                    'دابەشکردن',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CameraScannerPage extends StatefulWidget {
  final String title;
  const _CameraScannerPage({required this.title});

  @override
  State<_CameraScannerPage> createState() => _CameraScannerPageState();
}

class _CameraScannerPageState extends State<_CameraScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: Text(widget.title),
      ),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          for (final barcode in capture.barcodes) {
            final val = barcode.rawValue;
            if (val != null && val.trim().isNotEmpty) {
              _handled = true;
              Navigator.pop(context, val.trim());
              break;
            }
          }
        },
      ),
    );
  }
}
