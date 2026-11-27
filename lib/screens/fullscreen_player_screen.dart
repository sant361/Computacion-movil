import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:video_player/video_player.dart';

import '../playback/playback_support.dart';
import '../playback/video_volume.dart';

enum _SideGesture { brightness, volume }

class FullscreenPlayerScreen extends StatefulWidget {
  const FullscreenPlayerScreen({
    super.key,
    required this.controller,
    required this.onSeek,
    required this.onPlaybackTap,
    required this.fullscreen,
  });

  final VideoPlayerController controller;
  final VoidCallback onPlaybackTap;
  final bool fullscreen;
  final Future<void> Function(Duration position) onSeek;

  @override
  State<FullscreenPlayerScreen> createState() => _FullscreenPlayerScreenState();
}

class _FullscreenPlayerScreenState extends State<FullscreenPlayerScreen> {
  static const _controlsTimeout = Duration(seconds: 4);

  Timer? _hideControlsTimer;
  bool _controlsVisible = true;
  bool _nativeBrightness = false;
  bool _volumeAvailable = true;
  Future<void> _brightnessWrite = Future<void>.value();
  bool _brightnessChanged = false;
  bool _seeking = false;
  double _brightness = 1;
  double _gestureLevel = 0;
  _SideGesture? _activeGesture;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTick);
    if (widget.fullscreen) _setSystemUi();
    unawaited(_loadBrightness());
    _scheduleControlsHide();
  }

  @override
  void didUpdateWidget(FullscreenPlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTick);
      widget.controller.addListener(_onTick);
    }
    if (oldWidget.fullscreen != widget.fullscreen) {
      _setSystemUi();
      if (widget.fullscreen) {
        _controlsVisible = true;
        _scheduleControlsHide();
      } else {
        _hideControlsTimer?.cancel();
      }
    }
  }

  void _setSystemUi() {
    if (!kIsWeb) {
      unawaited(SystemChrome.setEnabledSystemUIMode(widget.fullscreen
          ? SystemUiMode.immersiveSticky
          : SystemUiMode.edgeToEdge));
    }
  }

  Future<void> _loadBrightness() async {
    if (kIsWeb) return;
    try {
      final brightness = await ScreenBrightness.instance.application;
      if (!mounted) return;
      setState(() {
        if (_activeGesture != _SideGesture.brightness &&
            brightness.isFinite &&
            brightness >= 0 &&
            brightness <= 1) {
          _brightness = brightness;
        }
        _nativeBrightness = true;
      });
    } on MissingPluginException {
      if (mounted) setState(() => _nativeBrightness = false);
    } on PlatformException {
      if (mounted) setState(() => _nativeBrightness = false);
    }
  }

  void _onTick() {
    if (!mounted) return;
    if (!widget.controller.value.isPlaying) {
      _hideControlsTimer?.cancel();
      _controlsVisible = true;
    }
    setState(() {});
  }

  void _scheduleControlsHide() {
    _hideControlsTimer?.cancel();
    if (!widget.fullscreen ||
        !widget.controller.value.isPlaying ||
        _activeGesture != null) {
      return;
    }
    _hideControlsTimer = Timer(_controlsTimeout, () {
      if (mounted && widget.controller.value.isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    setState(() => _controlsVisible = true);
    _scheduleControlsHide();
  }

  void _toggleControls() {
    if (!widget.fullscreen) {
      widget.onPlaybackTap();
      return;
    }
    if (_controlsVisible) {
      _hideControlsTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      _showControls();
    }
  }

  void _togglePlayback() {
    if (widget.controller.value.isPlaying) {
      unawaited(widget.controller.pause());
    } else {
      unawaited(widget.controller.play());
    }
    _showControls();
  }

  void _startSideGesture(_SideGesture gesture) {
    _hideControlsTimer?.cancel();
    setState(() {
      _activeGesture = gesture;
      _gestureLevel = gesture == _SideGesture.volume
          ? widget.controller.value.volume
          : _brightness;
    });
  }

  void _updateSideGesture(DragUpdateDetails details) {
    final gesture = _activeGesture;
    final height = context.size?.height ?? 0;
    if (gesture == null || height <= 0) return;

    final value = (_gestureLevel - (details.primaryDelta ?? 0) / (height * 0.7))
        .clamp(0.0, 1.0)
        .toDouble();
    setState(() {
      _gestureLevel = value;
      if (gesture == _SideGesture.volume) {
        _volumeAvailable = changeVideoVolume(widget.controller, value);
      } else {
        _brightness = value;
        if (_nativeBrightness) {
          _brightnessWrite =
              _brightnessWrite.then((_) => _setBrightness(value));
        }
      }
    });
  }

  Future<void> _setBrightness(double value) async {
    if (!mounted || !_nativeBrightness) return;
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(value);
      _brightnessChanged = true;
    } on MissingPluginException {
      if (mounted) setState(() => _nativeBrightness = false);
    } on PlatformException {
      if (mounted) setState(() => _nativeBrightness = false);
    }
  }

  void _endSideGesture() {
    setState(() => _activeGesture = null);
    _scheduleControlsHide();
  }

  Future<void> _seekBy(Duration offset) async {
    if (_seeking) return;
    setState(() => _seeking = true);
    try {
      await widget.onSeek(widget.controller.value.position + offset);
    } finally {
      if (mounted) {
        setState(() => _seeking = false);
        _scheduleControlsHide();
      }
    }
  }

  void _exitFullscreen() => Navigator.maybePop(context);

  Future<void> _restoreBrightness() async {
    await _brightnessWrite;
    if (!_brightnessChanged || kIsWeb) return;
    _brightnessChanged = false;
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } on MissingPluginException catch (error, stackTrace) {
      _reportBrightnessError(error, stackTrace);
    } on PlatformException catch (error, stackTrace) {
      _reportBrightnessError(error, stackTrace);
    }
  }

  void _reportBrightnessError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        context: ErrorDescription('while restoring screen brightness'),
      ),
    );
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    widget.controller.removeListener(_onTick);
    unawaited(_restoreBrightness());
    if (widget.fullscreen && !kIsWeb) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  Widget _buildGestureIndicator() {
    final gesture = _activeGesture;
    if (gesture == null) return const SizedBox.shrink();
    final isVolume = gesture == _SideGesture.volume;
    final available = !isVolume || _volumeAvailable;
    final level = isVolume ? widget.controller.value.volume : _brightness;
    return Positioned(
      top: 0,
      bottom: 0,
      left: isVolume ? 20 : null,
      right: isVolume ? null : 20,
      child: IgnorePointer(
        child: Center(
          child: Container(
            width: 76,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isVolume
                      ? (level == 0 ? Icons.volume_off : Icons.volume_up)
                      : Icons.brightness_6,
                  color: Colors.white,
                ),
                const SizedBox(height: 12),
                RotatedBox(
                  quarterTurns: 3,
                  child: SizedBox(
                    width: 100,
                    child: LinearProgressIndicator(
                      value: available ? level : 0,
                      backgroundColor: Colors.white30,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  available
                      ? '${(level * 100).round()}%'
                      : 'Usa los botones de volumen',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControls() {
    final controller = widget.controller;
    return IgnorePointer(
      ignoring: !_controlsVisible,
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Stack(
          children: [
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                key: const ValueKey('exit-fullscreen-button'),
                tooltip: 'Volver a pantalla normal',
                icon: const Icon(
                  Icons.fullscreen_exit,
                  color: Colors.white,
                  size: 32,
                ),
                onPressed: _exitFullscreen,
              ),
            ),
            Positioned(
              bottom: 16,
              left: 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlaybackSeekBar(
                    controller: controller,
                    onSeek: widget.onSeek,
                  ),
                  Row(
                    children: [
                      Text(
                        formatPlaybackTime(controller.value.position),
                        style: const TextStyle(color: Colors.white),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Retroceder 10 segundos',
                        icon: const Icon(Icons.replay_10, color: Colors.white),
                        onPressed: _seeking
                            ? null
                            : () => _seekBy(const Duration(seconds: -10)),
                      ),
                      IconButton(
                        tooltip: controller.value.isPlaying
                            ? 'Pausar'
                            : 'Reproducir',
                        icon: Icon(
                          controller.value.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                          color: Colors.white,
                        ),
                        onPressed: _togglePlayback,
                      ),
                      IconButton(
                        tooltip: 'Avanzar 10 segundos',
                        icon: const Icon(Icons.forward_10, color: Colors.white),
                        onPressed: _seeking
                            ? null
                            : () => _seekBy(const Duration(seconds: 10)),
                      ),
                      const Spacer(),
                      Text(
                        formatPlaybackTime(controller.value.duration),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gestureArea(_SideGesture gesture) {
    return GestureDetector(
      key: ValueKey('fullscreen-${gesture.name}-gesture-area'),
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onTap: _toggleControls,
      onVerticalDragStart: (_) => _startSideGesture(gesture),
      onVerticalDragUpdate: _updateSideGesture,
      onVerticalDragEnd: (_) => _endSideGesture(),
      onVerticalDragCancel: _endSideGesture,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      if (!_nativeBrightness && _brightness < 1)
        IgnorePointer(
          child: ColoredBox(
              color: Colors.black.withValues(alpha: (1 - _brightness) * 0.85)),
        ),
      Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: _gestureArea(_SideGesture.volume)),
        Expanded(
            child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
        )),
        Expanded(child: _gestureArea(_SideGesture.brightness)),
      ]),
      _buildGestureIndicator(),
      if (widget.fullscreen) SafeArea(child: _buildControls()),
    ]);
  }
}
