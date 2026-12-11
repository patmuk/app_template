import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// The time the OS lets the app run after it left the foreground, held by
/// the platform while the core writes on the way out.
abstract interface class BackgroundTime {
  /// The core answered its `background`: the OS may suspend the app.
  void release();
}

/// Nothing to hold: a test's, or a platform that does not suspend the app.
final class NoBackgroundTime implements BackgroundTime {
  const NoBackgroundTime();

  @override
  void release() {}
}

/// The platform's background time.
///
/// iOS suspends an app right after it entered the background, and Dart has
/// no call that asks for more time: the Runner's `BackgroundTimeChannel`
/// (`ios/Runner/AppDelegate.swift`) takes a background task the moment the
/// app enters it – before Dart hears that it left – and ends the oldest
/// one at each [release] (or at the OS's expiry).
///
/// Android holds nothing: a stopped app's process goes on running – the
/// freezer of cached processes waits seconds, the process is killed only
/// under memory pressure –, so a write of the state's few rows finishes.
/// A longer write would need a foreground service or WorkManager.
final class PlatformBackgroundTime implements BackgroundTime {
  PlatformBackgroundTime._();

  static const _channel = MethodChannel('app.myapp/background_time');

  /// The platform's, armed: from now on each entry into the background
  /// holds the app until [release].
  static Future<BackgroundTime> armed() async {
    if (Platform.isIOS) await _channel.invokeMethod<void>('arm');
    return PlatformBackgroundTime._();
  }

  @override
  void release() {
    if (Platform.isIOS) unawaited(_channel.invokeMethod<void>('release'));
  }
}
