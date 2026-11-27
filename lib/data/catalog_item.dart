class CatalogEpisode {
  const CatalogEpisode(
      {this.id = '',
      required this.title,
      required this.videoUrl,
      this.subtitleUrl = '',
      this.season = 1,
      this.number = 1,
      this.durationMinutes = 24});

  final String id;
  final String title;
  final String videoUrl;
  final String subtitleUrl;
  final int season;
  final int number;
  final int durationMinutes;

  String progressKey(String contentTitle) =>
      '$contentTitle · T$season E$number · $title';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'videoUrl': videoUrl,
        'subtitleUrl': subtitleUrl,
        'season': season,
        'number': number,
        'durationMinutes': durationMinutes
      };

  factory CatalogEpisode.fromJson(Map<String, dynamic> json) => CatalogEpisode(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      videoUrl: json['videoUrl'] as String? ?? '',
      subtitleUrl: json['subtitleUrl'] as String? ?? '',
      season: (json['season'] as num?)?.toInt() ?? 1,
      number: (json['number'] as num?)?.toInt() ?? 1,
      durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 24);

  CatalogEpisode copyWith(
          {String? id,
          String? title,
          String? videoUrl,
          String? subtitleUrl,
          int? season,
          int? number,
          int? durationMinutes}) =>
      CatalogEpisode(
          id: id ?? this.id,
          title: title ?? this.title,
          videoUrl: videoUrl ?? this.videoUrl,
          subtitleUrl: subtitleUrl ?? this.subtitleUrl,
          season: season ?? this.season,
          number: number ?? this.number,
          durationMinutes: durationMinutes ?? this.durationMinutes);
}

class CatalogItem {
  final String id;
  final String title;
  final String genre;
  final int year;
  final String language;
  final int durationMinutes;
  final String description;
  final String videoUrl;
  final String trailerUrl;
  final String posterUrl;
  final String subtitleUrl;
  final String? ageRating;
  final List<CatalogEpisode> episodes;

  const CatalogItem(
      {this.id = '',
      required this.title,
      required this.genre,
      required this.year,
      this.language = 'Español',
      this.durationMinutes = 90,
      this.description = '',
      this.videoUrl = '',
      this.trailerUrl = '',
      this.posterUrl = '',
      this.subtitleUrl = '',
      this.ageRating,
      this.episodes = const []});

  String get rating => ageRating != null
      ? (parentalRatings.contains(ageRating) ? ageRating! : '+18')
      : switch (genre) {
          'Infantil' || 'Comedia' => 'TP',
          'Romance' || 'Acción' => '+14',
          _ => '+18',
        };

  String? get validationError {
    if (title.trim().isEmpty) return 'Escribe un título.';
    if (genre.trim().isEmpty || language.trim().isEmpty) {
      return 'Completa el género y el idioma.';
    }
    if (year < 1900 || year > DateTime.now().year + 1 || durationMinutes < 1) {
      return 'Revisa el año y la duración.';
    }
    if (ageRating != null && !parentalRatings.contains(ageRating)) {
      return 'Revisa la clasificación por edad.';
    }
    bool validUrl(String value) {
      if (value.isEmpty || sampleCatalog.any((item) => item.posterUrl == value || item.episodes.any((episode) => episode.videoUrl == value))) return true;
      final uri = Uri.tryParse(value);
      return uri != null &&
          ['http', 'https'].contains(uri.scheme) &&
          uri.host.isNotEmpty;
    }

    if (![videoUrl, trailerUrl, posterUrl, subtitleUrl].every(validUrl)) {
      return 'Revisa las direcciones de los archivos multimedia.';
    }
    if (videoUrl.isEmpty && episodes.isEmpty) {
      return 'Agrega un video o al menos un episodio.';
    }
    final numbers = <String>{};
    final ids = <String>{};
    for (final episode in episodes) {
      if (episode.title.trim().isEmpty ||
          episode.season < 1 ||
          episode.number < 1 ||
          episode.durationMinutes < 1 ||
          episode.videoUrl.isEmpty ||
          !validUrl(episode.videoUrl) ||
          !validUrl(episode.subtitleUrl)) {
        return 'Revisa los datos de los episodios.';
      }
      if (!numbers.add('${episode.season}:${episode.number}') ||
          (episode.id.isNotEmpty && !ids.add(episode.id))) {
        return 'No puede haber episodios repetidos.';
      }
    }
    return null;
  }

