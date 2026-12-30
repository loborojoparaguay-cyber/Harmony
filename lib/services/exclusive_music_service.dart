import 'package:http/http.dart' as http;
import 'dart:convert';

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
      streamUrl: 'https://music.loborojo.store/api/drive/stream/$fileId.mp3',
      thumbnail: json['thumbnail'] ?? 'https://cdn-icons-png.flaticon.com/512/2995/2995105.png',
    );
  }
}

class ExclusiveMusicService {
  static const String baseUrl = 'https://music.loborojo.store';

  static Future<List<DriveSong>> fetchExclusiveSongs() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/drive/music'),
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
