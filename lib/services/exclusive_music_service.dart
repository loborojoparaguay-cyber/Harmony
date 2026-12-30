import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import '../../services/remote_config_service.dart';

class DriveSong {
  final String id;
  final String title;
  final String folderName;
  final String streamUrl;
  final String thumbnail;

  DriveSong({
    required this.id,
    required this.title,
    required this.folderName,
    required this.streamUrl,
    required this.thumbnail,
  });

  factory DriveSong.fromJson(Map<String, dynamic> json) {
    final fileId = json['id'] ?? '';
    return DriveSong(
      id: fileId,
      title: json['title'] ?? json['name'] ?? 'Sin título',
      folderName: json['folderName'] ?? json['album'] ?? 'Carpeta Principal',
      streamUrl: '${RemoteConfigService.baseUrl}/api/drive/stream/$fileId.mp3',
      thumbnail: json['thumbnail'] ?? 'https://cdn-icons-png.flaticon.com/512/2995/2995105.png',
    );
  }

  /// Convierte esta canción en un MediaItem listo para reproducir
  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      title: title,
      artist: folderName,
      artUri: Uri.tryParse(thumbnail) ?? Uri.parse('https://cdn-icons-png.flaticon.com/512/2995/2995105.png'),
      extras: {
        'url': streamUrl,
        'resultType': 'song',
      },
    );
  }
}

class ExclusiveMusicService {
  static Future<List<DriveSong>> fetchExclusiveSongs() async {
    try {
      final response = await http.get(
        Uri.parse('${RemoteConfigService.baseUrl}/api/drive/music'),
        headers: {
          'User-Agent': 'Mozilla/5.0',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List songsList = data['songs'] ?? [];
        return songsList.map((item) => DriveSong.fromJson(item)).toList();
      }
    } catch (e) {
      print('Error cargando músicas exclusivas: $e');
    }
    return [];
  }
}
