/// Sort strategy applied after Smart Playlist rules filter tracks.
enum SmartPlaylistSort {
  leastRecentlyPlayed('Least Played Recently'),
  mostPlayed('Most Played'),
  shortest('Shortest First'),
  longest('Longest First'),
  title('Title A–Z'),
  shuffle('Shuffle');

  const SmartPlaylistSort(this.label);
  final String label;
}

/// Declarative filter rules that dynamically match tracks in the user's library.
class SmartPlaylistRules {
  const SmartPlaylistRules({
    this.likedOnly = false,
    this.offlineOnly = false,
    this.notPlayedInDays,
    this.maxDurationSeconds,
    this.minDurationSeconds,
    this.minPlayCount,
    this.maxPlayCount,
    this.keyword,
    this.artistContains,
    this.limit = 50,
    this.sort = SmartPlaylistSort.leastRecentlyPlayed,
  });

  final bool likedOnly;
  final bool offlineOnly;
  final int? notPlayedInDays;
  final int? maxDurationSeconds;
  final int? minDurationSeconds;
  final int? minPlayCount;
  final int? maxPlayCount;
  final String? keyword;
  final String? artistContains;
  final int limit;
  final SmartPlaylistSort sort;

  String humanSummary() {
    final parts = <String>[];
    if (likedOnly) parts.add('Liked');
    if (offlineOnly) parts.add('Offline');
    if (notPlayedInDays != null && notPlayedInDays! > 0) {
      parts.add('Not played ${notPlayedInDays}d+');
    }
    if (maxDurationSeconds != null && maxDurationSeconds! > 0) {
      final mins = (maxDurationSeconds! / 60).round();
      parts.add('< ${mins}m');
    }
    if (minDurationSeconds != null && minDurationSeconds! > 0) {
      final mins = (minDurationSeconds! / 60).round();
      parts.add('> ${mins}m');
    }
    if (minPlayCount != null && minPlayCount! > 0) {
      parts.add('≥ $minPlayCount plays');
    }
    if (maxPlayCount != null) {
      parts.add('≤ $maxPlayCount plays');
    }
    if (artistContains != null && artistContains!.trim().isNotEmpty) {
      parts.add('Artist: ${artistContains!.trim()}');
    }
    if (keyword != null && keyword!.trim().isNotEmpty) {
      parts.add('"${keyword!.trim()}"');
    }
    if (parts.isEmpty) return 'All library tracks • Top $limit';
    return parts.join(' • ');
  }

  SmartPlaylistRules copyWith({
    bool? likedOnly,
    bool? offlineOnly,
    int? notPlayedInDays,
    bool clearNotPlayedInDays = false,
    int? maxDurationSeconds,
    bool clearMaxDuration = false,
    int? minDurationSeconds,
    bool clearMinDuration = false,
    int? minPlayCount,
    bool clearMinPlayCount = false,
    int? maxPlayCount,
    bool clearMaxPlayCount = false,
    String? keyword,
    bool clearKeyword = false,
    String? artistContains,
    bool clearArtist = false,
    int? limit,
    SmartPlaylistSort? sort,
  }) {
    return SmartPlaylistRules(
      likedOnly: likedOnly ?? this.likedOnly,
      offlineOnly: offlineOnly ?? this.offlineOnly,
      notPlayedInDays:
          clearNotPlayedInDays ? null : (notPlayedInDays ?? this.notPlayedInDays),
      maxDurationSeconds:
          clearMaxDuration ? null : (maxDurationSeconds ?? this.maxDurationSeconds),
      minDurationSeconds:
          clearMinDuration ? null : (minDurationSeconds ?? this.minDurationSeconds),
      minPlayCount: clearMinPlayCount ? null : (minPlayCount ?? this.minPlayCount),
      maxPlayCount: clearMaxPlayCount ? null : (maxPlayCount ?? this.maxPlayCount),
      keyword: clearKeyword ? null : (keyword ?? this.keyword),
      artistContains: clearArtist ? null : (artistContains ?? this.artistContains),
      limit: (limit ?? this.limit).clamp(5, 300),
      sort: sort ?? this.sort,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'likedOnly': likedOnly,
      'offlineOnly': offlineOnly,
      'notPlayedInDays': notPlayedInDays,
      'maxDurationSeconds': maxDurationSeconds,
      'minDurationSeconds': minDurationSeconds,
      'minPlayCount': minPlayCount,
      'maxPlayCount': maxPlayCount,
      'keyword': keyword,
      'artistContains': artistContains,
      'limit': limit,
      'sort': sort.name,
    };
  }

