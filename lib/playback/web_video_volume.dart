import 'dart:js_interop';

@JS('applyVideoVolume')
external JSBoolean _applyVideoVolume(JSNumber playerId, JSNumber level);

bool applyWebVideoVolume(int playerId, double level) =>
    _applyVideoVolume(playerId.toJS, level.toJS).toDart;
