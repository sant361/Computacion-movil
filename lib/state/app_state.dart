import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/catalog_item.dart';
import '../data/fruti_series_catalog.dart';
import '../services/account_settings_store.dart';
import '../playback/media.dart';
import '../services/progress_store.dart';
import '../services/profile_store.dart';
import '../services/catalog_store.dart';
import '../data/profile_details.dart';
export '../data/profile_details.dart';

/// Estado compartido simple de la app (sin paquetes externos de estado).
///
/// [appState] es una única instancia global: cualquier pantalla puede leer
/// appState.tokenBalance, y escuchar cambios envolviendo su UI en un
/// ListenableBuilder(listenable: appState, builder: (...) => ...).
///
/// El saldo de tokens y "Mi lista" se guardan en el almacenamiento local del
/// dispositivo (shared_preferences), así que sobreviven a cerrar la app.
/// El historial de movimientos de tokens NO se guarda (queda solo en memoria)
/// para mantener esto simple; guardarlo sería el siguiente paso natural.
class AppState extends ChangeNotifier {
  AppState(
      {ProgressStore? progressStore,
      ProfileStore? profileStore,
      CatalogStore? catalogStore,
      Future<bool> Function(String)? adminStatus,
      String? Function()? authenticatedUserId})
      : _adminStatus = adminStatus,
        _profileStore = profileStore ?? FirestoreProfileStore(),
        _catalogStore = catalogStore ?? FirestoreCatalogStore(),
        _progressStore = progressStore ?? FirestoreProgressStore(),
        _authenticatedUserId = authenticatedUserId ?? _firebaseUserId;

  static String? _firebaseUserId() =>
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;

  final ProgressStore _progressStore;
  final AccountSettingsStore _accountStore = const AccountSettingsStore();
  final String? Function() _authenticatedUserId;
  StreamSubscription<List<SyncedProgress>>? _progressSubscription;
  Timer? _syncTimer;
  final Map<String, Set<String>> _pendingProgress = {};
  bool _syncReady = false;
  Completer<void>? _firstProgressSnapshot;
  bool _flushingProgress = false;
  int _syncGeneration = 0;
  String? _progressSyncError;
  String? get progressSyncError => _progressSyncError;

