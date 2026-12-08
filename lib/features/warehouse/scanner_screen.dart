import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_providers.dart';
import '../catalog/catalog_screen.dart';

class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final _codeCtrl = TextEditingController();
  bool _searching = false;
  String? _statusMsg;

  bool get _supportsCamera =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupCode(String code) async {
    if (_searching || code.trim().isEmpty) return;
    setState(() {
      _searching = true;
      _statusMsg = null;
    });
    try {
      final profile = ref.read(currentProfileProvider).valueOrNull;
      final product = await ref
          .read(supabaseServiceProvider)
          .findProductByBarcodeOrSku(
            code,
            includeCosts: profile?.role.canSeePrices ?? false,
          );
      if (!mounted) return;
      if (product == null) {
        setState(() => _statusMsg = 'Товар со штрихкодом или артикулом "$code" не найден в базе.');
      } else {
        setState(() => _statusMsg = 'Найден: ${product.name} (${product.sku})');
        await showProductDetailModal(context, ref, product);
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Ошибка поиска: $e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканер штрихкода')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_supportsCamera) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 280,
                child: MobileScanner(
                  onDetect: (capture) {
                    for (final b in capture.barcodes) {
                      final raw = b.rawValue;
                      if (raw != null && raw.isNotEmpty) {
                        _codeCtrl.text = raw;
                        _lookupCode(raw);
                        break;
                      }
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
          ] else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_2, color: AppColors.primary, size: 32),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'На настольном ПК/Web используйте ручной ввод или USB-сканер штрихкодов (например: 4607000000001 или SC-001).',
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Штрихкод или артикул (SKU)',
                    hintText: 'Например: 4607000000001 или SC-001',
                  ),
                  onSubmitted: _lookupCode,
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: _searching ? null : () => _lookupCode(_codeCtrl.text),
                icon: const Icon(Icons.search),
                label: const Text('Найти'),
              ),
            ],
          ),
          if (_searching) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (_statusMsg != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(_statusMsg!, style: const TextStyle(fontWeight: FontWeight.w500)),
            ),
          ],
        ],
      ),
    );
  }
}
