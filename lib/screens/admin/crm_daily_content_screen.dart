import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../constants/app_colors.dart';
import '../../services/api_service.dart';

/// Aaj ka content: seven ready posts a day (topic, fact, poll, news, trick,
/// update, challenge) tied to our roadmap. Each comes with a branded image
/// card. Nothing is sent from here: the founder shares by hand to WhatsApp.
class CrmDailyContentScreen extends StatefulWidget {
  const CrmDailyContentScreen({super.key});

  @override
  State<CrmDailyContentScreen> createState() => _CrmDailyContentScreenState();
}

class _CrmDailyContentScreenState extends State<CrmDailyContentScreen> {
  Map<String, dynamic>? _pack;
  List<dynamic> _days = [];
  String _day = '';
  bool _loading = true;
  bool _regenerating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _plain(Object e) {
    final s = e.toString().replaceFirst('Exception: ', '');
    return s.length > 160 ? 'Content abhi load nahi hua. Dobara try karo.' : s;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pack = await ApiService.dailyContent(_day);
      List<dynamic> days = _days;
      try {
        days = await ApiService.dailyContentDays();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _pack = pack;
        _days = days;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _plain(e);
        _loading = false;
      });
    }
  }

  Future<void> _regenerate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Aaj ka content naya banaun?'),
        content: const Text('Aaj ke saare 7 posts badal jayenge.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Rehne do')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Naya banao')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _regenerating = true);
    try {
      final pack = await ApiService.dailyContentRegenerate();
      if (mounted) setState(() => _pack = pack);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_plain(e))));
    }
    if (mounted) setState(() => _regenerating = false);
  }

  bool get _isToday => _day.isEmpty || (_days.isNotEmpty && _days.first['day'] == _day);

  @override
  Widget build(BuildContext context) {
    final items = (_pack?['items'] as List?) ?? [];
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text('Aaj ka content', style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 17)),
        actions: [
          if (_days.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Pichhle din',
              icon: const Icon(Icons.calendar_month_rounded),
              onSelected: (d) {
                _day = d;
                _load();
              },
              itemBuilder: (_) => [
                for (final d in _days)
                  PopupMenuItem(value: d['day'] as String, child: Text('${d['day']}  ·  ${d['focus']}', overflow: TextOverflow.ellipsis)),
              ],
            ),
          if (_isToday)
            IconButton(
              tooltip: 'Aaj ka content naya banao',
              onPressed: _regenerating || _loading ? null : _regenerate,
              icon: _regenerating
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.autorenew_rounded),
            ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Aaj ka content ban raha hai…'),
            ]))
          : _error != null
              ? Center(
                  child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Dobara try karo')),
                  ]),
                ))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      Text('${_pack?['day'] ?? ''}  ·  Focus: ${_pack?['focus'] ?? ''}',
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      const SizedBox(height: 4),
                      const Text('Kuch bhi apne aap nahi jaata. Padho, theek lage to share karo.',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                      const SizedBox(height: 12),
                      for (final it in items)
                        _ContentTile(item: Map<String, dynamic>.from(it), day: '${_pack?['day'] ?? ''}'),
                    ],
                  ),
                ),
    );
  }
}

const _kindColor = {
  'topic': Color(0xFF1565C0),
  'fact': Color(0xFF6A1B9A),
  'poll': Color(0xFF00897B),
  'news': Color(0xFF37474F),
  'trick': Color(0xFFD4500A),
  'update': Color(0xFF2E7D32),
  'challenge': Color(0xFFC62828),
};

class _ContentTile extends StatefulWidget {
  final Map<String, dynamic> item;
  final String day;
  const _ContentTile({required this.item, required this.day});

  @override
  State<_ContentTile> createState() => _ContentTileState();
}

class _ContentTileState extends State<_ContentTile> {
  final _cardKey = GlobalKey();
  bool _sharing = false;

  Map<String, dynamic> get it => widget.item;
  String get _text => '${it['share_text'] ?? ''}';

  Future<void> _share({required bool withImage}) async {
    setState(() => _sharing = true);
    try {
      if (withImage) {
        final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary == null) throw 'Image abhi tayyar nahi hai';
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw 'Image nahi ban payi';
        final file = XFile.fromData(bytes.buffer.asUint8List(),
            name: 'altrobyte-${it['kind']}-${widget.day}.png', mimeType: 'image/png');
        await Share.shareXFiles([file], text: _text);
      } else {
        await Share.share(_text);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share nahi hua: $e')));
      }
    }
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    final color = _kindColor[it['kind']] ?? AppColors.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3E7EC)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('${it['emoji'] ?? ''} ${it['label'] ?? ''}',
              style: TextStyle(fontWeight: FontWeight.w700, color: color, fontSize: 13)),
          const Spacer(),
          if (it['check'] == true)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(20)),
              child: const Text('Bhejne se pehle fact check karo', style: TextStyle(fontSize: 11, color: Color(0xFFE65100))),
            ),
        ]),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: RepaintBoundary(key: _cardKey, child: _PostCard(item: it, color: color)),
          ),
        ),
        const SizedBox(height: 12),
        SelectableText(_text, style: const TextStyle(fontSize: 13.5, height: 1.4)),
        if (it['source'] != null) ...[
          const SizedBox(height: 6),
          Text('Source: ${it['source']} — "${it['headline'] ?? ''}"',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF128C7E)),
            onPressed: _sharing ? null : () => _share(withImage: true),
            icon: const Icon(Icons.share_rounded, size: 18),
            label: const Text('Photo + text share'),
          ),
          OutlinedButton.icon(
            onPressed: _sharing ? null : () => _share(withImage: false),
            icon: const Icon(Icons.chat_rounded, size: 18),
            label: const Text('Sirf text'),
          ),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _text));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Text copy ho gaya')));
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy'),
          ),
        ]),
      ]),
    );
  }
}

/// The square image that goes with the post: brand colours, label, one big line.
class _PostCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final Color color;
  const _PostCard({required this.item, required this.color});

  @override
  Widget build(BuildContext context) {
    final options = (item['options'] as List?)?.cast<dynamic>() ?? const [];
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primaryDark, AppColors.primary],
          ),
        ),
        child: Stack(children: [
          Positioned(
            right: -40,
            top: -40,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.35)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(20)),
                child: Text('${item['emoji'] ?? ''}  ${(item['label'] ?? '').toString().toUpperCase()}',
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
              ),
              const Spacer(),
              Text('${item['card'] ?? item['title'] ?? ''}',
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700, height: 1.2)),
              if (options.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (var i = 0; i < options.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                      child: Text('${String.fromCharCode(65 + i)})  ${options[i]}',
                          style: GoogleFonts.poppins(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
                    ),
                  ),
              ],
              const Spacer(),
              Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset('assets/images/altrobyte_icon.png', width: 26, height: 26),
                ),
                const SizedBox(width: 8),
                Text('Altrobyte Lab',
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text('altrobytelab.com', style: GoogleFonts.poppins(color: Colors.white70, fontSize: 11)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
