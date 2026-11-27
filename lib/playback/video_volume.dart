import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'web_video_volume_stub.dart'
    if (dart.library.js_interop) 'web_video_volume.dart';

bool changeVideoVolume(VideoPlayerController controller, double level) {
  unawaited(
      controller.setVolume(level).catchError((Object error, StackTrace stack) {
    FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack));
  }));
  return applyWebVideoVolume(controller.dataSource, level);
}
