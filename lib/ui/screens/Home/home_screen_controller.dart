import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

import '/models/media_Item_builder.dart';
import '/ui/player/player_controller.dart';
import '../../../utils/update_check_flag_file.dart';
import '../../../utils/helper.dart';
import '/models/album.dart';
import '/models/playlist.dart';
import '/models/quick_picks.dart';
import '/services/music_service.dart';
import '../Settings/settings_screen_controller.dart';
import '/ui/widgets/new_version_dialog.dart';

class HomeScreenController extends GetxController {
  final MusicServices _musicServices = Get.find<MusicServices>();
  final isContentFetched = false.obs;
  final tabIndex = 0.obs;
  final networkError = false.obs;
  final quickPicks = QuickPicks([]).obs;
  final middleContent = [].obs;
  final fixedContent = [].obs;
  final showVersionDialog = true.obs;
  final isHomeSreenOnTop = true.obs;
  final List<ScrollController> contentScrollControllers = [];
  bool reverseAnimationtransiton = false;

  @override
  onInit() {
    super.onInit();
    loadContent();
    if (updateCheckFlag) _checkNewVersion();
  }

  Future<void> loadContent() async {
    final box = Hive.box("AppPrefs");
    final isCachedHomeScreenDataEnabled = box.get("cacheHomeScreenData") ?? true;

    if (isCachedHomeScreenDataEnabled) {
      final loaded = await loadContentFromDb();
      if (loaded) {
        final lastUpdate = box.get("homeScreenDataTime") ?? DateTime.now().millisecondsSinceEpoch;
        final diffSeconds = (DateTime.now().millisecondsSinceEpoch - lastUpdate) / 1000;
        if (diffSeconds > 3600 * 8) {
          loadContentFromNetwork(silent: true);
        }
      } else {
        loadContentFromNetwork();
      }
    } else {
      loadContentFromNetwork();
    }
  }

  Future<bool> loadContentFromDb() async {
    try {
      final homeScreenData = await Hive.openBox("homeScreenData");
      if (homeScreenData.keys.isEmpty) return false;

      final String quickPicksType = homeScreenData.get("quickPicksType") ?? "Recomendaciones";
      final List quickPicksData = homeScreenData.get("quickPicks") ?? [];
      final List middleContentData = homeScreenData.get("middleContent") ?? [];
      final List fixedContentData = homeScreenData.get("fixedContent") ?? [];

      quickPicks.value = QuickPicks(
        quickPicksData.map((e) => MediaItemBuilder.fromJson(e)).toList(),
        title: quickPicksType,
      );

      middleContent.value = middleContentData
          .map((e) => e["type"] == "Album Content"
              ? AlbumContent.fromJson(e)
              : PlaylistContent.fromJson(e))
          .toList();

      fixedContent.value = fixedContentData
          .map((e) => e["type"] == "Album Content"
              ? AlbumContent.fromJson(e)
              : PlaylistContent.fromJson(e))
          .toList();

      isContentFetched.value = true;
      printINFO("Loaded from offline db");
      return true;
    } catch (e) {
      printERROR("Error loading from DB: $e");
      return false;
    }
  }