  Future<void> _persistWatchHistory() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(
        'watchHistory',
        jsonEncode(_watchHistory.map(
          (scope, entries) => MapEntry(
              scope,
              entries.map((title, p) =>
                  MapEntry(title, [p.positionMs, p.durationMs, p.updatedAt]))),
        )));
    await prefs.setString(
        'viewedTitles',
        jsonEncode(_viewedTitles.map(
          (scope, titles) => MapEntry(scope, titles.toList()),
        )));
    await prefs.setString(
        'pendingWatchProgress',
        jsonEncode(_pendingProgress.map(
          (scope, titles) => MapEntry(scope, titles.toList()),
        )));
  }

  void _stopProgressSync() {
    _syncGeneration++;
    _progressSubscription?.cancel();
    _progressSubscription = null;
    _syncTimer?.cancel();
    _syncReady = false;
    if (_firstProgressSnapshot?.isCompleted == false) {
      _firstProgressSnapshot!.complete();
    }
    _firstProgressSnapshot = null;
    _progressSyncError = null;
  }

  bool _hasLocalProgress(String uid) => _watchHistory.entries.any((entry) {
        final scope = jsonDecode(entry.key) as List;
        return scope.isNotEmpty && scope.first == uid && entry.value.isNotEmpty;
      });

  void _ensureProgressSync() {
    if (_syncReady) return;
    if (_firstProgressSnapshot == null || _progressSyncError != null) {
      _startProgressSync();
    }
  }

  void _startProgressSync() {
    _stopProgressSync();
    final uid = _profileUserId;
    if (uid == null ||
        uid != _authenticatedUserId() ||
        (Firebase.apps.isEmpty && _progressStore is FirestoreProgressStore)) {
      return;
    }
    final generation = _syncGeneration;
    _firstProgressSnapshot = Completer<void>();
    _progressSubscription = _progressStore.watch(uid).listen((records) {
      if (generation != _syncGeneration || uid != _authenticatedUserId()) {
        return;
      }
      for (final record in records) {
        final scope = jsonEncode([uid, record.profile]);
        final history = _watchHistory.putIfAbsent(scope, () => {});
        final local = history[record.title];
        if (local == null || record.updatedAt >= local.updatedAt) {
          _rememberViewed(scope, _parentTitle(record.title), record.positionMs);
          history[record.title] = WatchProgress(
              record.positionMs, record.durationMs, record.updatedAt);
          _pendingProgress[scope]?.remove(record.title);
        }
      }
      // Migra historiales anteriores sin reemplazar datos ya existentes en nube.
      for (final entry in _watchHistory.entries) {
        if ((jsonDecode(entry.key) as List).first != uid) continue;
        for (final title in entry.value.keys) {
          if (entry.value[title]!.updatedAt == 0) {
            final legacy = entry.value[title]!;
            entry.value[title] =
                WatchProgress(legacy.positionMs, legacy.durationMs, 1);
            _pendingProgress.putIfAbsent(entry.key, () => {}).add(title);
          }
        }
      }
      _syncReady = true;
      if (_firstProgressSnapshot?.isCompleted == false) {
        _firstProgressSnapshot!.complete();
      }
      _progressSyncError = null;
      notifyListeners();
      unawaited(_persistWatchHistory().catchError((Object error) {
        if (generation != _syncGeneration) return;
        _progressSyncError =
            'No se pudo guardar el progreso en este dispositivo.';
        notifyListeners();
      }));
      unawaited(syncWatchProgress());
    }, onError: (Object error) {
      if (generation != _syncGeneration) return;
      _syncReady = false;
      if (_firstProgressSnapshot?.isCompleted == false) {
        _firstProgressSnapshot!.complete();
      }
      _progressSyncError = 'No se pudo sincronizar el progreso.';
      notifyListeners();
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_syncReady) {
        _startProgressSync();
      } else {
        unawaited(syncWatchProgress());
      }
    });
  }

  Future<WatchProgress?> prepareWatchProgress(String title) async {
    if (mediaOffline) return watchProgress(title);
    _ensureProgressSync();
    final first = _firstProgressSnapshot;
    if (!_syncReady && first != null) {
      try {
        await first.future.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        // Sin conexión, permite reproducir usando el progreso local.
      }
    }
    return watchProgress(title);
  }

  Future<void> retryProgressSync() async {
    _startProgressSync();
  }

  Future<void> syncWatchProgress() async {
    final uid = _profileUserId;
    if (!_syncReady ||
        _flushingProgress ||
        uid == null ||
        uid != _authenticatedUserId()) {
      return;
    }
    _flushingProgress = true;
    final generation = _syncGeneration;
    try {
      final work = _pendingProgress.entries
          .expand(
              (entry) => entry.value.map((title) => MapEntry(entry.key, title)))
          .toList();
      for (final entry in work) {
        if (generation != _syncGeneration || uid != _authenticatedUserId()) {
          return;
        }
        final scope = jsonDecode(entry.key) as List;
        if (scope[0] != uid || scope[1] is! String) continue;
        final progress = _watchHistory[entry.key]?[entry.value];
        if (progress == null) continue;
        await _progressStore.write(
            uid,
            SyncedProgress(
                profile: scope[1] as String,
                title: entry.value,
                positionMs: progress.positionMs,
                durationMs: progress.durationMs,
                updatedAt: progress.updatedAt));
        if (generation != _syncGeneration) return;
        if (identical(_watchHistory[entry.key]?[entry.value], progress)) {
          _pendingProgress[entry.key]?.remove(entry.value);
        }
      }
      if (generation != _syncGeneration) return;
      _progressSyncError = null;
      await _persistWatchHistory();
    } catch (_) {
      if (generation == _syncGeneration) {
        _progressSyncError =
            'Progreso guardado en este dispositivo. Sincronización pendiente.';
      }
    } finally {
      _flushingProgress = false;
      if (generation == _syncGeneration) notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopProgressSync();
    _stopProfileSync();
    _catalogTimer?.cancel();
    super.dispose();
  }

  final Future<bool> Function(String)? _adminStatus;
  final ProfileStore _profileStore;
  final CatalogStore _catalogStore;
  final Map<String, Map<String, ProfileDetails>> _profileData = {};
  final Set<String> _unlockedProfiles = {};
  final Set<String> _pendingProfiles = {};
  StreamSubscription<List<ProfileDetails>>? _profileSubscription;
  Timer? _profileTimer, _catalogTimer;
  int _profileGeneration = 0;
  bool _profileWriting = false;
  bool _selectionRequired = false, _leavingChild = false;
  bool _profileReadFailed = false;
  String? profileSyncError;
  final Map<String, Set<String>> _favoriteLists = {},
      _hiddenContinue = {},
      _hiddenHistory = {},
      _completed = {};
  final Map<String, Map<String, bool>> _ratings = {};
  List<AppNotification> _notifications = [];
  String? _notificationOwner;
  bool notificationsEnabled = true;

  bool get profileLocked =>
      _selectionRequired ||
      (_activeProfile != null &&
          (profileDetails(_activeProfile!).deleted ||
              (profileDetails(_activeProfile!).hasPin &&
                  !_unlockedProfiles.contains(_activeProfile))));
  ProfileDetails profileDetails(String name) =>
      _profileData[_profileUserId]?[name] ??
      ProfileDetails(
          name: name,
          isChild: name == 'Kids',
          maxRating: name == 'Kids' ? 'TP' : '+18');
  String _parentTitle(String key) {
    for (final item in _catalog) {
      if (item.title == key ||
          item.episodes.any((e) => e.progressKey(item.title) == key)) {
        return item.title;
      }
    }
    return key.split(' · T').first;
  }

  Set<String> get _currentFavorites => _profileUserId == null
      ? _myList
      : _favoriteLists.putIfAbsent(playbackScope, () => {});
  List<String> get myListTitles =>
      _currentFavorites.where((t) => catalogItem(t) != null).toList();
  bool? ratingFor(String title) =>
      _ratings[playbackScope]?[_parentTitle(title)];
  Future<void> setContentRating(String title, bool? liked) async {
    if (profileLocked || catalogItem(title) == null) return;
    final ratings = _ratings.putIfAbsent(playbackScope, () => {});
    if (liked == null) {
      ratings.remove(_parentTitle(title));
    } else {
      ratings[_parentTitle(title)] = liked;
    }
    notifyListeners();
    await _persistLibrary();
  }

  WatchProgress? continueProgress(CatalogItem item) {
    final keys = [
      item.title,
      ...item.episodes.map((e) => e.progressKey(item.title))
    ];
    final rows = keys
        .where((k) => !(_hiddenContinue[playbackScope] ?? {}).contains(k))
        .map(watchProgress)
        .whereType<WatchProgress>()
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return rows.isEmpty ? null : rows.first;
  }

  CatalogEpisode? mostRecentEpisode(CatalogItem item) {
    final rows = item.episodes
        .where((e) =>
            watchProgress(e.progressKey(item.title)) != null &&
            !(_hiddenContinue[playbackScope] ?? {})
                .contains(e.progressKey(item.title)))
        .toList()
      ..sort((a, b) => watchProgress(b.progressKey(item.title))!
          .updatedAt
          .compareTo(watchProgress(a.progressKey(item.title))!.updatedAt));
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> removeFromContinueWatching(String title) async {
    final keys = (_watchHistory[playbackScope] ?? {})
        .keys
        .where((k) => k == title || _parentTitle(k) == title)
        .toList();
    _hiddenContinue.putIfAbsent(playbackScope, () => {}).addAll(keys);
    for (final key in keys) {
      final p = _watchHistory[playbackScope]![key]!;
      await saveWatchProgress(
          key, Duration.zero, Duration(milliseconds: p.durationMs),
          scope: playbackScope);
      _hiddenContinue.putIfAbsent(playbackScope, () => {}).add(key);
    }
    notifyListeners();
    await _persistLibrary();
    unawaited(syncWatchProgress());
  }

  List<HistoryEntry> get viewingHistory {
    final entries = <HistoryEntry>[];
    for (final entry
        in (_watchHistory[playbackScope] ?? <String, WatchProgress>{})
            .entries) {
      if (catalogItem(entry.key) == null ||
          (_hiddenHistory[playbackScope] ?? {}).contains(entry.key)) {
        continue;
      }
      final p = entry.value;
      if (p.positionMs == 0 &&
          !(_viewedTitles[playbackScope] ?? {})
              .contains(_parentTitle(entry.key))) {
        continue;
      }
      entries.add(HistoryEntry(entry.key, p.positionMs, p.durationMs,
          p.updatedAt, (_completed[playbackScope] ?? {}).contains(entry.key)));
    }
    entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List.unmodifiable(entries);
  }

  Future<void> clearViewingHistory() async {
    final keys = (_watchHistory[playbackScope] ?? {}).keys.toList();
    for (final key in keys) {
      final p = _watchHistory[playbackScope]![key]!;
      await saveWatchProgress(
          key, Duration.zero, Duration(milliseconds: p.durationMs),
          scope: playbackScope);
    }
    _viewedTitles.remove(playbackScope);
    _hiddenHistory.putIfAbsent(playbackScope, () => {}).addAll(keys);
    _completed.remove(playbackScope);
    notifyListeners();
    await _persistWatchHistory();
    await _persistLibrary();
    unawaited(syncWatchProgress());
  }

  Future<void> _persistLibrary() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    for (final pair in {
      'favoriteLists': _favoriteLists,
      'hiddenContinue': _hiddenContinue,
      'hiddenHistory': _hiddenHistory,
      'completedPlayback': _completed
    }.entries) {
      await prefs.setString(pair.key,
          jsonEncode(pair.value.map((k, v) => MapEntry(k, v.toList()))));
    }
    await prefs.setString('contentRatings', jsonEncode(_ratings));
    final uid = _notificationOwner;
    if (uid != null) {
      await prefs.setString('releaseNotifications:$uid',
          jsonEncode(_notifications.map((n) => n.toJson()).toList()));
      await prefs.setBool(
          'releaseNotificationsEnabled:$uid', notificationsEnabled);
    }
  }

  Future<void> _loadLibrary() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    for (final pair in {
      'favoriteLists': _favoriteLists,
      'hiddenContinue': _hiddenContinue,
      'hiddenHistory': _hiddenHistory,
      'completedPlayback': _completed
    }.entries) {
      pair.value.clear();
      try {
        final raw = jsonDecode(prefs.getString(pair.key) ?? '{}') as Map;
        for (final entry in raw.entries) {
          pair.value[entry.key as String] =
              (entry.value as List).cast<String>().toSet();
        }
      } catch (_) {
        pair.value.clear();
      }
    }
    if (!prefs.containsKey('favoritesMigrated') &&
        _profileUserId != null &&
        _myList.isNotEmpty) {
      _currentFavorites.addAll(_myList);
      await prefs.setBool('favoritesMigrated', true);
      await _persistLibrary();
    }
    _ratings.clear();
    try {
      final raw = jsonDecode(prefs.getString('contentRatings') ?? '{}') as Map;
      for (final e in raw.entries) {
        _ratings[e.key as String] = Map<String, bool>.from(e.value as Map);
      }
    } catch (_) {
      _ratings.clear();
    }
    final uid = _profileUserId ?? _authenticatedUserId() ?? 'local';
    _notificationOwner = uid;
    notificationsEnabled =
        prefs.getBool('releaseNotificationsEnabled:$uid') ?? true;
    try {
      _notifications =
          (jsonDecode(prefs.getString('releaseNotifications:$uid') ?? '[]')
                  as List)
              .map((e) =>
                  AppNotification.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
    } catch (_) {
      _notifications = [];
    }
  }

  List<AppNotification> get notifications => notificationsEnabled
      ? _notifications
          .where((n) => catalogItem(n.contentTitle) != null)
          .toList()
      : const [];
  Future<void> setNotificationsEnabled(bool enabled) async {
    notificationsEnabled = enabled;
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> markNotificationRead(String id) async {
    _notifications = _notifications
        .map((n) => n.id == id
            ? AppNotification(n.id, n.title, n.detail, n.contentTitle, true)
            : n)
        .toList();
    notifyListeners();
    await _persistLibrary();
  }

  Future<void> _detectReleases(List<CatalogItem> items) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final uid = _authenticatedUserId() ?? _profileUserId ?? 'local';
    if (_notificationOwner != uid) {
      _notificationOwner = uid;
      notificationsEnabled =
          prefs.getBool('releaseNotificationsEnabled:$uid') ?? true;
      try {
        _notifications = (jsonDecode(
                prefs.getString('releaseNotifications:$uid') ?? '[]') as List)
            .map((n) =>
                AppNotification.fromJson(Map<String, dynamic>.from(n as Map)))
            .toList();
      } catch (_) {
        _notifications = [];
      }
    }
    final key = 'knownReleases:$uid';
    final previous = prefs.getStringList(key);
    final known = previous?.toSet() ?? <String>{};
    final next = <String>{};
    for (final item in items) {
      final id = item.id.isEmpty ? item.title : item.id;
      final releases = {
        id: 'Nuevo título: ${item.title}',
        for (final e in item.episodes)
          '$id:${e.id.isEmpty ? e.progressKey(item.title) : e.id}':
              'Nuevo episodio: ${e.title}'
      };
      for (final release in releases.entries) {
        next.add(release.key);
        if (previous != null &&
            !known.contains(release.key) &&
            notificationsEnabled) {
          _notifications.insert(
              0,
              AppNotification(
                  release.key, release.value, item.title, item.title, false));
        }
      }
    }
    if (_notifications.length > 100) {
      _notifications = _notifications.take(100).toList();
    }
    await prefs.setStringList(key, next.toList());
    await _persistLibrary();
  }

  Future<void> _loadProfileDetails() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final uid = _profileUserId!;
    _selectionRequired = prefs.getBool('profileSelection:$uid') ?? false;
    _leavingChild = prefs.getBool('leavingChild:$uid') ?? false;
    final result = <String, ProfileDetails>{};
    try {
      final raw =
          jsonDecode(prefs.getString('profileDetails:$uid') ?? '{}') as Map;
      for (final e in raw.entries) {
        result[e.key as String] =
            ProfileDetails.fromJson(Map<String, dynamic>.from(e.value as Map));
      }
    } catch (_) {
      result.clear();
    }
    for (final name in _profiles) {
      result.putIfAbsent(
          name,
          () => ProfileDetails(
              name: name,
              isChild: name == 'Kids',
              maxRating: name == 'Kids' ? 'TP' : '+18'));
    }
    _profileData[uid] = result;
    _pendingProfiles
      ..clear()
      ..addAll(prefs.getStringList('pendingProfiles:$uid') ?? []);
  }

  Future<void> _persistProfileDetails() async {
    final uid = _profileUserId;
    if (uid == null) return;
    final data = jsonEncode(
        (_profileData[uid] ?? {}).map((k, v) => MapEntry(k, v.toJson())));
    final pending = _pendingProfiles.toList(), names = _profiles.toList();
    final active = _activeProfile,
        selection = _selectionRequired,
        leaving = _leavingChild;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString('profileDetails:$uid', data);
    await prefs.setStringList('pendingProfiles:$uid', pending);
    await prefs.setStringList(_profilesKey(uid), names);
    await prefs.setBool('profileSelection:$uid', selection);
    await prefs.setBool('leavingChild:$uid', leaving);
    if (active != null) await prefs.setString(_activeProfileKey(uid), active);
  }

  Future<void> _saveProfile(ProfileDetails profile) async {
    final uid = _profileUserId;
    if (uid == null) throw StateError('Selecciona una cuenta.');
    _profileData.putIfAbsent(uid, () => {})[profile.name] = profile;
    _pendingProfiles.add(profile.name);
    await _persistProfileDetails();
    unawaited(_flushProfiles());
  }

  Future<void> configureProfile(String name,
      {String? avatar, bool? isChild, String? maxRating, String? pin}) async {
    if (profileDetails(_activeProfile ?? '').isChild || profileLocked) {
      throw StateError('Usa un perfil adulto para gestionar perfiles.');
    }
    final old = profileDetails(name);
    if (old.hasPin && !_unlockedProfiles.contains(name)) {
      throw StateError('Introduce el PIN del perfil.');
    }
    if (!_profiles.contains(name)) throw StateError('El perfil no existe.');
    if (maxRating != null && !parentalRatings.contains(maxRating)) {
      throw ArgumentError('Clasificación no válida.');
    }
    if (pin != null && pin.isNotEmpty && !RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError('El PIN debe tener de 4 a 6 dígitos.');
    }
    final becomingChild = (isChild ?? old.isChild) && !old.isChild;
    final removingAdultPin = !old.isChild && old.hasPin && pin == '';
    // Poner o cambiar el PIN de un perfil que ya es infantil siempre se permite.
    if ((becomingChild || removingAdultPin) &&
        !_profiles.any((other) =>
            other != name &&
            !profileDetails(other).isChild &&
            profileDetails(other).hasPin)) {
      throw StateError(
          'Conserva un perfil adulto con PIN antes de activar un perfil infantil.');
    }
    var hash = old.pinHash, salt = old.pinSalt;
    if (pin != null) {
      if (pin.isEmpty) {
        hash = '';
        salt = '';
      } else {
        final encoded = await ProfileDetails.encodePin(pin);
        hash = encoded[0];
        salt = encoded[1];
      }
    }
    await _saveProfile(ProfileDetails(
        name: name,
        avatar: avatar ?? old.avatar,
        isChild: isChild ?? old.isChild,
        maxRating: maxRating ?? (isChild == true ? 'TP' : old.maxRating),
        pinHash: hash,
        pinSalt: salt,
        updatedAt: DateTime.now().microsecondsSinceEpoch));
    notifyListeners();
  }

  Future<bool> verifyProfilePin(String name, String pin) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final key = 'pinAttempts:${_profileUserId ?? "local"}:$name';
    final now = DateTime.now().millisecondsSinceEpoch;
    if ((prefs.getInt('$key:lockedUntil') ?? 0) > now) return false;
    final valid = await profileDetails(name).verifyPin(pin);
    if (valid) {
      _unlockedProfiles.add(name);
      await prefs.remove(key);
      return true;
    }
    final attempts = (prefs.getInt(key) ?? 0) + 1;
    await prefs.setInt(key, attempts % 5);
    if (attempts >= 5) await prefs.setInt('$key:lockedUntil', now + 30000);
    return false;
  }

  void _stopProfileSync() {
    _profileGeneration++;
    _profileSubscription?.cancel();
    _profileSubscription = null;
    _profileTimer?.cancel();
    profileSyncError = null;
  }

  void _startProfileSync() {
    _stopProfileSync();
    final uid = _profileUserId;
    if (uid == null ||
        uid != _authenticatedUserId() ||
        (Firebase.apps.isEmpty && _profileStore is FirestoreProfileStore)) {
      return;
    }
    final generation = _profileGeneration;
    _profileReadFailed = false;
    _profileSubscription = _profileStore.watch(uid).listen((remote) {
      if (generation != _profileGeneration || uid != _authenticatedUserId()) {
        return;
      }
      final previousWasChild =
          profileDetails(_activeProfile ?? '').isChild || _leavingChild;
      final records = _profileData.putIfAbsent(uid, () => {});
      for (final p in remote) {
        final old = records[p.name];
        if (old == null || p.updatedAt >= old.updatedAt) {
          if (old?.pinHash != p.pinHash) _unlockedProfiles.remove(p.name);
          records[p.name] = p;
          _pendingProfiles.remove(p.name);
        }
      }
      for (final p in records.values) {
        if (p.updatedAt == 0 && !remote.any((r) => r.name == p.name)) {
          _pendingProfiles.add(p.name);
        }
      }
      _profiles =
          records.values.where((p) => !p.deleted).map((p) => p.name).toList();
      if (!_profiles.contains(_activeProfile)) {
        _leavingChild = previousWasChild;
        _selectionRequired = true;
        _activeProfile = null;
      }
      profileSyncError = null;
      notifyListeners();
      unawaited(_persistProfileDetails());
      unawaited(_flushProfiles());
    }, onError: (Object e) {
      if (generation == _profileGeneration) {
        _profileReadFailed = true;
        profileSyncError = 'No se pudieron sincronizar los perfiles.';
        notifyListeners();
      }
    });
    _profileTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_profileReadFailed) {
        _startProfileSync();
        return;
      }
      unawaited(_flushProfiles());
      unawaited(_flushPlaybackEvents());
    });
  }

  Future<void> retryProfileSync() async {
    _startProfileSync();
  }

  Future<void> _flushProfiles() async {
    final uid = _profileUserId;
    if (uid == null ||
        uid != _authenticatedUserId() ||
        _profileWriting ||
        (Firebase.apps.isEmpty && _profileStore is FirestoreProfileStore)) {
      return;
    }
    _profileWriting = true;
    final generation = _profileGeneration;
    try {
      for (final name in _pendingProfiles.toList()) {
        if (generation != _profileGeneration || uid != _authenticatedUserId()) {
          return;
        }
        final p = _profileData[uid]?[name];
        if (p == null) continue;
        await _profileStore.write(uid, p);
        if (generation != _profileGeneration) return;
        if (identical(_profileData[uid]?[name], p)) {
          _pendingProfiles.remove(name);
        }
      }
      profileSyncError = null;
      await _persistProfileDetails();
    } catch (_) {
      if (generation == _profileGeneration) {
        profileSyncError = 'Perfiles guardados aquí. Sincronización pendiente.';
      }
    } finally {
      _profileWriting = false;
      if (generation == _profileGeneration) notifyListeners();
    }
  }

  Future<void> recordPlayback(String title, String genre) async {
    if (catalogItem(title) == null || profileLocked) return;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final uid = _authenticatedUserId();
    if (uid == null) return;
    final key = 'playbackEvents:$uid';
    final pending = (jsonDecode(prefs.getString(key) ?? '[]') as List);
    pending.add({
      'id': '${DateTime.now().microsecondsSinceEpoch}',
      'title': title,
      'genre': genre
    });
    await prefs.setString(key, jsonEncode(pending));
    unawaited(_flushPlaybackEvents());
  }

  bool _sendingEvents = false;
  Future<void> _flushPlaybackEvents() async {
    final uid = _authenticatedUserId();
    if (uid == null || Firebase.apps.isEmpty || _sendingEvents) return;
    _sendingEvents = true;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final key = 'playbackEvents:$uid';
      final pending = (jsonDecode(prefs.getString(key) ?? '[]') as List);
      for (final raw in pending) {
        if (_authenticatedUserId() != uid) return;
        final e = Map<String, dynamic>.from(raw as Map);
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('playEvents')
            .doc(e['id'] as String)
            .set({
          'title': e['title'],
          'genre': e['genre'],
          'createdAt': FieldValue.serverTimestamp()
        }).timeout(const Duration(seconds: 10));
        final latest = (jsonDecode(prefs.getString(key) ?? '[]') as List)
          ..removeWhere((v) => v['id'] == e['id']);
        await prefs.setString(key, jsonEncode(latest));
      }
    } catch (_) {
    } finally {
      _sendingEvents = false;
    }
  }

  static const _tokenBalanceKey = 'tokenBalance';
  static const _myListKey = 'myList';
  static const _isLoggedInKey = 'isLoggedIn';
  String get _downloadsKey => 'offlineTitles:$playbackScope';
  static const _languageCodeKey = 'languageCode';
  static const _supportedLanguages = {'es', 'en', 'fr'};

  SharedPreferences? _prefs;
  final Map<String, Map<String, WatchProgress>> _watchHistory = {};
  final Map<String, Set<String>> _viewedTitles = {};

  bool get hasViewingHistory => _catalog
      .any((item) => (_viewedTitles[playbackScope] ?? {}).contains(item.title));

  List<CatalogItem> get recommendations {
    final viewed = _viewedTitles[playbackScope] ?? <String>{};
    final genres = <String, int>{};
    final titles = {for (final item in _catalog) item.title: item.genre};
    for (final title in viewed) {
      final genre = titles[title];
      if (genre != null) genres[genre] = (genres[genre] ?? 0) + 1;
    }
    for (final entry in (_ratings[playbackScope] ?? <String, bool>{}).entries) {
      final genre = titles[entry.key];
      if (genre != null) {
        genres[genre] = (genres[genre] ?? 0) + (entry.value ? 2 : -2);
      }
    }
    final candidates = {
      for (final item in catalog)
        if (!viewed.contains(item.title) &&
            continueProgress(item) == null &&
            ratingFor(item.title) != false)
          item.title: item,
    }.values.toList();
    candidates.sort((a, b) {
      final preference = (genres[b.genre] ?? 0).compareTo(genres[a.genre] ?? 0);
      if (preference != 0) return preference;
      final year = b.year.compareTo(a.year);
      return year != 0 ? year : a.title.compareTo(b.title);
    });
    return List.unmodifiable(candidates.take(8));
  }

  void _rememberViewed(String scope, String title, int positionMs) {
    if (positionMs >= 1000) {
      _viewedTitles.putIfAbsent(scope, () => {}).add(title);
    }
  }

  String get playbackScope => jsonEncode([_profileUserId, _activeProfile]);

  WatchProgress? watchProgress(String title) {
    final progress = _watchHistory[playbackScope]?[title];
    return progress != null && progress.positionMs > 0 ? progress : null;
  }

  Future<void> saveWatchProgress(
    String title,
    Duration position,
    Duration duration, {
    required String scope,
  }) async {
    if (duration.inMilliseconds <= 0) return;
    final history = _watchHistory.putIfAbsent(scope, () => {});
    final milliseconds =
        position.inMilliseconds.clamp(0, duration.inMilliseconds);
    _rememberViewed(scope, _parentTitle(title), milliseconds);
    if (milliseconds >= duration.inMilliseconds - 250) {
      _completed.putIfAbsent(scope, () => {}).add(title);
    } else if (milliseconds == 0) {
      _completed[scope]?.remove(title);
    }
    _hiddenContinue[scope]?.remove(title);
    _hiddenHistory[scope]?.remove(title);
    final previous = history[title]?.updatedAt ?? 0;
    final now = DateTime.now().microsecondsSinceEpoch;
    final updated = now > previous ? now : previous + 1;
    history[title] = WatchProgress(
        milliseconds >= duration.inMilliseconds - 250 ? 0 : milliseconds,
        duration.inMilliseconds,
        updated);
    _pendingProgress.putIfAbsent(scope, () => {}).add(title);
    notifyListeners();
    await _persistWatchHistory();
    await _persistLibrary();
    _ensureProgressSync();
  }

  void _loadWatchHistory(SharedPreferences prefs) {
    _watchHistory.clear();
    _pendingProgress.clear();
    _viewedTitles.clear();
    try {
      final viewed = jsonDecode(prefs.getString('viewedTitles') ?? '{}') as Map;
      for (final entry in viewed.entries) {
        _viewedTitles[entry.key as String] =
            (entry.value as List).cast<String>().toSet();
      }
    } catch (_) {
      _viewedTitles.clear();
    }
    try {
      final pending =
          jsonDecode(prefs.getString('pendingWatchProgress') ?? '{}') as Map;
      for (final entry in pending.entries) {
        _pendingProgress[entry.key as String] =
            (entry.value as List).cast<String>().toSet();
      }
      final scopes = jsonDecode(prefs.getString('watchHistory') ?? '{}') as Map;
      for (final entry in scopes.entries) {
        final history = <String, WatchProgress>{};
        for (final item in (entry.value as Map).entries) {
          final values = item.value as List;
          final position = values[0] as int;
          final duration = values[1] as int;
          _rememberViewed(
              entry.key as String, _parentTitle(item.key as String), position);
          if (position >= 0 && duration > position) {
            history[item.key as String] = WatchProgress(
                position, duration, values.length > 2 ? values[2] as int : 0);
          }
        }
        _watchHistory[entry.key as String] = history;
      }
    } catch (_) {
      _watchHistory.clear();
    }
  }

  String _languageCode = 'es';
  String get languageCode => _languageCode;

  String? _paymentUserId;
  List<Map<String, String>> _paymentMethods = [];
  List<Map<String, String>> get paymentMethods =>
      List.unmodifiable(_paymentMethods);

  // Mientras se carga desde Firestore (o si falla la conexión), la app
  // muestra este catálogo de muestra para que nunca se vea vacía.
  List<CatalogItem> _catalog = [
    ...sampleCatalog,
    ...frutiSeriesCatalog,
  ];

  /// Catálogo visible: ya sin lo que supere la clasificación máxima del
  /// control parental.
  List<CatalogItem> get catalog {
    if (profileLocked) return const [];
    var limit = parentalRatings.indexOf(_parentalMaxRating);
    final details = profileDetails(_activeProfile ?? '');
    if (details.isChild) {
      final childLimit = parentalRatings.indexOf(details.maxRating);
      limit = childLimit < limit ? childLimit : limit;
    }
    return List.unmodifiable(
      _catalog.where((item) => parentalRatings.indexOf(item.rating) <= limit),
    );
  }

  // Administrador: existe un documento admins/{uid} en Firestore para esta cuenta.
  bool _isAdmin = false;
  bool get isAdmin =>
      _isAdmin &&
      !profileDetails(_activeProfile ?? "").isChild &&
      !profileLocked;

  /// Consulta si la cuenta es administradora. Si falla (sin conexión, sin
  /// permisos), se asume que NO lo es.
  Future<void> loadAdminStatus(String userId) async {
    try {
      if (_adminStatus != null) {
        _isAdmin = await _adminStatus!(userId);
        notifyListeners();
        return;
      }
      final doc = await FirebaseFirestore.instance
          .collection('admins')
          .doc(userId)
          .get();
      _isAdmin = doc.exists;
    } catch (_) {
      _isAdmin = false;
    }
    notifyListeners();
  }

  // Control parental (se guarda por cuenta, igual que los perfiles).
  String? _parentalUserId;
  String _parentalMaxRating = '+18';
  bool _parentalRestrictByProfile = true;
  bool _parentalBlockPurchases = false;
  String _parentalPin = '';
  String get parentalMaxRating => _parentalMaxRating;
  bool get parentalRestrictByProfile => _parentalRestrictByProfile;
  bool get parentalBlockPurchases => _parentalBlockPurchases;
  String get parentalPin => _parentalPin;

  String? _profileUserId;
  List<String> _profiles = [];
  List<String> get profiles => List.unmodifiable(_profiles);
  String? _activeProfile;
  String? get activeProfile => _activeProfile;

  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  int _tokenBalance = 1250;
  int get tokenBalance => _tokenBalance;

  final List<Map<String, String>> _tokenHistory = [
    {'titulo': 'Anuncio visto', 'valor': '+50'},
    {'titulo': 'Desbloqueo capítulo 12', 'valor': '-120'},
    {'titulo': 'Juego · Trivia', 'valor': '+80'},
  ];
  List<Map<String, String>> get tokenHistory =>
      List.unmodifiable(_tokenHistory);

  final Set<String> _myList = {};
  bool isInMyList(String contentTitle) =>
      _currentFavorites.contains(contentTitle);

  final Set<String> _downloading = {};
  List<String> get downloads => (_prefs?.getStringList(_downloadsKey) ?? [])
      .where((title) => catalogItem(title) != null).toList();
  bool isDownloaded(String title) => downloads.contains(title);
  bool isDownloading(String title) => _downloading.contains('$playbackScope:$title');
  List<String> _sources(CatalogItem item) => item.episodes.isEmpty
      ? [item.videoUrl] : item.episodes.map((e) => e.videoUrl).toList();
  bool canDownload(CatalogItem item) => _sources(item).every((source) =>
      sampleCatalog.first.episodes.any((e) => source == e.videoUrl));

  /// Carga el estado guardado en el dispositivo. Llamar una vez al inicio,
  /// antes de runApp(), para que la app abra ya con los datos reales.
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _restoreCatalogCache(_prefs!);
    _loadWatchHistory(_prefs!);
    await _loadLibrary();
    _tokenBalance = _prefs!.getInt(_tokenBalanceKey) ?? _tokenBalance;
    _isLoggedIn = _prefs!.getBool(_isLoggedInKey) ?? false;
    _languageCode = _prefs!.getString(_languageCodeKey) ?? _languageCode;
    final savedList = _prefs!.getStringList(_myListKey);
    if (savedList != null) {
      _myList
        ..clear()
        ..addAll(savedList);
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setInt(_tokenBalanceKey, _tokenBalance);
    await prefs.setStringList(_myListKey, _myList.toList());
  }

  Future<void> downloadContent(String title) async {
    final item = catalogItem(title);
    if (item == null || !canDownload(item)) throw StateError('Sin video para descargar');
    final scope = playbackScope, key = _downloadsKey, task = '$scope:$title';
    if (!_downloading.add(task)) return;
    notifyListeners();
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      for (final source in _sources(item)) {
        if (scope != playbackScope) throw StateError('El perfil cambió');
        await saveMedia(source, scope);
      }
      final saved = {...?prefs.getStringList(key), title};
      await prefs.setStringList(key, saved.toList());
    } finally {
      _downloading.remove(task);
      notifyListeners();
    }
  }

  Future<void> removeDownload(String title) async {
    final item = catalogItem(title), scope = playbackScope, key = _downloadsKey;
    final task = '$scope:$title';
    if (item == null || !_downloading.add(task)) return;
    notifyListeners();
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setStringList(key, (prefs.getStringList(key) ?? [])..remove(title));
      for (final source in _sources(item)) {
        await removeMedia(source, scope);
      }
    } finally {
      _downloading.remove(task);
      notifyListeners();
    }
  }

  /// Marca la sesión como iniciada y lo recuerda en el dispositivo.
  /// Las credenciales las valida Firebase Authentication antes de llamar a
  /// este método; aquí solo se recuerda que la sesión está iniciada.
  Future<void> login() async {
    _isLoggedIn = true;
    notifyListeners();
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setBool(_isLoggedInKey, true);
  }

  Future<void> logout() async {
    resetMedia();
    _stopProgressSync();
    _stopProfileSync();
    _catalogTimer?.cancel();
    _unlockedProfiles.clear();
    _selectionRequired = false;
    _leavingChild = false;
    _notifications = [];
    _notificationOwner = null;
    notificationsEnabled = true;
    _isLoggedIn = false;
    _paymentUserId = null;
    _paymentMethods = [];
    _profileUserId = null;
    _profiles = [];
    _activeProfile = null;
    _isAdmin = false;
    _parentalUserId = null;
    _parentalMaxRating = '+18';
    _parentalRestrictByProfile = true;
    _parentalBlockPurchases = false;
    _parentalPin = '';
    notifyListeners();
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setBool(_isLoggedInKey, false);
  }

  void addTokens(int amount, {required String reason}) {
    _tokenBalance += amount;
    _tokenHistory.insert(0, {'titulo': reason, 'valor': '+$amount'});
    notifyListeners();
    _persist();
    unawaited(_pushAccountSettings());
  }

  bool spendTokens(int amount, {required String reason}) {
    if (amount > _tokenBalance) return false;
    _tokenBalance -= amount;
    _tokenHistory.insert(0, {'titulo': reason, 'valor': '-$amount'});
    notifyListeners();
    _persist();
    unawaited(_pushAccountSettings());
    return true;
  }

  void toggleMyList(String contentTitle) {
    if (_currentFavorites.contains(contentTitle)) {
      _currentFavorites.remove(contentTitle);
    } else {
      _currentFavorites.add(contentTitle);
    }
    notifyListeners();
    unawaited(_persistLibrary());
    if (_profileUserId == null) unawaited(_persist());
  }

  /// Cambia el idioma de la app si [code] es uno de los soportados
  /// ('es', 'en', 'fr'). Un código desconocido se ignora y se conserva
  /// el idioma actual.
  Future<void> setLanguage(String code) async {
    if (!_supportedLanguages.contains(code)) return;
    _languageCode = code;
    notifyListeners();
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(_languageCodeKey, code);
  }

  String _paymentMethodsKey(String userId) => 'paymentMethods:$userId';

  /// Carga los métodos de pago guardados para [userId]. Se guardan por
  /// cuenta (nunca el número completo ni el CVV, solo los últimos 4
  /// dígitos) para que cada usuario vea solo los suyos.
  Future<void> loadPaymentMethods(String userId) async {
    _paymentUserId = userId;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final raw = prefs.getString(_paymentMethodsKey(userId));
    if (raw == null) {
      _paymentMethods = [];
    } else {
      final decoded = jsonDecode(raw) as List;
      _paymentMethods =
          decoded.map((e) => Map<String, String>.from(e as Map)).toList();
    }
    notifyListeners();
  }

  Future<void> _persistPaymentMethods() async {
    final userId = _paymentUserId;
    if (userId == null) return;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(
        _paymentMethodsKey(userId), jsonEncode(_paymentMethods));
  }

  /// Agrega un método de pago nuevo. Solo se guardan los últimos 4
  /// dígitos de la tarjeta, nunca el número completo ni el CVV.
  Future<void> addPaymentMethod({
    required String last4,
    required String brand,
    required String expiry,
    required String holder,
    required bool isDefault,
  }) async {
    if (isDefault) {
      for (final m in _paymentMethods) {
        m['principal'] = 'false';
      }
    }
    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${_paymentMethods.length}';
    _paymentMethods.add({
      'id': id,
      'nombre': '$brand •••• $last4',
      'detalle': 'Vence $expiry',
      'last4': last4,
      'brand': brand,
      'expiry': expiry,
      'holder': holder,
      'principal': (isDefault || _paymentMethods.isEmpty) ? 'true' : 'false',
    });
    notifyListeners();
    await _persistPaymentMethods();
  }

  /// Marca [id] como el método principal y desmarca los demás.
  Future<void> setDefaultPaymentMethod(String id) async {
    for (final m in _paymentMethods) {
      m['principal'] = (m['id'] == id) ? 'true' : 'false';
    }
    notifyListeners();
    await _persistPaymentMethods();
  }

  /// Elimina el método [id]. Si era el principal y quedan otros métodos,
  /// el primero que queda pasa a ser el nuevo principal.
  Future<void> removePaymentMethod(String id) async {
    final removed = _paymentMethods.firstWhere((m) => m['id'] == id,
        orElse: () => <String, String>{});
    final wasDefault = removed['principal'] == 'true';
    _paymentMethods.removeWhere((m) => m['id'] == id);
    if (wasDefault && _paymentMethods.isNotEmpty) {
      _paymentMethods.first['principal'] = 'true';
    }
    notifyListeners();
    await _persistPaymentMethods();
  }

  /// Carga el catálogo desde la colección 'catalog' de Firestore.
  ///
  /// La primera vez que alguien abre la app con la base de datos vacía,
  /// sube el catálogo de muestra a Firestore (así queda ahí para poder
  /// editarlo luego desde la consola de Firebase, sin tocar código). Si
  /// algo falla (sin internet, reglas de Firestore, etc.) se queda
  /// mostrando el catálogo de muestra local en vez de dejar la app vacía.
  /// Agrega un contenido nuevo al catálogo (Firestore) y lo muestra de
  /// inmediato en Inicio y Búsqueda. Lanza un error si no se pudo guardar.
  List<CatalogItem> get adminCatalog =>
      isAdmin ? List.unmodifiable(_catalog.where((item) =>
        ![...sampleCatalog, ...frutiSeriesCatalog].any((entry) => entry.title == item.title))) : const [];
  CatalogItem? catalogItem(String key) {
    for (final item in catalog) {
      if (item.title == key ||
          (item.id.isNotEmpty && item.id == key) ||
          item.episodes.any((e) => e.progressKey(item.title) == key)) {
        return item;
      }
    }
    return null;
  }

  Future<void> addCatalogItem(CatalogItem item) async {
    if (!isAdmin) {
      throw StateError('Solo un administrador puede guardar contenido.');
    }
    final saved = await _catalogStore.add(item);
    _catalog = [..._catalog, saved];
    await _detectReleases(_catalog);
    await _cacheCatalog();
    notifyListeners();
  }

  Future<void> updateCatalogItem(CatalogItem item) async {
    if (!isAdmin) {
      throw StateError('Solo un administrador puede editar contenido.');
    }
    if (item.id.isEmpty) {
      throw StateError('Actualiza el catálogo antes de editar este título.');
    }
    await _catalogStore.update(item);
    _catalog = _catalog.map((old) => old.id == item.id ? item : old).toList();
    await _detectReleases(_catalog);
    await _cacheCatalog();
    notifyListeners();
  }

  Future<void> deleteCatalogItem(CatalogItem item) async {
    if (!isAdmin) {
      throw StateError('Solo un administrador puede eliminar contenido.');
    }
    await _catalogStore.delete(item);
    _catalog =
        _catalog.where((old) => old.id != item.id || item.id.isEmpty).toList();
    notifyListeners();
  }

  List<CatalogItem> _withBuiltInSeries(Iterable<CatalogItem> items) {
    final builtIn = [...sampleCatalog, ...frutiSeriesCatalog];
    return [
      ...builtIn,
      ...items.where(
          (item) => !builtIn.any((series) => series.title == item.title)),
    ];
  }

  String? catalogError;
  void _restoreCatalogCache(SharedPreferences prefs) {
    try {
      final raw = prefs.getString('catalogCache');
      if (raw == null) return;
      _catalog = _withBuiltInSeries((jsonDecode(raw) as List).map((e) {
        final data = Map<String, dynamic>.from(e as Map);
        return CatalogItem.fromJson(data, id: data['id'] as String? ?? '');
      }).where((item) => item.year != 0 || item.durationMinutes != 0 ||
          item.posterUrl.isNotEmpty || item.videoUrl.isNotEmpty || item.episodes.isNotEmpty));
    } catch (_) {}
  }

  Future<void> _cacheCatalog() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(
        'catalogCache',
        jsonEncode(_catalog
            .map((item) => {...item.toJson(), 'id': item.id})
            .toList()));
  }

  Future<void> refreshCatalog() async {
    try {
      final incoming = await _catalogStore.load();
      await _detectReleases(incoming);
      _catalog = _withBuiltInSeries(incoming);
      await _cacheCatalog();
      catalogError = null;
    } catch (_) {
      catalogError =
          'No se pudo actualizar el catálogo. Se conserva la última copia.';
    }
    notifyListeners();
  }

  Future<void> loadCatalogFromFirestore() async {
    await refreshCatalog();
    _catalogTimer?.cancel();
    if (_authenticatedUserId() != null) {
      _catalogTimer = Timer.periodic(
          const Duration(minutes: 2), (_) => unawaited(refreshCatalog()));
    }
  }

  Future<List<Map<String, dynamic>>> catalogStatistics() async {
    if (!isAdmin) {
      throw StateError('Solo un administrador puede consultar estadísticas.');
    }
    return _catalogStore.statistics();
  }

  String _profilesKey(String userId) => 'profiles:$userId';
  String _activeProfileKey(String userId) => 'activeProfile:$userId';

  /// Carga los perfiles guardados para [userId] (y cuál queda activo).
  /// Si es la primera vez, crea los 3 perfiles de muestra de siempre
  /// para que la pantalla no empiece vacía.
  Future<void> loadProfiles(String userId, {bool seedSamples = true}) async {
    _stopProfileSync();
    _stopProgressSync();
    final changingUser = _profileUserId != userId;
    if (changingUser) _unlockedProfiles.clear();
    _profileUserId = userId;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _loadWatchHistory(prefs);
    _profiles = prefs.getStringList(_profilesKey(userId)) ??
        (seedSamples ? ['Ana', 'Luis', 'Kids'] : <String>[]);
    _activeProfile = prefs.getString(_activeProfileKey(userId)) ??
        (_profiles.isNotEmpty ? _profiles.first : null);
    await _loadLibrary();
    await _loadProfileDetails();
    // Una cuenta sin perfiles debe crear el primero antes de usar la app.
    if (_profiles.isEmpty) {
      _activeProfile = null;
      _selectionRequired = true;
    }
    notifyListeners();
    await _persistProfiles();
    if (_hasLocalProgress(userId)) _startProgressSync();
    _startProfileSync();
  }

  String _parentalKey(String userId) => 'parental:$userId';

  /// Carga la configuración de control parental de esta cuenta.
  Future<void> loadParentalSettings(String userId) async {
    _parentalUserId = userId;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final raw = prefs.getString(_parentalKey(userId));
    _parentalMaxRating = '+18';
    _parentalRestrictByProfile = true;
    _parentalBlockPurchases = false;
    _parentalPin = '';
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final rating = data['maxRating'] as String?;
        if (rating != null && parentalRatings.contains(rating)) {
          _parentalMaxRating = rating;
        }
        _parentalRestrictByProfile = data['restrictByProfile'] as bool? ?? true;
        _parentalBlockPurchases = data['blockPurchases'] as bool? ?? false;
        _parentalPin = data['pin'] as String? ?? '';
      } catch (_) {
        // Un dato guardado dañado no debe impedir abrir la app.
      }
    }
    notifyListeners();
  }

  /// Guarda la configuración de control parental y la aplica de inmediato.
  Future<void> saveParentalSettings({
    required String maxRating,
    required bool restrictByProfile,
    required bool blockPurchases,
    required String pin,
  }) async {
    if (profileLocked || profileDetails(_activeProfile ?? '').isChild) {
      throw StateError(
          'Cambia a un perfil adulto para modificar los controles.');
    }
    _parentalMaxRating = maxRating;
    _parentalRestrictByProfile = restrictByProfile;
    _parentalBlockPurchases = blockPurchases;
    _parentalPin = pin;
    notifyListeners();
    final userId = _parentalUserId;
    if (userId == null) return;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(
      _parentalKey(userId),
      jsonEncode({
        'maxRating': maxRating,
        'restrictByProfile': restrictByProfile,
        'blockPurchases': blockPurchases,
        'pin': pin,
      }),
    );
    unawaited(_pushAccountSettings());
  }

  /// Sube a Firestore el saldo de tokens y el control parental (sin el PIN)
  /// para que la cuenta los conserve en otros dispositivos.
  Future<void> _pushAccountSettings() async {
    final uid = _authenticatedUserId();
    if (uid == null) return;
    await _accountStore.write(
      uid,
      AccountSettings(
        tokenBalance: _tokenBalance,
        parentalMaxRating: _parentalMaxRating,
        parentalRestrictByProfile: _parentalRestrictByProfile,
        parentalBlockPurchases: _parentalBlockPurchases,
      ),
    );
  }

  /// Trae de Firestore el saldo y el control parental de la cuenta. Si es la
  /// primera vez (no hay datos en la nube), sube lo que hay en este equipo.
  Future<void> syncAccountSettings(String userId) async {
    final remote = await _accountStore.read(userId);
    if (remote == null) {
      await _pushAccountSettings();
      return;
    }
    _tokenBalance = remote.tokenBalance;
    if (parentalRatings.contains(remote.parentalMaxRating)) {
      _parentalMaxRating = remote.parentalMaxRating;
    }
    _parentalRestrictByProfile = remote.parentalRestrictByProfile;
    _parentalBlockPurchases = remote.parentalBlockPurchases;
    notifyListeners();
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setInt(_tokenBalanceKey, _tokenBalance);
    await prefs.setString(
      _parentalKey(userId),
      jsonEncode({
        'maxRating': _parentalMaxRating,
        'restrictByProfile': _parentalRestrictByProfile,
        'blockPurchases': _parentalBlockPurchases,
        'pin': _parentalPin,
      }),
    );
  }

  /// Máximo de anuncios que se pueden ver por día para ganar tokens.
  static const dailyAdLimit = 4;

  String _adsKey(String userId) {
    final now = DateTime.now();
    final day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return 'adsWatched:$userId:$day';
  }

  /// Cuántos anuncios completó esta cuenta hoy.
  Future<int> adsWatchedToday(String userId) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    return prefs.getInt(_adsKey(userId)) ?? 0;
  }

  /// Suma un anuncio completado al contador de hoy.
  Future<void> recordAdWatched(String userId) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final key = _adsKey(userId);
    await prefs.setInt(key, (prefs.getInt(key) ?? 0) + 1);
  }

  Future<void> _persistProfiles() async {
    final uid = _profileUserId;
    if (uid == null) return;
    final names = _profiles.toList();
    final active = _activeProfile;
    final selection = _selectionRequired, leaving = _leavingChild;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setStringList(_profilesKey(uid), names);
    await prefs.setBool('profileSelection:$uid', selection);
    await prefs.setBool('leavingChild:$uid', leaving);
    if (active != null) await prefs.setString(_activeProfileKey(uid), active);
  }

  /// Marca [name] como el perfil que se está usando ahora mismo.
  Future<void> setActiveProfile(String name, {String? pin}) async {
    if (!_profiles.contains(name)) return;
    final target = profileDetails(name);
    final fromChild =
        _leavingChild || profileDetails(_activeProfile ?? '').isChild;
    if (target.hasPin && !(await verifyProfilePin(name, pin ?? ''))) {
      throw StateError('El PIN no es correcto.');
    }
    if (fromChild && !target.isChild && !target.hasPin) {
      throw StateError('El perfil adulto debe tener un PIN.');
    }
    if (target.isChild &&
        !_profiles.any(
            (n) => !profileDetails(n).isChild && profileDetails(n).hasPin)) {
      throw StateError('Configura primero un PIN en un perfil adulto.');
    }
    _activeProfile = name;
    _selectionRequired = false;
    _leavingChild = false;
    _unlockedProfiles.add(name);
    notifyListeners();
    await _persistProfiles();
  }

  /// Crea un perfil nuevo con [name] (se ignora si está vacío o repetido).
  Future<void> addProfile(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    if (_profiles.contains(trimmed)) {
      // Permite reintentar un guardado que falló tras actualizar la memoria.
      await _persistProfiles();
      return;
    }
    final firstProfile = _profiles.isEmpty;
    if (!firstProfile &&
        (profileLocked || profileDetails(_activeProfile ?? '').isChild)) {
      throw StateError('Usa un perfil adulto para crear perfiles.');
    }
    _profiles.add(trimmed);
    await _saveProfile(ProfileDetails(
        name: trimmed, updatedAt: DateTime.now().microsecondsSinceEpoch));
    if (firstProfile) {
      _activeProfile = trimmed;
      _selectionRequired = false;
      _leavingChild = false;
      _unlockedProfiles.add(trimmed);
    }
    notifyListeners();
    await _persistProfiles();
  }

  /// Elimina el perfil [name]. Si era el activo, el primero que quede
  /// pasa a ser el nuevo activo.
  Future<void> removeProfile(String name) async {
    if (profileLocked || profileDetails(_activeProfile ?? '').isChild) {
      throw StateError('Usa un perfil adulto para eliminar perfiles.');
    }
    if (profileDetails(name).hasPin && !_unlockedProfiles.contains(name)) {
      throw StateError('Introduce el PIN del perfil.');
    }
    final oldProfile = profileDetails(name);
    if (!oldProfile.isChild &&
        !_profiles.any((n) => n != name && !profileDetails(n).isChild)) {
      throw StateError(
          'Debe quedar al menos un perfil adulto para gestionar la cuenta.');
    }
    if (oldProfile.hasPin &&
        !oldProfile.isChild &&
        !_profiles.any((n) =>
            n != name &&
            !profileDetails(n).isChild &&
            profileDetails(n).hasPin)) {
      throw StateError(
          'Conserva otro perfil adulto con PIN antes de eliminar este perfil.');
    }
    await _saveProfile(ProfileDetails(
        name: name,
        avatar: oldProfile.avatar,
        isChild: oldProfile.isChild,
        maxRating: oldProfile.maxRating,
        deleted: true,
        updatedAt: DateTime.now().microsecondsSinceEpoch));
    final scope = jsonEncode([_profileUserId, name]);
    final entries = Map<String, WatchProgress>.from(_watchHistory[scope] ?? {});
    for (final entry in entries.entries) {
      await saveWatchProgress(entry.key, Duration.zero,
          Duration(milliseconds: entry.value.durationMs),
          scope: scope);
    }
    _viewedTitles.remove(scope);
    _favoriteLists.remove(scope);
    _ratings.remove(scope);
    await _persistLibrary();
    await _persistWatchHistory();
    unawaited(syncWatchProgress());
    _profiles.remove(name);
    if (_activeProfile == name) {
      _activeProfile = _profiles.isNotEmpty ? _profiles.first : null;
    }
    notifyListeners();
    await _persistProfiles();
  }
}

class WatchProgress {
  const WatchProgress(this.positionMs, this.durationMs, [this.updatedAt = 0]);
  final int updatedAt;
  final int positionMs;
  final int durationMs;
  double get fraction => positionMs / durationMs;
}

/// Instancia única compartida por toda la app.
final AppState appState = AppState();

class HistoryEntry {
  const HistoryEntry(this.title, this.positionMs, this.durationMs,
      this.updatedAt, this.completed);
  final String title;
  final int positionMs, durationMs, updatedAt;
  final bool completed;
}

class AppNotification {
  const AppNotification(
      this.id, this.title, this.detail, this.contentTitle, this.read);
  final String id, title, detail, contentTitle;
  final bool read;
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'detail': detail,
        'contentTitle': contentTitle,
        'read': read
      };
  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
      j['id'] as String,
      j['title'] as String,
      j['detail'] as String,
      j['contentTitle'] as String,
      j['read'] == true);
}
