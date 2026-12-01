import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BluetoothConnectionController extends ChangeNotifier {
  BluetoothConnectionController({
    required this.onSensorData,
    this.onConnectionChanged,
  });

  static const _sensorCharacteristicUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const _sensorServiceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';

  final ValueChanged<Map<String, dynamic>> onSensorData;
  final ValueChanged<bool>? onConnectionChanged;

  StreamSubscription<List<int>>? _dataSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  BluetoothDevice? _connectedDevice;
  bool _scanning = false;
  bool _connecting = false;
  bool _closed = false;
  String? _error;
  String? _lastPayload;

  BluetoothDevice? get connectedDevice => _connectedDevice;
  bool get isScanning => _scanning;
  bool get isConnecting => _connecting;
  String? get error => _error;
  String? get lastPayload => _lastPayload;

  Future<void> scan() async {
    if (_closed || _connectedDevice != null || _connecting || _scanning) return;

    _scanning = true;
    _error = null;
    notifyListeners();

    try {
      if (kIsWeb) {
        await FlutterBluePlus.startScan(
          withServices: [Guid(_sensorServiceUuid)],
          timeout: const Duration(seconds: 6),
        );
      } else {
        if (await FlutterBluePlus.isSupported == false) {
          throw Exception('Perangkat tidak mendukung Bluetooth');
        }
        await FlutterBluePlus.stopScan();
        await FlutterBluePlus.startScan(
          withServices: [Guid(_sensorServiceUuid)],
          timeout: const Duration(seconds: 6),
        );
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      _scanning = false;
      _notifyIfOpen();
    }
  }

  Future<void> stopScan() async {
    if (_closed) return;
    try {
      await FlutterBluePlus.stopScan();
    } catch (error) {
      _error = 'Gagal menghentikan pemindaian: $error';
    } finally {
      _scanning = false;
      _notifyIfOpen();
    }
  }

  Future<void> connect(ScanResult result) async {
    if (_closed || _connectedDevice != null || _connecting) return;

    _connecting = true;
    _error = null;
    notifyListeners();
    var deviceConnected = false;

    try {
      await FlutterBluePlus.stopScan();
      await result.device.connect(
        timeout: const Duration(seconds: 12),
        autoConnect: false,
      );
      deviceConnected = true;

      if (!kIsWeb) {
        await result.device.requestMtu(512);
      }

      final services = await result.device.discoverServices();
      BluetoothCharacteristic? characteristic;
      for (final service in services) {
        for (final item in service.characteristics) {
          if (item.uuid.toString().toLowerCase() == _sensorCharacteristicUuid &&
              (item.properties.notify || item.properties.read)) {
            characteristic = item;
            break;
          }
        }
        if (characteristic != null) break;
      }

      if (characteristic == null) {
        throw Exception('Characteristic sensor tidak ditemukan');
      }

      if (characteristic.properties.notify) {
        _dataSubscription = characteristic.onValueReceived.listen(_handleData);
        try {
          await characteristic.setNotifyValue(true, timeout: kIsWeb ? 2 : 15);
        } on FlutterBluePlusException catch (error) {
          final missingWebCccdAck =
              kIsWeb &&
              error.function == 'setNotifyValue' &&
              error.code == FbpErrorCode.timeout.index;
          if (!missingWebCccdAck) rethrow;

          debugPrint(
            'Web BLE notifications were started, but flutter_blue_plus '
            'did not receive the CCCD completion event.',
          );
        }
      }
      if (characteristic.properties.read) {
        _handleData(await characteristic.read());
      }

      if (_closed) {
        await _dataSubscription?.cancel();
        _dataSubscription = null;
        await result.device.disconnect();
        return;
      }

      _connectedDevice = result.device;
      _connectionSubscription = result.device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected &&
            identical(_connectedDevice, result.device)) {
          unawaited(_handleUnexpectedDisconnect(result.device));
        }
      });
      onConnectionChanged?.call(true);
    } catch (error) {
      await _dataSubscription?.cancel();
      await _connectionSubscription?.cancel();
      _dataSubscription = null;
      _connectionSubscription = null;
      _connectedDevice = null;
      if (deviceConnected) {
        try {
          await result.device.disconnect();
        } catch (disconnectError) {
          _error =
              'Koneksi gagal: $error; pemutusan perangkat juga gagal: '
              '$disconnectError';
        }
      }
      _error ??= error.toString();
    } finally {
      _connecting = false;
      _notifyIfOpen();
    }
  }

  Future<void> disconnect() async {
    final device = _connectedDevice;
    if (device == null) return;

    _error = null;
    await _dataSubscription?.cancel();
    await _connectionSubscription?.cancel();
    _dataSubscription = null;
    _connectionSubscription = null;

    try {
      await device.disconnect();
      _connectedDevice = null;
      onConnectionChanged?.call(false);
    } catch (error) {
      _error = 'Gagal memutus koneksi: $error';
    }
    _notifyIfOpen();
  }

  void _handleData(List<int> bytes) {
    final payload = utf8.decode(bytes, allowMalformed: true).trim();
    if (payload.isEmpty || _closed) return;

    _lastPayload = payload;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        final data = Map<String, dynamic>.from(decoded);
        if (data.isNotEmpty) onSensorData(data);
      }
    } catch (_) {
      // Keep the latest payload visible even when it is not valid JSON.
    }
    _notifyIfOpen();
  }

  Future<void> _handleUnexpectedDisconnect(BluetoothDevice device) async {
    if (!identical(_connectedDevice, device)) return;

    await _dataSubscription?.cancel();
    await _connectionSubscription?.cancel();
    _dataSubscription = null;
    _connectionSubscription = null;
    _connectedDevice = null;
    _error = 'Koneksi ESP32 terputus. Pindai ulang untuk menyambungkan.';
    onConnectionChanged?.call(false);
    _notifyIfOpen();
  }

  void _notifyIfOpen() {
    if (!_closed) notifyListeners();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    try {
      await _dataSubscription?.cancel();
    } catch (error, stackTrace) {
      debugPrint('Gagal menghentikan langganan data BLE: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    try {
      await _connectionSubscription?.cancel();
    } catch (error, stackTrace) {
      debugPrint('Gagal menghentikan pemantauan koneksi BLE: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    final device = _connectedDevice;
    _connectedDevice = null;

    try {
      await device?.disconnect();
    } catch (error, stackTrace) {
      debugPrint('Gagal menutup koneksi BLE: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      await FlutterBluePlus.stopScan();
    } catch (error, stackTrace) {
      debugPrint('Gagal menghentikan pemindaian BLE: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    super.dispose();
  }
}
