import 'dart:convert';
import 'dart:js_interop';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

@JS('wnMediaIndex')
external JSPromise<JSString> _index(JSString source);
@JS('wnMediaOpen')
external JSPromise<JSString> _open(
    JSString metadata, JSString key, JSString scope);
@JS('wnMediaSave')
external JSPromise<JSAny?> _save(JSString metadata, JSString scope);
@JS('wnMediaRemove')
external JSPromise<JSAny?> _remove(JSString metadata, JSString scope);
@JS('wnMediaRelease')
external void _release(JSString url);
@JS('wnMediaReset')
external void resetMedia();
@JS('wnMediaOffline')
external bool _offline();
bool get mediaOffline => _offline();

Future<Map<String, dynamic>> _license(String source, String scope) async {
  final prefs = await SharedPreferences.getInstance();
  final stored = prefs.getString('video:$scope:$source');
  if (stored != null) return jsonDecode(stored) as Map<String, dynamic>;
  final metadata = (await _index(source.toJS).toDart).toDart;
  final id = jsonDecode(metadata)['id'] as String;
  final doc =
      await FirebaseFirestore.instance.collection('mediaKeys').doc(id).get();
  return {'metadata': metadata, 'key': doc.get('key') as String};
}

Future<void> saveMedia(String source, String scope) async {
  final license = await _license(source, scope);
  await _save((license['metadata'] as String).toJS, scope.toJS).toDart;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('video:$scope:$source', jsonEncode(license));
}

Future<void> removeMedia(String source, String scope) async {
  final prefs = await SharedPreferences.getInstance();
  final stored = prefs.getString('video:$scope:$source');
  if (stored == null) return;
  final metadata = jsonDecode(stored)['metadata'] as String;
  await _remove(metadata.toJS, scope.toJS).toDart;
  await prefs.remove('video:$scope:$source');
}

Future<VideoPlayerController> bundledController(
    String source, String scope) async {
  final license = await _license(source, scope);
  final url = await _open((license['metadata'] as String).toJS,
          (license['key'] as String).toJS, scope.toJS)
      .toDart;
  return _MediaController(url.toDart);
}

class _MediaController extends VideoPlayerController {
  _MediaController(this.url) : super.networkUrl(Uri.parse(url));
  final String url;

  @override
  Future<void> dispose() async {
    try {
      await super.dispose();
    } finally {
      _release(url.toJS);
    }
  }
}