  factory SmartPlaylistRules.fromJson(Map<String, dynamic> json) {
    final sortName = json['sort'] as String?;
    final parsedSort = SmartPlaylistSort.values.firstWhere(
      (s) => s.name == sortName,
      orElse: () => SmartPlaylistSort.leastRecentlyPlayed,
    );
    return SmartPlaylistRules(
      likedOnly: json['likedOnly'] as bool? ?? false,
      offlineOnly: json['offlineOnly'] as bool? ?? false,
      notPlayedInDays: (json['notPlayedInDays'] as num?)?.toInt(),
      maxDurationSeconds: (json['maxDurationSeconds'] as num?)?.toInt(),
      minDurationSeconds: (json['minDurationSeconds'] as num?)?.toInt(),
      minPlayCount: (json['minPlayCount'] as num?)?.toInt(),
      maxPlayCount: (json['maxPlayCount'] as num?)?.toInt(),
      keyword: json['keyword'] as String?,
      artistContains: json['artistContains'] as String?,
      limit: ((json['limit'] as num?)?.toInt() ?? 50).clamp(5, 300),
      sort: parsedSort,
    );
  }

  /// Pure-Dart heuristic parser supporting Roman Urdu & English smart playlist rules offline.
  static ({String name, SmartPlaylistRules rules}) parseLocally(
    String rawPrompt,
  ) {
    final lower = rawPrompt.toLowerCase();
    final liked = RegExp(r'\b(liked|favorite|favourite|pasand|heart|love)\b')
        .hasMatch(lower);
    final offline =
        RegExp(r'\b(offline|download|downloaded|saved)\b').hasMatch(lower);

    int? notPlayedDays;
    final daysMatch = RegExp(r'(\d+)\s*(?:din|days?|d)\b').firstMatch(lower);
    if (daysMatch != null &&
        RegExp(r'(nahi|nhi|not|unplayed|ago|se|skip|since|missed)')
            .hasMatch(lower)) {
      notPlayedDays = int.tryParse(daysMatch.group(1)!);
    }

    int? maxDur;
    int? minDur;
    final minMatch = RegExp(r'(\d+)\s*(?:minute|minutes|min|m)\b').firstMatch(lower);
    if (minMatch != null) {
      final secs = (int.tryParse(minMatch.group(1)!) ?? 0) * 60;
      if (secs > 0) {
        if (RegExp(r'(zyada|more|over|above|long|>|at least)').hasMatch(lower)) {
          minDur = secs;
        } else {
          maxDur = secs;
        }
      }
    }

    int? maxPlays;
    int? minPlays;
    if (RegExp(r'\b(never played|unplayed|0 play|nahi suna|nhi suna)\b')
            .hasMatch(lower) &&
        notPlayedDays == null) {
      maxPlays = 0;
    }
    if (RegExp(r'\b(most played|top|repeat|bar bar|zyada suna)\b')
        .hasMatch(lower)) {
      minPlays = 2;
    }

    final sort = minPlays != null
        ? SmartPlaylistSort.mostPlayed
        : (maxDur != null && notPlayedDays == null
            ? SmartPlaylistSort.shortest
            : SmartPlaylistSort.leastRecentlyPlayed);

    final rules = SmartPlaylistRules(
      likedOnly: liked,
      offlineOnly: offline,
      notPlayedInDays: notPlayedDays,
      maxDurationSeconds: maxDur,
      minDurationSeconds: minDur,
      minPlayCount: minPlays,
      maxPlayCount: maxPlays,
      sort: sort,
      limit: 50,
    );

    final nameParts = <String>[];
    if (liked) nameParts.add('Liked');
    if (offline) nameParts.add('Offline');
    if (notPlayedDays != null) nameParts.add('Forgotten ${notPlayedDays}d');
    if (maxDur != null) nameParts.add('Under ${maxDur ~/ 60}m');
    if (minDur != null) nameParts.add('Over ${minDur ~/ 60}m');

    return (
      name: nameParts.isEmpty ? 'Smart Mix' : nameParts.join(' • '),
      rules: rules,
    );
  }
}

/// Persisted dynamic playlist defined by [SmartPlaylistRules].
class SmartPlaylist {
  const SmartPlaylist({
    required this.id,
    required this.name,
    required this.rules,
    required this.createdAt,
  });

  final String id;
  final String name;
  final SmartPlaylistRules rules;
  final DateTime createdAt;

  SmartPlaylist copyWith({
    String? id,
    String? name,
    SmartPlaylistRules? rules,
    DateTime? createdAt,
  }) {
    return SmartPlaylist(
      id: id ?? this.id,
      name: name ?? this.name,
      rules: rules ?? this.rules,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'rules': rules.toJson(),
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory SmartPlaylist.fromJson(Map<String, dynamic> json) {
    final rawRules = json['rules'];
    return SmartPlaylist(
      id: json['id'] as String? ?? 'smart_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Smart Playlist',
      rules: rawRules is Map<String, dynamic>
          ? SmartPlaylistRules.fromJson(rawRules)
          : const SmartPlaylistRules(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
