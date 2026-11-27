import 'dart:js_interop';

@JS('applyVideoVolume')
external JSBoolean _applyVideoVolume(JSString source, JSNumber level);

bool applyWebVideoVolume(String source, double level) =>
    _applyVideoVolume(source.toJS, level.toJS).toDart;
