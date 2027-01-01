import 'dart:async';
import 'package:flutter_lyric/lyric_ui/ui_netease.dart';
import 'package:hive/hive.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';

import '../../models/playling_from.dart';
import '../../services/downloader.dart';
import '../screens/Playlist/playlist_screen_controller.dart';
import '../widgets/snackbar.dart';
import '/services/synced_lyrics_service.dart';
import '/ui/screens/Settings/settings_screen_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../services/windows_audio_service.dart';
import '../../utils/helper.dart';
import '/models/media_Item_builder.dart';
import '../screens/Home/home_screen_controller.dart';
import '../widgets/sliding_up_panel.dart';
import '/models/durationstate.dart';
import '/services/music_service.dart';

class PlayerController extends GetxController
    with GetSingleTickerProviderStateMixin {
  final _audioHandler = Get.find<AudioHandler>();
  final _musicServices = Get.find<MusicServices>();
  final currentQueue = <MediaItem>[].obs;

  final playerPaneOpacity = (1.0).obs;
  final isPlayerpanelTopVisible = true.obs;
  final isPanelGTHOpened = false.obs;
  final playerPanelMinHeight = 0.0.obs;
  bool initFlagForPlayer = true;
  final isQueueReorderingInProcess = false.obs;
  PanelController playerPanelController = PanelController();
  PanelController queuePanelController = PanelController();
  late AnimationController gesturePlayerStateAnimationController;
  bool isRadioModeOn = false;
  final isPlayerBackgroundChange = false.obs;

  final progressBarStatus = ProgressBarState(
          buffered: Duration.zero, current: Duration.zero, total: Duration.zero)
      .obs;

  final currentSong = Rxn<MediaItem>();
  final isCurrentSongFav = false.obs;
  final playButtonState = PlayButtonState.paused.obs;
  final showLyricsflag = false.obs;
  final isLyricsLoading = false.obs;
  final lyricsMode = 0.obs;
  final lyricUi =
      UINetease(highlight: true, defaultSize: 20, defaultExtSize: 14);
  final isSleepTimerActive = false.obs;
  final isSleepEndOfSongActive = false.obs;
  final timerDuration = 0.obs;
  final timerDurationLeft = 0.obs;
  Timer? sleepTimer;
  final volume = 1.0.obs;
  double previousVolume = 0;
  final isQueueLoopModeEnabled = false.obs;
  final isQueueShuffleModeEnabled = false.obs;
  final currentSongIndex = (0).obs;
  final isBuffering = false.obs;

  late StreamSubscription<bool> keyboardSubscription;
  late StreamSubscription positionSubscription;
  final ScrollController scrollController = ScrollController();
  final lyricsScrollController = ScrollController();
  Worker? lyricsWorker;

  @override
  void onInit() {
    super.onInit();
    _init();
  }

  void _init() async {
    _listenToChangesInPlaylist();
    _listenToPlaybackState();
    _listenToCurrentPosition();
    _listenToBufferedPosition();
    _listenToTotalDuration();
    _listenToChangesInSong();
    _setInitialPlaylist();
    if (GetPlatform.isWindows) {
      Get.put(WindowsAudioService());
    }

    final AppPrefs = await Hive.openBox("AppPrefs");
    isLyricsLoading.value = AppPrefs.get("isLyricsEnabled") ?? false;
    playerPanelMinHeight.value = AppPrefs.get("playerPanelMinHeight") ?? 0;
    isQueueLoopModeEnabled.value = AppPrefs.get("queueLoopModeEnabled") ?? false;
    isQueueShuffleModeEnabled.value =
        AppPrefs.get("queueShuffleModeEnabled") ?? false;

    keyboardSubscription =
        KeyboardVisibilityController().onChange.listen((bool visible) {
      isPlayerpanelTopVisible.value = !visible;
    });

    scrollController.addListener(() {
      double height = scrollController.position.viewportDimension;
      if (scrollController.offset >= height / 2) {
        playerPaneOpacity.value = (1 - (scrollController.offset - (height / 2)) / (height / 2)).clamp(0, 1);
      } else {
        playerPaneOpacity.value = 1;
      }
    });
  }

  Future<void> playRadioDirect(MediaItem radio) async {
    try {
      isRadioModeOn = true;
      await _audioHandler.updateQueue([radio]);
      await _audioHandler.customAction('playByIndex', {'index': 0});
      playerPanelMinHeight.value = 75.0;
      printINFO('Radio iniciada: ${radio.title}');
    } catch (e) {
      printERROR('Error al reproducir radio: $e');
      isRadioModeOn = false;
    }
  }

  Future<void> playDriveSong(MediaItem mediaItem) async {
    try {
      isRadioModeOn = false;
      await _audioHandler.customAction('setSourceNPlay', {
        'mediaItem': mediaItem.toJson(),
      });
      currentSong.value = mediaItem;
      playerPanelMinHeight.value = 75.0;
    } catch (e) {
      printERROR('Error al reproducir Drive: $e');
    }
  }

  void _listenToChangesInPlaylist() {
    _audioHandler.queue.listen((playlist) {
      if (playlist.isEmpty) {
        currentQueue.clear();
      } else {
        currentQueue.value = playlist;
      }
    });
  }

  void _listenToPlaybackState() {
    _audioHandler.playbackState.listen((playbackState) {
      final isPlaying = playbackState.playing;
      final processingState = playbackState.processingState;
      if (processingState == AudioProcessingState.loading ||
          processingState == AudioProcessingState.buffering) {
        playButtonState.value = PlayButtonState.loading;
      } else if (!isPlaying) {
        playButtonState.value = PlayButtonState.paused;
      } else if (processingState != AudioProcessingState.completed) {
        playButtonState.value = PlayButtonState.playing;
      } else {
        _audioHandler.seek(Duration.zero);
        _audioHandler.pause();
      }
    });
  }

  void _listenToCurrentPosition() {
    AudioService.position.listen((position) {
      final oldState = progressBarStatus.value;
      progressBarStatus.update((val) {
        val!.current = position;
        val.buffered = oldState.buffered;
        val.total = oldState.total;
      });
    });
  }

  void _listenToBufferedPosition() {
    _audioHandler.playbackState.listen((playbackState) {
      final oldState = progressBarStatus.value;
      progressBarStatus.update((val) {
        val!.buffered = playbackState.bufferedPosition;
        val.current = oldState.current;
        val.total = oldState.total;
      });
    });
  }

  void _listenToTotalDuration() {
    _audioHandler.mediaItem.listen((mediaItem) {
      final oldState = progressBarStatus.value;
      progressBarStatus.update((val) {
        val!.total = mediaItem?.duration ?? Duration.zero;
        val.current = oldState.current;
        val.buffered = oldState.buffered;
      });
    });
  }

  void _listenToChangesInSong() {
    _audioHandler.mediaItem.listen((mediaItem) async {
      currentSong.value = mediaItem;
      if (mediaItem != null) {
        isCurrentSongFav.value = await _musicServices.isSongAlreadyInFav(mediaItem.id);
      }
    });
  }

  void _setInitialPlaylist() async {
    final currentMediaItem = _audioHandler.mediaItem.value;
    if (currentMediaItem == null) return;
    currentSong.value = currentMediaItem;
  }

  void pushSongToQueue(MediaItem? song, {String? playlistid}) async {
    if (song == null) return;
    
    final url = song.extras?['url'] ?? '';
    if (url.contains('/api/drive/stream/')) {
      await playDriveSong(song);
      return;
    }
    
    final isSingleSong = playlistid == null;
    if (isSingleSong) {
      currentQueue.value = [song];
      await _audioHandler.updateQueue([song]);
      await _audioHandler.customAction('playByIndex', {'index': 0});
    } else {
      await _audioHandler.addQueueItem(song);
    }
    playerPanelMinHeight.value = 75.0;
  }

  void playNext() => _audioHandler.skipToNext();
  void playPrevious() => _audioHandler.skipToPrevious();
  void seek(Duration position) => _audioHandler.seek(position);
  void rewind(Duration position) => _audioHandler.seek(position);
  void fastForward(Duration position) => _audioHandler.seek(position);
  void toggleLoopMode() => _audioHandler.setRepeatMode(AudioServiceRepeatMode.all);
  void toggleShuffleMode() => _audioHandler.setShuffleMode(AudioServiceShuffleMode.all);

  void pause() => _audioHandler.pause();
  void play() => _audioHandler.play();

  void seekByIndex(int index) => _audioHandler.skipToQueueItem(index);

  void removeFromQueue(MediaItem song) => _audioHandler.removeQueueItem(song);

  void clearQueue() {
    currentQueue.clear();
    _audioHandler.customAction('clearQueue');
  }

  void shuffleQueue() => _audioHandler.customAction('shuffleQueue');

  Future<void> startSleepTimer(int minutes) async {
    timerDuration.value = minutes * 60;
    timerDurationLeft.value = timerDuration.value;
    isSleepTimerActive.value = true;
    sleepTimer?.cancel();
    sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick == timerDuration.value) {
        sleepTimer?.cancel();
        pause();
        isSleepTimerActive.value = false;
        timerDuration.value = 0;
        timerDurationLeft.value = 0;
      } else {
        timerDurationLeft.value = timerDuration.value - timer.tick;
      }
    });
  }

  void addFiveMinutes() {
    timerDuration.value += 300;
  }

  void cancelSleepTimer() {
    if (isSleepEndOfSongActive.isTrue) {
      isSleepEndOfSongActive.value = false;
    }
    sleepTimer?.cancel();
    isSleepTimerActive.value = false;
    timerDuration.value = 0;
    timerDurationLeft.value = 0;
  }

  Future<void> openEqualizer() async {
    await _audioHandler.customAction("openEqualizer");
  }

  void notifyPlayError(String message) {
    ScaffoldMessenger.of(Get.context!).showSnackBar(snackbar(
        Get.context!, message == "networkError" ? message.tr : message,
        size: SanckBarSize.MEDIUM));
  }

  @override
  void dispose() {
    _audioHandler.customAction('dispose');
    keyboardSubscription.cancel();
    scrollController.dispose();
    gesturePlayerStateAnimationController.dispose();
    sleepTimer?.cancel();
    if (GetPlatform.isWindows) {
      Get.delete<WindowsAudioService>();
    }
    try {
      _setWakelock(false);
    } catch (e) {
      printERROR(e);
    }
    super.dispose();
  }
}

enum PlayButtonState { paused, playing, loading }
