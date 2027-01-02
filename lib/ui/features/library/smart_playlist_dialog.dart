import 'package:flutter/material.dart';

import '../../../domain/models/smart_playlist.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/library_viewmodel.dart';

/// Opens a visual + AI natural-language Smart Playlist rule editor.
Future<SmartPlaylist?> showSmartPlaylistEditor(
  BuildContext context, {
  required LibraryViewModel library,
  SmartPlaylist? existing,
}) {
  final p = context.palette;
  return showModalBottomSheet<SmartPlaylist>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => _SmartPlaylistEditorBody(
      library: library,
      existing: existing,
    ),
  );
}

class _SmartPlaylistEditorBody extends StatefulWidget {
  const _SmartPlaylistEditorBody({
    required this.library,
    this.existing,
  });

  final LibraryViewModel library;
  final SmartPlaylist? existing;

  @override
  State<_SmartPlaylistEditorBody> createState() =>
      _SmartPlaylistEditorBodyState();
}

class _SmartPlaylistEditorBodyState extends State<_SmartPlaylistEditorBody> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _aiPromptCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _keywordCtrl;
  late SmartPlaylistRules _rules;
  bool _parsing = false;
  String? _aiMessage;

  @override
  void initState() {
    super.initState();
    _rules = widget.existing?.rules ??
        const SmartPlaylistRules(
          likedOnly: true,
          notPlayedInDays: 30,
          maxDurationSeconds: 240,
        );
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _aiPromptCtrl = TextEditingController();
    _artistCtrl = TextEditingController(text: _rules.artistContains ?? '');
    _keywordCtrl = TextEditingController(text: _rules.keyword ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _aiPromptCtrl.dispose();
    _artistCtrl.dispose();
    _keywordCtrl.dispose();
    super.dispose();
  }

  Future<void> _parseNaturalLanguage() async {
    final prompt = _aiPromptCtrl.text.trim();
    if (prompt.isEmpty) return;
    setState(() {
      _parsing = true;
      _aiMessage = null;
    });
    try {
      final parsed = widget.library.parseSmartPlaylistPrompt(prompt);
      if (!mounted) return;
      setState(() {
        _rules = parsed.rules;
        if (_nameCtrl.text.trim().isEmpty) {
          _nameCtrl.text = parsed.name;
        }
        _artistCtrl.text = parsed.rules.artistContains ?? '';
        _keywordCtrl.text = parsed.rules.keyword ?? '';
        _aiMessage = 'Rules applied!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiMessage = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final finalRules = _rules.copyWith(
        artistContains: _artistCtrl.text.trim(),
        clearArtist: _artistCtrl.text.trim().isEmpty,
        keyword: _keywordCtrl.text.trim(),
        clearKeyword: _keywordCtrl.text.trim().isEmpty,
      );
      final name = _nameCtrl.text.trim().isEmpty
          ? 'Smart Mix'
          : _nameCtrl.text.trim();
      SmartPlaylist saved;
      if (widget.existing != null) {
        saved = widget.existing!.copyWith(name: name, rules: finalRules);
        await widget.library.updateSmartPlaylist(saved);
      } else {
        saved = await widget.library.createSmartPlaylist(
          name: name,
          rules: finalRules,
        );
      }
      if (mounted) Navigator.of(context).pop(saved);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final liveRules = _rules.copyWith(
      artistContains: _artistCtrl.text.trim(),
      clearArtist: _artistCtrl.text.trim().isEmpty,
      keyword: _keywordCtrl.text.trim(),
      clearKeyword: _keywordCtrl.text.trim().isEmpty,
    );
    final matchCount = widget.library.evaluateSmartRules(liveRules).length;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) {
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.existing != null
                        ? 'Edit Smart Playlist'
                        : 'New Smart Playlist',
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: p.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$matchCount matches',
                      style: TextStyle(
                        color: p.onPrimaryContainer,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Natural-language AI rule builder
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border.withValues(alpha: 0.55)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 15, color: p.accent),
                        const SizedBox(width: 6),
                        Text(
                          'Describe rules in plain words',
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _aiPromptCtrl,
                            onSubmitted: (_) => _parseNaturalLanguage(),
                            style: TextStyle(color: p.ink, fontSize: 12.5),
                            decoration: InputDecoration(
                              hintText: 'not played in 30 days + liked + under 4 min',
                              hintStyle: TextStyle(color: p.mutedInk, fontSize: 11.5),
                              isDense: true,
                              filled: true,
                              fillColor: p.secondary,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: _parsing ? null : _parseNaturalLanguage,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                          ),
                          child: _parsing
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Apply', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (_aiMessage != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _aiMessage!,
                        style: TextStyle(color: p.accent, fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Playlist Name',
                  hintText: 'Forgotten Favorites (< 4m)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),

              Text(
                'SOURCE & LIKES',
                style: TextStyle(
                  color: p.mutedInk,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    selected: _rules.likedOnly,
                    label: const Text('Liked Only'),
                    onSelected: (v) =>
                        setState(() => _rules = _rules.copyWith(likedOnly: v)),
                  ),
                  FilterChip(
                    selected: _rules.offlineOnly,
                    label: const Text('Offline Only'),
                    onSelected: (v) =>
                        setState(() => _rules = _rules.copyWith(offlineOnly: v)),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              Text(
                'NOT PLAYED IN',
                style: TextStyle(
                  color: p.mutedInk,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [null, 7, 14, 30, 60, 90].map((days) {
                  return ChoiceChip(
                    label: Text(days == null ? 'Any time' : '$days+ days'),
                    selected: _rules.notPlayedInDays == days,
                    onSelected: (_) => setState(() {
                      _rules = days == null
                          ? _rules.copyWith(clearNotPlayedInDays: true)
                          : _rules.copyWith(notPlayedInDays: days);
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),

              Text(
                'MAX DURATION',
                style: TextStyle(
                  color: p.mutedInk,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [null, 180, 240, 300, 360].map((sec) {
                  return ChoiceChip(
                    label: Text(sec == null ? 'Any' : '< ${sec ~/ 60} min'),
                    selected: _rules.maxDurationSeconds == sec,
                    onSelected: (_) => setState(() {
                      _rules = sec == null
                          ? _rules.copyWith(clearMaxDuration: true)
                          : _rules.copyWith(maxDurationSeconds: sec);
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),

              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _artistCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Artist filter (optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _keywordCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Keyword (optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              Text(
                'SORT & LIMIT',
                style: TextStyle(
                  color: p.mutedInk,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SmartPlaylistSort.values.map((s) {
                  return ChoiceChip(
                    label: Text(s.label, style: const TextStyle(fontSize: 11.5)),
                    selected: _rules.sort == s,
                    onSelected: (_) =>
                        setState(() => _rules = _rules.copyWith(sort: s)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: const [15, 25, 50, 100].map((lim) {
                  return ChoiceChip(
                    label: Text('Top $lim', style: const TextStyle(fontSize: 11.5)),
                    selected: _rules.limit == lim,
                    onSelected: (_) =>
                        setState(() => _rules = _rules.copyWith(limit: lim)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: Text(
                    widget.existing != null
                        ? 'Save Changes ($matchCount songs)'
                        : 'Create Smart Playlist ($matchCount songs)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
