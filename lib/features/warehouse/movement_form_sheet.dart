import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/business_logic.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';

Future<void> showMovementFormSheet(
  BuildContext context, {
  required ProductItem product,
  MovementKind initialKind = MovementKind.receipt,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MovementFormSheet(product: product, initialKind: initialKind),
  );
}

class _MovementFormSheet extends ConsumerStatefulWidget {
  final ProductItem product;
  final MovementKind initialKind;

  const _MovementFormSheet({required this.product, required this.initialKind});

  @override
  ConsumerState<_MovementFormSheet> createState() => _MovementFormSheetState();
}

class _MovementFormSheetState extends ConsumerState<_MovementFormSheet> {
  late MovementKind _kind;
  late String _operationId; // Фиксированный UUID на одну попытку (защита от дубля!)
  String? _whFromId;
  String? _whToId;
  String? _relatedMovementId;
  final _qtyCtrl = TextEditingController(text: '1');
  final _recipientCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  Uint8List? _invoiceBytes;
  String? _invoiceName;
  bool _submitting = false;
  String? _networkOrServerError;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    _operationId = const Uuid().v4();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _recipientCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  String get _rpcType {
    switch (_kind) {
      case MovementKind.receipt:
        return 'receipt';
      case MovementKind.issue:
        return 'issue';
      case MovementKind.writeOff:
        return 'write_off';
      case MovementKind.returnOp:
        return 'return';
      case MovementKind.transfer:
        return 'transfer';
      case MovementKind.adjustment:
        return 'adjustment';
    }
  }