  Future<void> loadContentFromNetwork({bool silent = false}) async {
    final box = Hive.box("AppPrefs");
    final String contentType = box.get("discoverContentType") ?? "QP";

    networkError.value = false;

    try {
      List middleContentTemp = [];
      final homeContentListMap = await _musicServices.getHome(
        limit: Get.find<SettingsScreenController>().noOfHomeScreenContent.value,
      );

      if (homeContentListMap.isEmpty) {
        printERROR("getHome returned empty list");
        if (!silent) networkError.value = true;
        return;
      }

      // Procesar según el tipo de contenido
      if (contentType == "TR") {
        final index = homeContentListMap.indexWhere((e) => e['title'] == "Trending");
        if (index != -1) {
          quickPicks.value = QuickPicks(
            List<MediaItem>.from(homeContentListMap[index]["contents"] ?? []),
            title: "Trending",
          );
        }
      } else if (contentType == "TMV") {
        final index = homeContentListMap.indexWhere((e) => e['title'] == "Top music videos");
        if (index != -1) {
          final con = homeContentListMap.removeAt(index);
          quickPicks.value = QuickPicks(
            List<MediaItem>.from(con["contents"] ?? []),
            title: con["title"] ?? "Top music videos",
          );
        }
      } else if (contentType == "BOLI") {
        try {
          final songId = box.get("recentSongId");
          if (songId != null) {
            final rel = await _musicServices.getContentRelatedToSong(songId, getContentHlCode());
            if (rel.isNotEmpty) {
              final con = rel.removeAt(0);
              quickPicks.value = QuickPicks(List<MediaItem>.from(con["contents"] ?? []));
              middleContentTemp.addAll(rel);
            }
          }
        } catch (e) {
          printERROR("BOLI content not available: $e");
        }
      }

      // Si no se cargó quickPicks, usar la primera sección disponible
      if (quickPicks.value.songList.isEmpty && homeContentListMap.isNotEmpty) {
        final preferredIndex = homeContentListMap.indexWhere((e) =>
            e['title'] == "Quick picks" ||
            e['title'] == "Recomendaciones" ||
            e['title'] == "Trending");

        final indexToUse = preferredIndex != -1 ? preferredIndex : 0;
        final con = homeContentListMap.removeAt(indexToUse);

        quickPicks.value = QuickPicks(
          List<MediaItem>.from(con["contents"] ?? []),
          title: con["title"] ?? "Recomendaciones",
        );
      }

      middleContent.value = _setContentList(middleContentTemp);
      fixedContent.value = _setContentList(homeContentListMap);

      isContentFetched.value = true;

      cachedHomeScreenData(updateAll: true);
      await box.put("homeScreenDataTime", DateTime.now().millisecondsSinceEpoch);
    } on NetworkError catch (e) {
      printERROR("Home Content not loaded due to network: ${e.message}");
      if (!silent) networkError.value = true;
    } catch (e, st) {
      printERROR("Home Content error: $e\n$st");
      if (!silent) networkError.value = true;
    }
  }

  List _setContentList(List<dynamic> contents) {
    final contentTemp = <dynamic>[];
    for (var content in contents) {
      final items = content["contents"];
      if (items == null || items.isEmpty) continue;

      if (items[0] is Playlist) {
        final tmp = PlaylistContent(
          playlistList: items.whereType<Playlist>().toList(),
          title: content["title"] ?? "",
        );
        if (tmp.playlistList.length >= 2) contentTemp.add(tmp);
      } else if (items[0] is Album) {
        final tmp = AlbumContent(
          albumList: items.whereType<Album>().toList(),
          title: content["title"] ?? "",
        );
        if (tmp.albumList.length >= 2) contentTemp.add(tmp);
      }
    }
    return contentTemp;
  }

  Future<void> changeDiscoverContent(dynamic val, {String? songId}) async {
    QuickPicks? quickPicks_;
    try {
      if (val == 'QP') {
        final homeContentListMap = await _musicServices.getHome(limit: 3);
        if (homeContentListMap.isNotEmpty) {
          quickPicks_ = QuickPicks(
            List<MediaItem>.from(homeContentListMap[0]["contents"] ?? []),
            title: homeContentListMap[0]["title"] ?? "Quick picks",
          );
        }
      } else if (val == "TMV" || val == 'TR') {
        final charts = await _musicServices.getCharts(val);
        final index = charts.indexWhere((e) =>
            e['title'] == (val == "TMV" ? "Top Music Videos" : "Trending"));
        if (index != -1) {
          quickPicks_ = QuickPicks(
            List<MediaItem>.from(charts[index]["contents"] ?? []),
            title: charts[index]["title"] ?? val,
          );
        }
      } else {
        songId ??= Hive.box("AppPrefs").get("recentSongId");
        if (songId != null) {
          final value = await _musicServices.getContentRelatedToSong(songId, getContentHlCode());
          middleContent.value = _setContentList(value);
          if (value.isNotEmpty) {
            quickPicks_ = QuickPicks(List<MediaItem>.from(value[0]["contents"] ?? []));
            Hive.box("AppPrefs").put("recentSongId", songId);
          }
        }
      }

      if (quickPicks_ != null) {
        quickPicks.value = quickPicks_;
        cachedHomeScreenData(updateQuickPicksNMiddleContent: true);
        await Hive.box("AppPrefs").put("homeScreenDataTime", DateTime.now().millisecondsSinceEpoch);
      }
    } catch (e) {
      printERROR("Error changing discover content: $e");
    }
  }

