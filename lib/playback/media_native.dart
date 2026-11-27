import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

bool get mediaOffline => false;
void resetMedia() {}
Future<void> saveMedia(String source, String scope) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  if (!manifest.listAssets().contains(source)) {
    throw StateError('Archivo no disponible');
  }
}

Future<void> removeMedia(String source, String scope) async {}
Future<VideoPlayerController> bundledController(
        String source, String scope) async =>
    VideoPlayerController.asset(source);