  Future<void> _pickInvoice() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _invoiceBytes = bytes;
      _invoiceName = picked.name;
    });
  }

  Future<void> _submit() async {
    final qty = double.tryParse(_qtyCtrl.text.replaceAll(',', '.')) ?? 0;
    final validationErr = BusinessLogic.validateMovementInput(
      MovementInput(
        kind: _kind,
        quantity: qty,
        warehouseFromId: _whFromId,
        warehouseToId: _whToId,
        recipient: _recipientCtrl.text,
        reason: _reasonCtrl.text,
        relatedMovementId: _relatedMovementId,
      ),
    );
    if (validationErr != null) {
      setState(() => _networkOrServerError = validationErr);
      return;
    }

    final confirmed = await showConfirmDialog(
      context,
      title: 'Подтверждение операции',
      message: 'Провести операцию для "${widget.product.name}" (${AppFormatters.qty(qty, widget.product.unit)})?',
      destructive: _kind == MovementKind.writeOff,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _submitting = true;
      _networkOrServerError = null;
    });

    try {
      final svc = ref.read(supabaseServiceProvider);
      String? docUrl;
      if (_kind == MovementKind.receipt && _invoiceBytes != null) {
        docUrl = await svc.uploadInvoiceImage(
          _invoiceBytes!,
          _invoiceName ?? 'invoice.jpg',
        );
      }

      final result = await svc.performStockMovement(
        operationId: _operationId,
        type: _rpcType,
        productId: widget.product.id,
        warehouseFromId: _kind == MovementKind.receipt || _kind == MovementKind.returnOp
            ? null
            : _whFromId,
        warehouseToId: _kind == MovementKind.issue || _kind == MovementKind.writeOff
            ? null
            : _whToId,
        quantity: qty,
        recipient: _recipientCtrl.text.trim().isEmpty ? null : _recipientCtrl.text.trim(),
        reason: _reasonCtrl.text.trim().isEmpty ? null : _reasonCtrl.text.trim(),
        relatedMovementId: _relatedMovementId,
        documentUrl: docUrl,
      );

      invalidateAllWarehouseData(ref);
      if (!mounted) return;
      Navigator.pop(context);
      final replay = result['idempotent_replay'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            replay
                ? 'Операция уже была проведена ранее (дубль предотвращён).'
                : 'Операция успешно сохранена в базе.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _networkOrServerError =
            'Операция НЕ подтверждена: $e\nПри повторе будет использован тот же operation_id ($_operationId), что исключает повторное списание/приход.';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final warehouses = ref.watch(warehousesProvider).valueOrNull ?? [];
    final svc = ref.read(supabaseServiceProvider);

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.product.name,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            DropdownButtonFormField<MovementKind>(
              key: ValueKey(_kind),
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Тип операции'),
              items: const [
                DropdownMenuItem(value: MovementKind.receipt, child: Text('Поступление')),
                DropdownMenuItem(value: MovementKind.issue, child: Text('Выдача')),
                DropdownMenuItem(value: MovementKind.writeOff, child: Text('Списание')),
                DropdownMenuItem(value: MovementKind.returnOp, child: Text('Возврат')),
                DropdownMenuItem(value: MovementKind.transfer, child: Text('Перемещение')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _kind = v);
              },
            ),
            const SizedBox(height: 12),
            if (_kind == MovementKind.issue ||
                _kind == MovementKind.writeOff ||
                _kind == MovementKind.transfer)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(_whFromId),
                  initialValue: _whFromId,
                  decoration: InputDecoration(
                    labelText: _kind == MovementKind.transfer
                        ? 'Со склада (отправитель)'
                        : 'Склад',
                  ),
                  items: warehouses
                      .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                      .toList(),
                  onChanged: (v) => setState(() => _whFromId = v),
                ),
              ),
            if (_kind == MovementKind.receipt ||
                _kind == MovementKind.returnOp ||
                _kind == MovementKind.transfer)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(_whToId),
                  initialValue: _whToId,
                  decoration: InputDecoration(
                    labelText: _kind == MovementKind.transfer
                        ? 'На склад (получатель)'
                        : 'Склад',
                  ),
                  items: warehouses
                      .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                      .toList(),
                  onChanged: (v) => setState(() => _whToId = v),
                ),
              ),
            if (_kind == MovementKind.returnOp)
              FutureBuilder<List<StockMovement>>(
                future: svc.fetchRecentIssuesForProduct(widget.product.id),
                builder: (context, snap) {
                  final issues = snap.data ?? [];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_relatedMovementId),
                      initialValue: _relatedMovementId,
                      decoration: const InputDecoration(labelText: 'Исходная выдача'),
                      items: issues
                          .map((m) => DropdownMenuItem(
                                value: m.id,
                                child: Text(
                                  '${AppFormatters.date(m.createdAt)} · ${m.recipient ?? "-"} (${AppFormatters.qty(m.quantity, m.productUnit)})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _relatedMovementId = v),
                    ),
                  );
                },
              ),
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Количество (${widget.product.unit})',
              ),
            ),
            const SizedBox(height: 12),
            if (_kind == MovementKind.issue)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _recipientCtrl,
                  decoration: const InputDecoration(labelText: 'Получатель (обязательно)'),
                ),
              ),
            TextField(
              controller: _reasonCtrl,
              decoration: InputDecoration(
                labelText: _kind == MovementKind.writeOff
                    ? 'Причина списания (обязательно)'
                    : 'Основание / комментарий',
              ),
            ),
            if (_kind == MovementKind.receipt) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickInvoice,
                icon: const Icon(Icons.attach_file),
                label: Text(_invoiceName == null
                    ? 'Прикрепить фото накладной (необязательно)'
                    : 'Накладная: $_invoiceName'),
              ),
            ],
            if (_networkOrServerError != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.danger.withAlpha(20),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.danger),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_networkOrServerError!,
                        style: const TextStyle(color: AppColors.danger, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final navigator = Navigator.of(context);
                        final applied = await svc.checkOperationApplied(_operationId);
                        if (!mounted) return;
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(applied
                                ? 'Операция подтверждена на сервере!'
                                : 'Операция на сервере не зафиксирована, можно повторить.'),
                          ),
                        );
                        if (applied) {
                          invalidateAllWarehouseData(ref);
                          navigator.pop();
                        }
                      },
                      child: const Text('Проверить статус на сервере'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Провести операцию'),
            ),
          ],
        ),
      ),
    );
  }
}