  String getContentHlCode() {
    const unsupported = ["ia", "ga", "fj", "eo"];
    final userLangId = Get.find<SettingsScreenController>().currentAppLanguageCode.value;
    return unsupported.contains(userLangId) ? "en" : userLangId;
  }

  void onSideBarTabSelected(int index) {
    reverseAnimationtransiton = index > tabIndex.value;
    tabIndex.value = index;
  }

  void onBottonBarTabSelected(int index) {
    reverseAnimationtransiton = index > tabIndex.value;
    tabIndex.value = index;
  }

  void _checkNewVersion() {
    showVersionDialog.value = Hive.box("AppPrefs").get("newVersionVisibility") ?? true;
    if (showVersionDialog.isTrue) {
      newVersionCheck(Get.find<SettingsScreenController>().currentVersion).then((value) {
        if (value) {
          showDialog(
            context: Get.context!,
            builder: (context) => const NewVersionDialog(),
          );
        }
      });
    }
  }

  void onChangeVersionVisibility(bool val) {
    Hive.box("AppPrefs").put("newVersionVisibility", !val);
    showVersionDialog.value = !val;
  }

  void whenHomeScreenOnTop() {
    if (Get.find<SettingsScreenController>().isBottomNavBarEnabled.isTrue) {
      final currentRoute = getCurrentRouteName();
      final isHomeOnTop = currentRoute == '/homeScreen';
      final isResultScreenOnTop = currentRoute == '/searchResultScreen';
      final playerCon = Get.find<PlayerController>();

      isHomeSreenOnTop.value = isHomeOnTop;

      if (!playerCon.initFlagForPlayer) {
        if (isHomeOnTop) {
          playerCon.playerPanelMinHeight.value = 75.0;
        } else {
          Future.delayed(
            isResultScreenOnTop ? const Duration(milliseconds: 300) : Duration.zero,
            () {
              playerCon.playerPanelMinHeight.value =
                  75.0 + Get.mediaQuery.viewPadding.bottom;
            },
          );
        }
      }
    }
  }

  Future<void> cachedHomeScreenData({
    bool updateAll = false,
    bool updateQuickPicksNMiddleContent = false,
  }) async {
    if (Get.find<SettingsScreenController>().cacheHomeScreenData.isFalse ||
        quickPicks.value.songList.isEmpty) {
      return;
    }

    final homeScreenData = Hive.box("homeScreenData");

    if (updateQuickPicksNMiddleContent) {
      await homeScreenData.putAll({
        "quickPicksType": quickPicks.value.title,
        "quickPicks": _getContentDataInJson(quickPicks.value.songList, isQuickPicks: true),
        "middleContent": _getContentDataInJson(middleContent.toList()),
      });
    } else if (updateAll) {
      await homeScreenData.putAll({
        "quickPicksType": quickPicks.value.title,
        "quickPicks": _getContentDataInJson(quickPicks.value.songList, isQuickPicks: true),
        "middleContent": _getContentDataInJson(middleContent.toList()),
        "fixedContent": _getContentDataInJson(fixedContent.toList()),
      });
    }
  }

  List<Map<String, dynamic>> _getContentDataInJson(List content, {bool isQuickPicks = false}) {
    if (isQuickPicks) {
      return content.map((e) => MediaItemBuilder.toJson(e)).toList();
    }
    return content.map((e) {
      if (e is AlbumContent) return e.toJson();
      return (e as PlaylistContent).toJson();
    }).toList();
  }

  void disposeDetachedScrollControllers({bool disposeAll = false}) {
    final copy = contentScrollControllers.toList();
    for (final controller in copy) {
      if (!controller.hasClients || disposeAll) {
        contentScrollControllers.remove(controller);
        controller.dispose();
      }
    }
  }

  @override
  void dispose() {
    disposeDetachedScrollControllers(disposeAll: true);
    super.dispose();
  }
}
