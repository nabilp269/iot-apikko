import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../services/bluetooth_connection_controller.dart';

class BluetoothConnectionSheet extends StatefulWidget {
  final BluetoothConnectionController controller;

  const BluetoothConnectionSheet({super.key, required this.controller});

  @override
  State<BluetoothConnectionSheet> createState() =>
      _BluetoothConnectionSheetState();
}

class _BluetoothConnectionSheetState extends State<BluetoothConnectionSheet> {
  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      unawaited(widget.controller.scan());
    }
  }

  @override
  void dispose() {
    if (widget.controller.connectedDevice == null &&
        widget.controller.isScanning) {
      unawaited(widget.controller.stopScan());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildSheet(context),
    );
  }

  Widget _buildSheet(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.onSurfaceVariant.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.bluetooth, color: colors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Koneksi Bluetooth',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Hubungkan aplikasi ke sensor ESP32',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Cari perangkat lagi',
                    onPressed: controller.isScanning ? null : controller.scan,
                    icon: controller.isScanning
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (controller.error != null) ...[
                _buildErrorCard(context),
                const SizedBox(height: 12),
              ],
              Expanded(
                child: controller.connectedDevice != null
                    ? _buildConnectedView(context)
                    : _buildDeviceList(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceList(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<List<ScanResult>>(
      stream: FlutterBluePlus.scanResults,
      initialData: const [],
      builder: (context, snapshot) {
        final results = snapshot.data ?? const <ScanResult>[];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Perangkat di sekitar',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (results.isNotEmpty)
                  Text(
                    '${results.length} ditemukan',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: results.isEmpty
                  ? _buildEmptyState(context)
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: results.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) =>
                          _buildDeviceTile(context, results[index]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDeviceTile(BuildContext context, ScanResult result) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;
    final device = result.device;
    final name = device.platformName.isEmpty
        ? 'Perangkat ESP32'
        : device.platformName;

    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: controller.isConnecting
            ? null
            : () => controller.connect(result),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.memory, color: colors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${device.remoteId}  •  Sinyal ${result.rssi} dBm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bluetooth_searching, size: 42, color: colors.primary),
            const SizedBox(height: 12),
            Text(
              controller.isScanning
                  ? 'Sedang mencari ESP32...'
                  : 'Belum ada perangkat',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              kIsWeb
                  ? 'Gunakan Chrome atau Edge melalui HTTPS (atau localhost). '
                        'Pilih perangkat untuk membuka izin Bluetooth.'
                  : controller.isScanning
                  ? 'Pastikan ESP32 menyala dan berada di dekat HP.'
                  : 'Pastikan Bluetooth HP aktif dan ESP32 sedang menyala.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (!controller.isScanning) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: controller.scan,
                icon: Icon(kIsWeb ? Icons.bluetooth_searching : Icons.refresh),
                label: Text(kIsWeb ? 'Pilih perangkat Bluetooth' : 'Cari lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildConnectedView(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;
    final device = controller.connectedDevice!;
    final name = device.platformName.isEmpty
        ? 'Perangkat ESP32'
        : device.platformName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.secondary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.secondary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.bluetooth_connected, color: colors.secondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Terhubung',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      device.remoteId.toString(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              controller.lastPayload == null
                  ? Icons.hourglass_top
                  : Icons.check_circle_outline,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                controller.lastPayload == null
                    ? 'Menunggu data sensor...'
                    : 'Data sensor diterima',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
        const Spacer(),
        OutlinedButton.icon(
          onPressed: controller.disconnect,
          icon: const Icon(Icons.bluetooth_disabled),
          label: const Text('Putuskan koneksi'),
        ),
      ],
    );
  }

  Widget _buildErrorCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    var message = widget.controller.error!.replaceFirst('Exception: ', '');
    final normalizedError = message.toLowerCase();
    if (kIsWeb &&
        (normalizedError.contains('secure context') ||
            normalizedError.contains('navigator.bluetooth') ||
            normalizedError.contains('insecure'))) {
      message =
          'Web Bluetooth memerlukan Chrome/Edge melalui HTTPS atau localhost.';
    } else if (message.contains('Bluetooth must be turned on')) {
      message = 'Aktifkan Bluetooth HP, lalu coba pindai kembali.';
    } else if (message.contains('Characteristic sensor tidak ditemukan')) {
      message = 'Layanan sensor tidak ditemukan pada perangkat ini.';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 20, color: colors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
      ),
    );
  }
}
