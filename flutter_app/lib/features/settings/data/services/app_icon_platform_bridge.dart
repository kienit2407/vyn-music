import 'package:flutter/services.dart';

import '../../domain/entities/settings_appearance.dart';

/// Platform host bridge for OS launcher icon switching.
abstract interface class AppIconPlatformBridge {
  Future<AppIconApplyStatus> apply(AppIconOptionEntity option);
}

/// Default `vyn/app_icon` MethodChannel bridge implemented by `MainActivity.kt`
/// (Android launcher aliases) and `AppDelegate.swift` (iOS alternate icons).
class MethodChannelAppIconBridge implements AppIconPlatformBridge {
  const MethodChannelAppIconBridge({
    MethodChannel? channel,
  }) : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel('vyn/app_icon');

  final MethodChannel _channel;

  @override
  Future<AppIconApplyStatus> apply(AppIconOptionEntity option) async {
    try {
      final result = await _channel.invokeMethod<bool>('setIcon', <String, Object?>{
        'id': option.id,
        'androidAlias': option.androidAlias,
        'iosAlternateName': option.iosAlternateName,
      });
      if (result == true) return AppIconApplyStatus.applied;
      return AppIconApplyStatus.failed;
    } on MissingPluginException {
      return AppIconApplyStatus.unsupported;
    } on PlatformException catch (error) {
      if (error.code == 'UNSUPPORTED') {
        return AppIconApplyStatus.unsupported;
      }
      return AppIconApplyStatus.failed;
    } on UnsupportedError {
      return AppIconApplyStatus.unsupported;
    }
  }
}