  List<CatalogEpisode> get orderedEpisodes => [...episodes]..sort((a, b) {
      final season = a.season.compareTo(b.season);
      return season != 0 ? season : a.number.compareTo(b.number);
    });

  Map<String, dynamic> toJson() => {
        'title': title,
        'genre': genre,
        'year': year,
        'language': language,
        'durationMinutes': durationMinutes,
        'description': description,
        'videoUrl': videoUrl,
        'trailerUrl': trailerUrl,
        'posterUrl': posterUrl,
        'subtitleUrl': subtitleUrl,
        if (ageRating != null) 'ageRating': ageRating,
        'episodes': episodes.map((episode) => episode.toJson()).toList(),
      };

  factory CatalogItem.fromJson(Map<String, dynamic> json, {String id = ''}) =>
      CatalogItem(
          id: id.isNotEmpty ? id : json['id'] as String? ?? '',
          title: json['title'] as String? ?? '',
          genre: json['genre'] as String? ?? '',
          year: (json['year'] as num?)?.toInt() ?? 0,
          language: json['language'] as String? ?? 'Español',
          durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 90,
          description: json['description'] as String? ?? '',
          videoUrl: json['videoUrl'] as String? ?? '',
          trailerUrl: json['trailerUrl'] as String? ?? '',
          posterUrl: json['posterUrl'] as String? ?? '',
          subtitleUrl: json['subtitleUrl'] as String? ?? '',
          ageRating: json['ageRating'] as String?,
          episodes: (json['episodes'] as List? ?? [])
              .whereType<Map>()
              .map((episode) =>
                  CatalogEpisode.fromJson(Map<String, dynamic>.from(episode)))
              .toList());

  CatalogItem copyWith(
          {String? id,
          String? title,
          String? genre,
          int? year,
          String? language,
          int? durationMinutes,
          String? description,
          String? videoUrl,
          String? trailerUrl,
          String? posterUrl,
          String? subtitleUrl,
          String? ageRating,
          List<CatalogEpisode>? episodes}) =>
      CatalogItem(
          id: id ?? this.id,
          title: title ?? this.title,
          genre: genre ?? this.genre,
          year: year ?? this.year,
          language: language ?? this.language,
          durationMinutes: durationMinutes ?? this.durationMinutes,
          description: description ?? this.description,
          videoUrl: videoUrl ?? this.videoUrl,
          trailerUrl: trailerUrl ?? this.trailerUrl,
          posterUrl: posterUrl ?? this.posterUrl,
          subtitleUrl: subtitleUrl ?? this.subtitleUrl,
          ageRating: ageRating ?? this.ageRating,
          episodes: episodes ?? this.episodes);
}

/// Clasificaciones de menor a mayor restricción.
const List<String> parentalRatings = ['TP', '+14', '+18'];
const List<CatalogItem> sampleCatalog = [
  CatalogItem(id: 'cocardo', title: 'Cocardo y sus helados', genre: 'Comedia',
    year: 2026, durationMinutes: 22, posterUrl: 'assets/series/cocardo.jpg',
    description: 'Cocardo y los helados.',
    episodes: [
      CatalogEpisode(id: 'cocardo-1', number: 1, title: 'Mal dia para ser una uva', durationMinutes: 6, videoUrl: 'assets/cocardo/parte-1-vertical.mp4'),
      CatalogEpisode(id: 'cocardo-2', number: 2, title: 'Nuevos sabores', durationMinutes: 5, videoUrl: 'assets/cocardo/parte-2-vertical.mp4'),
      CatalogEpisode(id: 'cocardo-3', number: 3, title: 'No sabes quien soy en verdad', durationMinutes: 5, videoUrl: 'assets/cocardo/parte-3-vertical.mp4'),
      CatalogEpisode(id: 'cocardo-4', number: 4, title: 'El fin de una era', durationMinutes: 6, videoUrl: 'assets/cocardo/parte-4-vertical.mp4'),
    ]),
  CatalogItem(id: 'stranger-things', title: 'Stranger Things', genre: 'Suspenso', year: 2016, language: 'Inglés', durationMinutes: 50, posterUrl: 'assets/series/stranger-things.jpg'),
  CatalogItem(id: 'the-office', title: 'The Office', genre: 'Comedia', year: 2005, language: 'Inglés', durationMinutes: 22, posterUrl: 'assets/series/the-office.jpg'),
  CatalogItem(id: 'avatar', title: 'Avatar: La leyenda de Aang', genre: 'Infantil', year: 2005, language: 'Inglés', durationMinutes: 23, posterUrl: 'assets/series/avatar.jpg'),
];
