import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../friends/common.dart';
import '../media/upload.dart';
import 'voice_note.dart';

class FeatureRequest {
  final int id;
  final int userId;
  final String title;
  final String? details;
  final String? voiceUrl;
  final String? imageUrl; // optional screenshot, so a request can double as a bug report
  final String? transcript; // Whisper's text of the voice note, filled in a few minutes after sending
  final String status; // new | approved | building | ready | planned | doing | done | declined
  final String? buildMode; // release | wait | local, set when approved
  final String? adminNote;
  final String? prUrl;
  final String? releasedIn;
  final DateTime createdAt;
  const FeatureRequest({
    required this.id,
    required this.userId,
    required this.title,
    this.details,
    this.voiceUrl,
    this.imageUrl,
    this.transcript,
    required this.status,
    this.buildMode,
    this.adminNote,
    this.prUrl,
    this.releasedIn,
    required this.createdAt,
  });

  factory FeatureRequest.fromJson(Map<String, dynamic> j) => FeatureRequest(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        title: j['title'] as String,
        details: j['details'] as String?,
        voiceUrl: j['voice_url'] as String?,
        imageUrl: j['image_url'] as String?,
        transcript: j['transcript'] as String?,
        status: (j['status'] ?? 'new') as String,
        buildMode: j['build_mode'] as String?,
        adminNote: j['admin_note'] as String?,
        prUrl: j['pr_url'] as String?,
        releasedIn: j['released_in'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );
}

List<(String, String, Color)> get requestStatuses => [
  ('new', 'New', Palette.tomato),
  ('approved', 'Approved', Color(0xFFF2A541)),
  ('building', 'Building', Color(0xFF1C9C9C)),
  ('ready', 'Next update', Color(0xFF5B4FC4)),
  ('planned', 'Planned', Color(0xFFF2A541)),
  ('doing', 'Doing', Color(0xFF1C9C9C)),
  ('done', 'Done', Color(0xFF3E8E5E)),
  ('declined', 'Declined', Palette.busy),
];

/// Statuses the admin sets by hand; approved -> building -> ready are driven by Claude's build.
const manualStatuses = {'new', 'planned', 'doing', 'done', 'declined'};

/// How Claude builds an approved request.
const buildModes = [
  ('release', 'Build and release it', 'Claude builds it, merges it and ships an update right away.'),
  ('wait', 'Build it, I release later', 'Claude builds and merges it; it goes out with your next release.'),
  ('local', 'Build on my laptop', 'Nothing starts now. Run /build-feature in Claude Code on your laptop.'),
];

/// A line under the request saying where it is.
String? progressLine(FeatureRequest r) => switch (r.status) {
      'approved' when r.buildMode == 'local' => 'Approved · waiting for /build-feature ${r.id} on the laptop',
      'approved' => 'Approved · Claude starts building it in a moment',
      'building' => 'Claude is building this right now',
      'ready' => 'Built! It comes in the next update',
      'done' when r.releasedIn != null => 'Shipped in ETP ${r.releasedIn} 🎉',
      _ => null,
    };

/// Body for the admin's PATCH: a blank note clears it.
Map<String, dynamic> requestPatch(String status, String note) =>
    {'status': status, 'admin_note': note.trim().isEmpty ? null : note.trim()};

Future<List<FeatureRequest>> loadFeatureRequests() async {
  final list = (await Api.instance.get('/feature-requests') as List)
      .map((j) => FeatureRequest.fromJson(j as Map<String, dynamic>))
      .toList();
  return list..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

class FeatureRequestsScreen extends StatefulWidget {
  const FeatureRequestsScreen({super.key});
  @override
  State<FeatureRequestsScreen> createState() => _FeatureRequestsScreenState();
}

class _FeatureRequestsScreenState extends State<FeatureRequestsScreen> {
  late Future<List<FeatureRequest>> _items = loadFeatureRequests();

  void _reload() => setState(() => _items = loadFeatureRequests());

  Future<void> _openSheet(Widget sheet) async {
    final changed = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => sheet);
    if (changed == true) _reload();
  }

  Future<void> _delete(FeatureRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this request?'),
        content: Text('"${r.title}" goes for everyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: Palette.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.delete('/feature-requests/${r.id}');
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meId = Session.instance.user?.id;
    final admin = Session.instance.isAdmin;
    return Scaffold(
      appBar: AppBar(title: const Text('Feature requests')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Palette.ink,
        foregroundColor: Palette.paper,
        onPressed: () => _openSheet(const _NewRequestSheet()),
        icon: const Icon(Icons.lightbulb_outline_rounded),
        label: const Text('Request a feature'),
      ),
      body: AsyncView(
        future: _items,
        onRetry: _reload,
        builder: (context, List<FeatureRequest> items) => RefreshIndicator(
          color: Palette.ink,
          onRefresh: () async {
            _reload();
            await _items;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              if (items.isEmpty)
                const EmptyNote('Nothing requested yet', 'What would make ETP better?'),
              for (final r in items)
                _RequestCard(
                  r,
                  onTap: admin ? () => _openSheet(_AdminSheet(r)) : null,
                  onDelete: admin || r.userId == meId ? () => _delete(r) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final (_, label, color) = requestStatuses.firstWhere((s) => s.$1 == status, orElse: () => requestStatuses.first);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        border: Border.fromBorderSide(inkSide),
      ),
      child: Text(label, style: TextStyle(color: onColor(color), fontWeight: FontWeight.w700, fontSize: 13)),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final FeatureRequest r;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  const _RequestCard(this.r, {this.onTap, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final who = Session.instance.memberById(r.userId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Palette.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: inkSide),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(r.title, style: HuddleTheme.display(19, weight: FontWeight.w700))),
                const SizedBox(width: 8),
                StatusPill(r.status),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Delete request',
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded, color: Palette.inkSoft),
                  )
                else
                  const SizedBox(width: 8),
              ]),
              if (r.details != null && r.details!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Text(r.details!, style: const TextStyle(fontSize: 15, height: 1.35)),
                ),
              if (r.imageUrl != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10, right: 8),
                  child: GestureDetector(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => Dialog(child: InteractiveViewer(child: Image.network(r.imageUrl!))),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: Image.network(
                          cloudinaryTransform(r.imageUrl!, 'c_limit,w_900,q_auto'),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          semanticLabel: 'Screenshot attached to the request',
                          errorBuilder: (_, _, _) => Container(
                            height: 60,
                            alignment: Alignment.center,
                            color: Palette.paperDeep,
                            child: Text('Image unavailable', style: TextStyle(color: Palette.inkSoft)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (r.voiceUrl != null)
                Padding(padding: const EdgeInsets.only(top: 10, right: 8), child: VoicePlayer(url: r.voiceUrl)),
              if (r.voiceUrl != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Text(
                    r.transcript ?? 'Transcribing the voice note…',
                    maxLines: 8,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Palette.inkSoft, fontStyle: r.transcript == null ? FontStyle.italic : null),
                  ),
                ),
              if (progressLine(r) case final line?)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Text(line, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              const SizedBox(height: 10),
              Row(children: [
                Avatar(who, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${Session.instance.nameOf(r.userId)} · ${DateFormat('d MMM').format(r.createdAt)}',
                      style: TextStyle(color: Palette.inkSoft)),
                ),
              ]),
              if (r.adminNote != null && r.adminNote!.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 10, right: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Palette.paperDeep, borderRadius: BorderRadius.circular(12)),
                  child: Text.rich(TextSpan(children: [
                    const TextSpan(text: 'Admin: ', style: TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: r.adminNote),
                  ])),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NewRequestSheet extends StatefulWidget {
  const _NewRequestSheet();
  @override
  State<_NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<_NewRequestSheet> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  String? _voicePath;
  XFile? _image;
  String? _progress;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'Give it a short title.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final details = _details.text.trim();
      String? voiceUrl;
      if (_voicePath != null) {
        setState(() => _progress = 'Uploading voice note…');
        final up = await uploadToCloudinary(XFile(_voicePath!), 'video');
        voiceUrl = up['secure_url'] as String?;
      }
      String? imageUrl;
      if (_image != null) {
        setState(() => _progress = 'Uploading screenshot…');
        final up = await uploadToCloudinary(_image!, 'image');
        imageUrl = up['secure_url'] as String?;
      }
      await Api.instance.post('/feature-requests', {
        'title': title,
        if (details.isNotEmpty) 'details': details,
        'voice_url': ?voiceUrl,
        'image_url': ?imageUrl,
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _pickImage() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
      if (x != null && mounted) setState(() => _image = x);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open your photos. Allow access in your phone settings.');
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Request a feature', style: HuddleTheme.display(24)),
          const SizedBox(height: 6),
          Text('Everyone in the crew can see requests.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'What should ETP do?', hintText: 'Dark mode for late nights'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _details,
            minLines: 4,
            maxLines: 10,
            maxLength: 4000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Describe it (optional)',
              hintText: 'What should happen? When would you use it? Who should see it? Anything it must not do?',
              hintMaxLines: 4,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 4),
          Text('Easier to say it? Record a voice note too.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 8),
          VoiceRecorder(onChanged: (p) => _voicePath = p),
          const SizedBox(height: 12),
          Text('Seen a bug? Attach a screenshot. Everyone can see it.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickImage,
              icon: const Icon(Icons.image_outlined),
              label: Text(_image == null ? 'Attach a screenshot' : 'Change screenshot'),
            ),
            if (_image != null)
              TextButton(onPressed: _busy ? null : () => setState(() => _image = null), child: const Text('Remove')),
          ]),
          if (_image != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_image!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.inkSoft)),
            ),
          const SizedBox(height: 12),
          FormError(_error),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? (_progress ?? 'Sending…') : 'Send request'),
          ),
        ]),
      );
}

class _AdminSheet extends StatefulWidget {
  final FeatureRequest r;
  const _AdminSheet(this.r);
  @override
  State<_AdminSheet> createState() => _AdminSheetState();
}

class _AdminSheetState extends State<_AdminSheet> {
  late String _status = widget.r.status;
  String _mode = 'wait';
  late final _note = TextEditingController(text: widget.r.adminNote);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save({bool approve = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.patch('/feature-requests/${widget.r.id}', {
        ...requestPatch(approve ? 'approved' : _status, _note.text),
        if (approve) 'build_mode': _mode,
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final canApprove = manualStatuses.contains(r.status) && r.status != 'done';
    return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(r.title, style: HuddleTheme.display(22)),
          if (r.status == 'approved' && r.buildMode == 'local') ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: '/build-feature ${r.id}'));
                toast(context, 'Copied. Paste it into Claude Code on your laptop.');
              },
              icon: const Icon(Icons.copy_rounded),
              label: Text('Copy /build-feature ${r.id}'),
            ),
          ],
          if (r.prUrl != null) ...[
            const SizedBox(height: 8),
            SelectableText('Merged: ${r.prUrl}', style: TextStyle(color: Palette.inkSoft)),
          ],
          if (canApprove) ...[
            const SizedBox(height: 16),
            Text('Approve and let Claude build it', style: HuddleTheme.display(17, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final (value, label, help) in buildModes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: _mode == value ? Palette.paperDeep : Palette.paper,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: Palette.ink, width: _mode == value ? 2 : 1),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _mode = value),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Icon(_mode == value ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(help, style: TextStyle(color: Palette.inkSoft)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            FilledButton.icon(
              onPressed: _busy ? null : () => _save(approve: true),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(_busy ? 'Starting…' : 'Approve'),
            ),
            const SizedBox(height: 20),
            Text('Or just set a status', style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (value, label, color) in requestStatuses.where((s) => manualStatuses.contains(s.$1)))
              ChoiceChip(
                label: Text(label),
                selected: _status == value,
                showCheckmark: false,
                selectedColor: color,
                side: inkSide,
                labelStyle: TextStyle(
                  color: _status == value ? onColor(color) : Palette.ink,
                  fontWeight: FontWeight.w700,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => setState(() => _status = value),
              ),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Note to the crew (optional)', hintText: 'Coming next week'),
          ),
          const SizedBox(height: 16),
          FormError(_error),
          OutlinedButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save status and note')),
        ]),
      );
  }
}

/// Admin entry row for the Crew screen, with the count of new requests.
class FeatureRequestsRow extends StatefulWidget {
  const FeatureRequestsRow({super.key});
  @override
  State<FeatureRequestsRow> createState() => _FeatureRequestsRowState();
}

class _FeatureRequestsRowState extends State<FeatureRequestsRow> {
  int? _newCount;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    try {
      final items = await loadFeatureRequests();
      if (mounted) setState(() => _newCount = items.where((r) => r.status == 'new').length);
    } catch (_) {
      // The row still opens the screen, which shows its own error and retry.
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FeatureRequestsScreen()));
          _count();
        },
        child: Row(children: [
          const Icon(Icons.lightbulb_outline_rounded),
          const SizedBox(width: 8),
          const Expanded(child: Text('Feature requests')),
          if ((_newCount ?? 0) > 0)
            Semantics(
              label: '$_newCount new',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: Palette.tomato, borderRadius: BorderRadius.circular(999)),
                child: Text('$_newCount new',
                    style: TextStyle(color: onColor(Palette.tomato), fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
        ]),
      );
}
