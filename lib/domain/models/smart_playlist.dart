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
      parts.add(maxDurationSeconds! < 60
          ? '< ${maxDurationSeconds}s'
          : '< ${(maxDurationSeconds! / 60).round()}m');
    }
    if (minDurationSeconds != null && minDurationSeconds! > 0) {
      parts.add(minDurationSeconds! < 60
          ? '> ${minDurationSeconds}s'
          : '> ${(minDurationSeconds! / 60).round()}m');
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
    final sortName = json['sort'] is String ? json['sort'] as String : null;
    final parsedSort = SmartPlaylistSort.values.firstWhere(
      (s) => s.name == sortName,
      orElse: () => SmartPlaylistSort.leastRecentlyPlayed,
    );
    int? posInt(Object? v) {
      if (v is num) {
        final n = v.toInt();
        return n >= 0 ? n : null;
      }
      return null;
    }
    return SmartPlaylistRules(
      likedOnly: json['likedOnly'] == true,
      offlineOnly: json['offlineOnly'] == true,
      notPlayedInDays: posInt(json['notPlayedInDays']),
      maxDurationSeconds: posInt(json['maxDurationSeconds']),
      minDurationSeconds: posInt(json['minDurationSeconds']),
      minPlayCount: posInt(json['minPlayCount']),
      maxPlayCount: posInt(json['maxPlayCount']),
      keyword: json['keyword'] is String ? json['keyword'] as String : null,
      artistContains:
          json['artistContains'] is String ? json['artistContains'] as String : null,
      limit: (posInt(json['limit']) ?? 50).clamp(5, 300),
      sort: parsedSort,
    );
  }

  /// Pure-Dart heuristic parser supporting Roman Urdu & English smart playlist rules offline.
  static ({String name, SmartPlaylistRules rules}) parseLocally(
    String rawPrompt,
  ) {
    final lower = rawPrompt.toLowerCase();
    final hasLikedWord =
        RegExp(r'\b(liked|favorite|favourite|pasand|heart|love)\b')
            .hasMatch(lower);
    final negatedLiked = RegExp(
      r'\b(?:not|non|un|never)\s+(?:liked|favorite|favourite|loved)\b|\b(?:pasand|like)\s+(?:nahi|nhi)\b',
    ).hasMatch(lower);
    final liked = hasLikedWord && !negatedLiked;

    final hasOfflineWord =
        RegExp(r'\b(offline|download|downloaded|saved)\b').hasMatch(lower);
    final negatedOffline = RegExp(
      r'\b(?:not|non|un)\s+(?:offline|download|downloaded|saved)\b|\b(?:offline|download)\s+(?:nahi|nhi)\b',
    ).hasMatch(lower);
    final offline = hasOfflineWord && !negatedOffline;

    int? notPlayedDays;
    final daysMatch = RegExp(r'\b(\d+)\s*(?:din|days?|d)\b').firstMatch(lower);
    if (daysMatch != null &&
        RegExp(r'\b(nahi|nhi|not|unplayed|ago|se|skip|since|missed)\b')
            .hasMatch(lower)) {
      notPlayedDays = int.tryParse(daysMatch.group(1)!);
    }

    int? maxDur;
    int? minDur;
    final underMatch = RegExp(
      r'\b(?:under|below|less than|shorter than|max|<)\s*(\d+)\s*(?:minute|minutes|min|m)\b',
    ).firstMatch(lower);
    final overMatch = RegExp(
      r'\b(?:over|above|more than|longer than|at least|min|>)\s*(\d+)\s*(?:minute|minutes|min|m)\b',
    ).firstMatch(lower);
    if (underMatch != null) {
      final secs = (int.tryParse(underMatch.group(1)!) ?? 0) * 60;
      if (secs > 0) maxDur = secs;
    }
    if (overMatch != null) {
      final secs = (int.tryParse(overMatch.group(1)!) ?? 0) * 60;
      if (secs > 0) minDur = secs;
    }
    if (maxDur == null && minDur == null) {
      final minMatch =
          RegExp(r'\b(\d+)\s*(?:minute|minutes|min|m)\b').firstMatch(lower);
      if (minMatch != null) {
        final secs = (int.tryParse(minMatch.group(1)!) ?? 0) * 60;
        if (secs > 0) {
          if (RegExp(r'\b(zyada|more than|over|above|longer|at least)\b')
              .hasMatch(lower)) {
            minDur = secs;
          } else {
            maxDur = secs;
          }
        }
      }
    }

    int? maxPlays;
    int? minPlays;
    final neverPlayed = RegExp(
      r'\b(never played|unplayed|0 plays?|nahi suna|nhi suna)\b',
    ).hasMatch(lower);
    if (neverPlayed && notPlayedDays == null) {
      maxPlays = 0;
    } else if (RegExp(r'\b(most played|repeat|bar bar|zyada suna)\b')
            .hasMatch(lower) ||
        (RegExp(r'\btop\b').hasMatch(lower) && !neverPlayed)) {
      minPlays = 2;
    }
    final morePlaysMatch = RegExp(
      r'\b(?:more than|over|at least|>=?)\s*(\d+)\s*plays?\b',
    ).firstMatch(lower);
    if (morePlaysMatch != null && !neverPlayed) {
      minPlays = int.tryParse(morePlaysMatch.group(1)!);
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
    if (maxPlays == 0) nameParts.add('Unplayed');
    if (minPlays != null && minPlays > 0) nameParts.add('≥$minPlays Plays');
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
