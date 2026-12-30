import 'package:flutter/services.dart';

/// Android features that need native code; see MainActivity.kt.
class Device {
  Device() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'importProgress') {
        _onProgress?.call(call.arguments as double);
      }
    });
  }

  static const _channel = MethodChannel('baikom/device');

  void Function(double)? _onProgress;

  /// Lets the user pick a file and copies it to [destination], reporting
  /// progress from 0 to 1. Returns the file's name, or null if cancelled.
  ///
  /// Throws a [PlatformException] if there isn't enough space or the copy fails.
  Future<String?> importFile(
    String destination, {
    void Function(double)? onProgress,
  }) async {
    _onProgress = onProgress;
    try {
      return await _channel.invokeMethod<String>('importFile', destination);
    } finally {
      _onProgress = null;
    }
  }

  /// Lets the user pick where to save [bytes]. Returns false if cancelled.
  Future<bool> saveFile(String name, Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('saveFile', {
        'name': name,
        'bytes': bytes,
      }) ??
      false;

  Future<void> keepScreenOn(bool on) =>
      _channel.invokeMethod('keepScreenOn', on);

  /// Asks to show notifications, which newer Android versions require.
  Future<void> requestNotifications() =>
      _channel.invokeMethod('requestNotifications');
}
