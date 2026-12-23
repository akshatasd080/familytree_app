import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../app/router.dart';
import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/utils/upload_limits.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/ft_widgets.dart';
import '../../../../core/widgets/responsive.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/family_api_service.dart';
import '../../data/models/family_models.dart';
import '../../domain/media_comments.dart';
import '../providers/family_providers.dart';
import '../widgets/no_family_view.dart';
import '../widgets/avatar_preview_dialog.dart';

class FamilyMediaScreen extends StatefulWidget {
  const FamilyMediaScreen({super.key});

  @override
  State<FamilyMediaScreen> createState() => _FamilyMediaScreenState();
}

class _FamilyMediaScreenState extends State<FamilyMediaScreen>
    with FamilyIdReloadMixin {
  final _peopleQuery = TextEditingController();
  List<Map<String, dynamic>> _media = const [];
  List<FamilyMember> _members = const [];
  bool _loading = true;
  String? _error;
  String? _selectedAuthorId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      startWatchingFamilyId(_load);
      _load();
    });
  }

  @override
  void dispose() {
    stopWatchingFamilyId();
    _peopleQuery.dispose();
    super.dispose();
  }

  List<FamilyMember> get _peopleMatches {
    final q = _peopleQuery.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _members
        .where((m) {
          final hay =
              '${m.name} ${m.relationship ?? ''} ${m.location ?? ''}'
                  .toLowerCase();
          return hay.contains(q);
        })
        .take(8)
        .toList();
  }

  List<Map<String, dynamic>> get _visibleMedia {
    final authorId = _selectedAuthorId;
    final q = _peopleQuery.text.trim().toLowerCase();
    if (authorId == null && q.isEmpty) return _media;
    return _media.where((item) {
      final aid = _authorUserId(item);
      if (authorId != null && authorId.isNotEmpty) {
        return aid == authorId;
      }
      final name = _author(item).toLowerCase();
      return name.contains(q);
    }).toList();
  }

  Future<void> _load() async {
    final session = context.read<FamilySessionProvider>();
    if (session.familyId == null) await session.loadMine();
    if (!mounted) return;
    final familyId = session.familyId;
    if (familyId == null) {
      setState(() {
        _loading = false;
        _error = 'No family';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<FamilyApiService>();
      final results = await Future.wait([
        api.listFamilyMedia(familyId),
        api.listFamilyMembers(familyId),
      ]);
      final data = results[0].data;
      List list = const [];
      if (data is Map && data['media'] is List) {
        list = data['media'] as List;
      } else if (data is List) {
        list = data;
      }
      _media = list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final mdata = results[1].data;
      List mlist = const [];
      if (mdata is Map && mdata['members'] is List) {
        mlist = mdata['members'] as List;
      } else if (mdata is List) {
        mlist = mdata;
      }
      _members = mlist
          .whereType<Map>()
          .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _imageUrl(Map<String, dynamic> item) => mediaUrl(
        (item['url'] ??
                item['image'] ??
                item['path'] ??
                item['file_path'] ??
                item['filePath'])
            ?.toString(),
      );

  Map<String, dynamic>? _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  String _author(Map<String, dynamic> item) {
    final author = _asMap(item['author']);
    final user = _asMap(item['user']);
    final name = (item['authorName'] ??
            item['uploadedByName'] ??
            author?['name'] ??
            user?['name'] ??
            item['name'] ??
            '')
        .toString()
        .trim();
    return name.isEmpty ? 'Family' : name;
  }

  String? _authorUserId(Map<String, dynamic> item) {
    final author = _asMap(item['author']);
    final user = _asMap(item['user']);
    final id = (item['userId'] ??
            item['user_id'] ??
            item['authorId'] ??
            item['uploadedBy'] ??
            author?['id'] ??
            user?['id'] ??
            '')
        .toString()
        .trim();
    return id.isEmpty ? null : id;
  }

  String? _authorAvatarUrl(Map<String, dynamic> item) {
    final author = _asMap(item['author']);
    final user = _asMap(item['user']);
    return mediaUrl(
      (item['authorAvatar'] ??
              author?['avatar'] ??
              user?['avatar'] ??
              '')
          .toString(),
    );
  }

  FamilyMember? _memberForUserId(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    for (final m in _members) {
      if (m.userId == userId || m.id == userId) return m;
    }
    return null;
  }

  void _openUserProfile({
    FamilyMember? member,
    String? userId,
    String? name,
    String? avatarUrl,
  }) {
    final meId = context.read<AuthProvider>().user?.id;
    final resolved = member ?? _memberForUserId(userId);
    final resolvedId = resolved?.userId ?? resolved?.id ?? userId;
    final isMe = meId != null &&
        meId.isNotEmpty &&
        (resolvedId == meId ||
            resolved?.userId == meId ||
            resolved?.id == meId);

    if (isMe) {
      context.openShell('/family/profile');
      return;
    }

    final displayName =
        (resolved?.name ?? name ?? 'Family member').trim();
    final avatar = mediaUrl(resolved?.avatar) ?? avatarUrl;
    final peerId = resolved?.userId ?? userId;
    final posts = _media.where((p) {
      final aid = _authorUserId(p);
      if (peerId != null && peerId.isNotEmpty && aid == peerId) return true;
      if (resolved != null &&
          (aid == resolved.id || aid == resolved.userId)) {
        return true;
      }
      // Fallback: match by author name when ids missing.
      return _author(p).toLowerCase() == displayName.toLowerCase();
    }).toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.card,
      showDragHandle: true,
      builder: (ctx) {
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.88,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AvatarPreviewTap(
                      src: avatar,
                      name: displayName,
                      child: CircleAvatar(
                        radius: 36,
                        backgroundColor:
                            AppTheme.forest.withValues(alpha: 0.12),
                        backgroundImage:
                            avatar != null ? NetworkImage(avatar) : null,
                        child: avatar == null
                            ? Text(
                                displayName.isNotEmpty
                                    ? displayName[0].toUpperCase()
                                    : '?',
                                style: AppTheme.display(
                                  size: 28,
                                  color: AppTheme.forest,
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: AppTheme.display(size: 20),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${posts.length} post${posts.length == 1 ? '' : 's'}',
                            style: AppTheme.body(
                              size: 13,
                              color: AppTheme.muted,
                            ),
                          ),
                          if ((resolved?.relationship ?? '')
                              .trim()
                              .isNotEmpty)
                            Text(
                              resolved!.relationship!,
                              style: AppTheme.body(
                                size: 12,
                                color: AppTheme.mutedSoft,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (peerId != null &&
                    peerId.isNotEmpty &&
                    resolved?.hasLoginAccount == true &&
                    resolved?.isAlive != false)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.forest,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        context.openChat(peerUserId: peerId);
                      },
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Message'),
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.grid_on_rounded, size: 18, color: AppTheme.ink),
                    const SizedBox(width: 8),
                    Text(
                      'Posts',
                      style: AppTheme.body(weight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: posts.isEmpty
                      ? Center(
                          child: Text(
                            'No posts from $displayName yet.',
                            style: AppTheme.body(color: AppTheme.muted),
                          ),
                        )
                      : GridView.builder(
                          itemCount: posts.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 2,
                            mainAxisSpacing: 2,
                          ),
                          itemBuilder: (_, i) {
                            final post = posts[i];
                            final src = _imageUrl(post);
                            return InkWell(
                              onTap: () {
                                Navigator.pop(ctx);
                                _openPost(post);
                              },
                              child: src == null
                                  ? Container(
                                      color: AppTheme.softFill,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.all(6),
                                      child: Text(
                                        (post['caption'] ?? 'Post')
                                            .toString(),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: AppTheme.body(size: 11),
                                      ),
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: src,
                                      fit: BoxFit.cover,
                                    ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  int _likes(Map<String, dynamic> item) {
    final v = item['likesCount'] ??
        item['likeCount'] ??
        item['likes'] ??
        (item['likedBy'] is List ? (item['likedBy'] as List).length : 0);
    if (v is int) return v;
    return int.tryParse(v.toString()) ?? 0;
  }

  bool _likedByMe(Map<String, dynamic> item) =>
      item['likedByMe'] == true || item['liked'] == true;

  List<Map<String, dynamic>> _comments(Map<String, dynamic> item) {
    final c = item['comments'];
    if (c is! List) return const [];
    return c
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  String _commentAuthor(Map<String, dynamic> c) => mediaCommentAuthorName(c);

  String _commentBody(Map<String, dynamic> c) => mediaCommentBody(c);

  String _likesLabel(Map<String, dynamic> item) {
    final n = _likes(item);
    final mine = _likedByMe(item);
    if (n <= 0) return 'No likes yet';
    if (mine && n == 1) return 'Liked by you';
    if (mine) return 'Liked by you and ${n - 1} other${n - 1 == 1 ? '' : 's'}';
    return '$n like${n == 1 ? '' : 's'}';
  }

  void _openCommentAuthorProfile(Map<String, dynamic> c) {
    final uid = mediaCommentAuthorId(c) ?? _authorUserId(c);
    _openUserProfile(
      member: _memberForUserId(uid),
      userId: uid,
      name: _commentAuthor(c),
      avatarUrl: _authorAvatarUrl(c),
    );
  }

  Widget _commentBubble(
    Map<String, dynamic> c, {
    required bool isReply,
    required bool canDelete,
    VoidCallback? onReply,
    VoidCallback? onDelete,
  }) {
    final name = _commentAuthor(c);
    final body = _commentBody(c);
    if (body.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(left: isReply ? 28 : 0, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              final photo = _authorAvatarUrl(c);
              if (photo != null && photo.isNotEmpty) {
                showAvatarPreview(context, src: photo, name: name);
              } else {
                _openCommentAuthorProfile(c);
              }
            },
            borderRadius: BorderRadius.circular(99),
            child: CircleAvatar(
              radius: isReply ? 12 : 14,
              backgroundColor: AppTheme.forest.withValues(alpha: 0.12),
              backgroundImage: _authorAvatarUrl(c) != null
                  ? NetworkImage(_authorAvatarUrl(c)!)
                  : null,
              child: _authorAvatarUrl(c) == null
                  ? Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: AppTheme.body(
                        size: 11,
                        weight: FontWeight.w800,
                        color: AppTheme.forest,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.softFill,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.borderSoft),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _openCommentAuthorProfile(c),
                          child: Text(
                            name,
                            style: AppTheme.body(
                              size: 12,
                              weight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (canDelete)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          onPressed: onDelete,
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 16,
                            color: Color(0xFFE11D48),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  RichText(
                    text: mediaCommentBodySpan(
                      body,
                      base: AppTheme.body(size: 13),
                    ),
                  ),
                  if (onReply != null) ...[
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: onReply,
                      child: Text(
                        'Reply',
                        style: AppTheme.body(
                          size: 11,
                          weight: FontWeight.w800,
                          color: const Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _feelingTabs = <(String, String, List<(String, String)>)>[
    (
      'feelings',
      'Feelings',
      [
        ('😊', 'happy'),
        ('🥰', 'loved'),
        ('😎', 'cool'),
        ('🤩', 'excited'),
        ('😌', 'blessed'),
        ('😇', 'thankful'),
        ('💪', 'motivated'),
        ('😴', 'tired'),
        ('😢', 'sad'),
        ('😤', 'angry'),
        ('🤒', 'sick'),
        ('🤔', 'confused'),
      ],
    ),
    (
      'activities',
      'Activities',
      [
        ('🎉', 'celebrating'),
        ('✈️', 'traveling'),
        ('🍽️', 'eating'),
        ('☕', 'having coffee'),
        ('🎬', 'watching'),
        ('📚', 'reading'),
        ('🏃', 'exercising'),
        ('🎮', 'gaming'),
        ('🛒', 'shopping'),
        ('🎧', 'listening to music'),
        ('🧑‍🍳', 'cooking'),
        ('💤', 'relaxing'),
      ],
    ),
    (
      'family',
      'Family',
      [
        ('👨‍👩‍👧‍👦', 'with family'),
        ('❤️', 'grateful for family'),
        ('🏠', 'at home'),
        ('🎂', 'birthday vibes'),
        ('🪔', 'festival mood'),
        ('👶', 'with kids'),
        ('👴', 'with elders'),
        ('🤝', 'reunited'),
      ],
    ),
    (
      'weather',
      'Weather',
      [
        ('☀️', 'sunny'),
        ('🌧️', 'rainy'),
        ('❄️', 'cold'),
        ('🌤️', 'pleasant'),
        ('🌪️', 'stormy'),
        ('🌈', 'after the rain'),
      ],
    ),
  ];

  Future<void> _compose() async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    final caption = TextEditingController();
    String? path;
    (String, String)? feeling; // emoji, label
    var feelingTab = 0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final canPost = path != null ||
              caption.text.trim().isNotEmpty ||
              feeling != null;
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('New post', style: AppTheme.display(size: 20)),
                  const SizedBox(height: 12),
                  Material(
                    color: AppTheme.forest.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () async {
                        final file = await ImagePicker().pickImage(
                          source: ImageSource.gallery,
                          imageQuality: 85,
                        );
                        if (file != null) setLocal(() => path = file.path);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Ink(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppTheme.forest.withValues(alpha: 0.22),
                          ),
                        ),
                        child: path == null
                            ? SizedBox(
                                height: 140,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 32,
                                      color: AppTheme.forest,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Tap to choose photo (optional)',
                                      style: AppTheme.body(
                                        weight: FontWeight.w700,
                                        color: AppTheme.forest,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ClipRRect(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(13),
                                    ),
                                    child: AspectRatio(
                                      aspectRatio: 4 / 3,
                                      child: Image.file(
                                        File(path!),
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => ColoredBox(
                                          color: AppTheme.softFill,
                                          child: Icon(
                                            Icons.broken_image_outlined,
                                            color: AppTheme.muted,
                                            size: 36,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      8,
                                      8,
                                      8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Photo ready · tap to change',
                                            style: AppTheme.body(
                                              size: 12,
                                              weight: FontWeight.w700,
                                              color: AppTheme.forest,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              setLocal(() => path = null),
                                          style: TextButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFFE11D48),
                                            padding: EdgeInsets.zero,
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                          ),
                                          child: const Text('Remove'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: caption,
                    maxLines: 3,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Caption',
                      hintText: 'Say something, add a feeling, or a photo…',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (feeling != null)
                    Chip(
                      avatar: Text(feeling!.$1),
                      label: Text('feeling ${feeling!.$2}'),
                      onDeleted: () => setLocal(() => feeling = null),
                    ),
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showModalBottomSheet<(String, String)>(
                        context: ctx,
                        showDragHandle: true,
                        builder: (feelCtx) => StatefulBuilder(
                          builder: (feelCtx, setFeel) {
                            final tab = _feelingTabs[feelingTab];
                            return SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'How are you feeling?',
                                      style: AppTheme.display(size: 18),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        for (var i = 0;
                                            i < _feelingTabs.length;
                                            i++)
                                          ChoiceChip(
                                            label: Text(_feelingTabs[i].$2),
                                            selected: feelingTab == i,
                                            onSelected: (_) =>
                                                setFeel(() => feelingTab = i),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final item in tab.$3)
                                          ActionChip(
                                            avatar: Text(item.$1),
                                            label: Text(item.$2),
                                            onPressed: () =>
                                                Navigator.pop(feelCtx, item),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      );
                      if (picked != null) setLocal(() => feeling = picked);
                    },
                    icon: const Icon(Icons.emoji_emotions_outlined),
                    label: const Text('Feeling'),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed:
                          canPost ? () => Navigator.pop(ctx, true) : null,
                      child: const Text('Post'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final text = caption.text.trim();
    final feelingPhrase =
        feeling == null ? '' : '${feeling!.$1} feeling ${feeling!.$2}';
    final finalCaption =
        [text, feelingPhrase].where((e) => e.isNotEmpty).join('\n');
    if (path == null && finalCaption.isEmpty) return;
    try {
      if (path != null) {
        await assertUploadFile(
          path!,
          maxBytes: kMaxMediaBytes,
          allowedExt: kImageUploadExts,
        );
      }
      await context.read<FamilyApiService>().uploadFamilyMedia(
            familyId,
            filePath: path,
            caption: finalCaption.isEmpty ? null : finalCaption,
          );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _openPost(Map<String, dynamic> item) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    if (familyId == null) return;
    final id = (item['id'] ?? '').toString();
    final myUserId = context.read<AuthProvider>().user?.id;
    final isFamilyAdmin = context.read<FamilySessionProvider>().current?.isAdmin ==
            true ||
        context.read<FamilySessionProvider>().current?.isCreator == true;
    final authorUserId = _authorUserId(item);
    final canDelete = isFamilyAdmin ||
        (myUserId != null &&
            myUserId.isNotEmpty &&
            authorUserId != null &&
            authorUserId == myUserId);
    final commentCtrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.card,
      showDragHandle: true,
      builder: (ctx) {
        var likes = _likes(item);
        var liked = _likedByMe(item);
        var comments = List<Map<String, dynamic>>.from(_comments(item));
        String? replyParentId;
        String? replyToName;
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final url = _imageUrl(item);
            final threaded = mediaCommentThreadOrder(comments);
            final isCreator = context
                    .read<FamilySessionProvider>()
                    .current
                    ?.isCreator ==
                true;

            Future<void> sendComment() async {
              final body = commentCtrl.text.trim();
              if (body.isEmpty) return;
              try {
                final res = await context
                    .read<FamilyApiService>()
                    .commentFamilyMedia(
                      familyId,
                      id,
                      body,
                      parentId: replyParentId,
                      replyToName: replyToName,
                    );
                final data = res.data is Map
                    ? Map<String, dynamic>.from(res.data as Map)
                    : <String, dynamic>{};
                final created = _asMap(data['comment']) ??
                    <String, dynamic>{
                      'body': body,
                      'parentId': replyParentId,
                      'author': {'name': 'You', 'id': myUserId},
                      if (replyToName != null)
                        'replyTo': {'name': replyToName},
                    };
                setLocal(() {
                  comments = [...comments, created];
                  item['comments'] = comments;
                  commentCtrl.clear();
                  replyParentId = null;
                  replyToName = null;
                });
                if (mounted) setState(() {});
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            }

            Future<void> deleteComment(Map<String, dynamic> c) async {
              final commentId = (c['id'] ?? '').toString();
              if (commentId.isEmpty) return;
              final ok = await showDialog<bool>(
                context: ctx,
                builder: (dCtx) => AlertDialog(
                  title: const Text('Delete comment?'),
                  content: const Text('This cannot be undone.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dCtx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dCtx, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              try {
                await context.read<FamilyApiService>().deleteFamilyMediaComment(
                      familyId,
                      id,
                      commentId,
                    );
                setLocal(() {
                  final isRoot = mediaCommentParentId(c) == null;
                  comments = comments.where((row) {
                    final rid = (row['id'] ?? '').toString();
                    if (rid == commentId) return false;
                    if (isRoot && mediaCommentParentId(row) == commentId) {
                      return false;
                    }
                    return true;
                  }).toList();
                  item['comments'] = comments;
                });
                if (mounted) setState(() {});
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.85,
                child: Column(
                  children: [
                    if (url != null)
                      Expanded(
                        flex: 5,
                        child: CachedNetworkImage(
                          imageUrl: url,
                          fit: BoxFit.contain,
                          width: double.infinity,
                        ),
                      )
                    else if ((item['caption'] ?? '').toString().isNotEmpty)
                      Expanded(
                        flex: 2,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              item['caption'].toString(),
                              textAlign: TextAlign.center,
                              style: AppTheme.body(size: 16),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _author(item),
                              style: AppTheme.body(weight: FontWeight.w800),
                            ),
                            if ((item['caption'] ?? '').toString().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(item['caption'].toString()),
                              ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: () async {
                                    try {
                                      final res = await context
                                          .read<FamilyApiService>()
                                          .likeFamilyMedia(familyId, id);
                                      final data = res.data;
                                      setLocal(() {
                                        if (data is Map) {
                                          liked = data['liked'] == true;
                                          final count = data['likeCount'] ??
                                              data['likesCount'];
                                          if (count != null) {
                                            likes = count is int
                                                ? count
                                                : int.tryParse(
                                                      count.toString(),
                                                    ) ??
                                                    likes;
                                          } else {
                                            likes = liked
                                                ? likes + 1
                                                : (likes > 0 ? likes - 1 : 0);
                                          }
                                        }
                                        item['likedByMe'] = liked;
                                        item['likeCount'] = likes;
                                      });
                                    } catch (e) {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text('$e')),
                                      );
                                    }
                                  },
                                  icon: Icon(
                                    liked
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    color: AppTheme.accentPink,
                                  ),
                                ),
                                Text(
                                  liked
                                      ? (likes <= 1
                                          ? 'Liked by you'
                                          : 'Liked by you · $likes')
                                      : '$likes like${likes == 1 ? '' : 's'}',
                                  style: AppTheme.body(
                                    size: 13,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                const Spacer(),
                                if (canDelete)
                                  IconButton(
                                    onPressed: () async {
                                      try {
                                        await context
                                            .read<FamilyApiService>()
                                            .deleteFamilyMedia(familyId, id);
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        _load();
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        ScaffoldMessenger.of(ctx).showSnackBar(
                                          SnackBar(content: Text('$e')),
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.redAccent,
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              'Comments (${comments.length})',
                              style: AppTheme.body(weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: comments.isEmpty
                                  ? Text(
                                      'No comments yet — be the first.',
                                      style: AppTheme.body(
                                        size: 13,
                                        color: AppTheme.muted,
                                      ),
                                    )
                                  : ListView(
                                      children: [
                                        for (final c in threaded)
                                          _commentBubble(
                                            c,
                                            isReply:
                                                mediaCommentParentId(c) != null,
                                            canDelete: canDeleteMediaComment(
                                              comment: c,
                                              myUserId: myUserId,
                                              isFamilyCreator: isCreator,
                                            ),
                                            onReply: () {
                                              final rootId =
                                                  mediaCommentParentId(c) ??
                                                      (c['id'] ?? '').toString();
                                              setLocal(() {
                                                replyParentId = rootId;
                                                replyToName =
                                                    mediaCommentAuthorName(c);
                                                commentCtrl.text =
                                                    '@${mediaCommentAuthorName(c)} ';
                                                commentCtrl.selection =
                                                    TextSelection.collapsed(
                                                  offset:
                                                      commentCtrl.text.length,
                                                );
                                              });
                                            },
                                            onDelete: () => deleteComment(c),
                                          ),
                                      ],
                                    ),
                            ),
                            if (replyParentId != null) ...[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Replying to ${replyToName ?? 'comment'}',
                                        style: AppTheme.body(
                                          size: 12,
                                          weight: FontWeight.w700,
                                          color: const Color(0xFF0369A1),
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => setLocal(() {
                                        replyParentId = null;
                                        replyToName = null;
                                        commentCtrl.clear();
                                      }),
                                      child: const Text('Cancel'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: commentCtrl,
                                    decoration: InputDecoration(
                                      hintText: replyParentId != null
                                          ? 'Write a reply…'
                                          : 'Write a comment…',
                                    ),
                                    onSubmitted: (_) => sendComment(),
                                  ),
                                ),
                                IconButton(
                                  onPressed: sendComment,
                                  icon: const Icon(
                                    Icons.send,
                                    color: Color(0xFFFF5C8A),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _sharePostBody(Map<String, dynamic> item) {
    final author = _author(item);
    final caption = (item['caption'] ?? '').toString().trim();
    final image = _imageUrl(item);
    final buf = StringBuffer('Shared a post by $author');
    if (caption.isNotEmpty) {
      buf.write(':\n$caption');
    }
    if (image != null && image.isNotEmpty) {
      buf.write('\nTap to open: $image');
    }
    return buf.toString();
  }

  Future<void> _sharePostToChat(Map<String, dynamic> item) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    final myId = context.read<AuthProvider>().user?.id;
    if (familyId == null) return;

    // Show every family member (not only logged-in / "selected" ones).
    final candidates = _members
        .where((m) => myId == null || m.userId != myId)
        .toList()
      ..sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

    if (candidates.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No family members available to share with'),
        ),
      );
      return;
    }

    final picked = await showModalBottomSheet<FamilyMember>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.shellBg,
      builder: (ctx) {
        final h = MediaQuery.sizeOf(ctx).height * 0.72;
        return SafeArea(
          child: SizedBox(
            height: h,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Share to chat',
                        style: AppTheme.display(size: 20),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'All family members · ${candidates.length}',
                        style: AppTheme.body(
                          size: 13,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: candidates.length,
                    itemBuilder: (_, i) {
                      final m = candidates[i];
                      final canChat = m.hasLoginAccount;
                      final avatar = mediaUrl(m.avatar);
                      return ListTile(
                        enabled: canChat,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: CircleAvatar(
                          backgroundColor:
                              AppTheme.forest.withValues(alpha: 0.12),
                          backgroundImage: avatar != null
                              ? NetworkImage(avatar)
                              : null,
                          child: avatar == null
                              ? Text(
                                  m.name.isNotEmpty
                                      ? m.name[0].toUpperCase()
                                      : '?',
                                  style: TextStyle(
                                    color: AppTheme.forest,
                                    fontWeight: FontWeight.w800,
                                  ),
                                )
                              : null,
                        ),
                        title: Text(
                          m.name,
                          style: AppTheme.body(
                            weight: FontWeight.w700,
                            color: canChat ? null : AppTheme.muted,
                          ),
                        ),
                        subtitle: Text(
                          canChat
                              ? (m.relationship ?? 'Member')
                              : 'No login yet — invite them to chat',
                          style: AppTheme.body(
                            size: 12,
                            color: AppTheme.muted,
                          ),
                        ),
                        onTap: canChat
                            ? () => Navigator.pop(ctx, m)
                            : () {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${m.name} has no login account yet',
                                    ),
                                  ),
                                );
                              },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    final peerId = picked?.userId;
    if (peerId == null || peerId.isEmpty || !mounted) return;

    final body = _sharePostBody(item);
    try {
      await context.read<FamilyApiService>().sendFamilyChatMessage(
            familyId,
            peerId,
            body,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Shared with ${picked!.name}')),
      );
      context.openChat(peerUserId: peerId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _toggleLike(Map<String, dynamic> item) async {
    final familyId = context.read<FamilySessionProvider>().familyId;
    final id = (item['id'] ?? '').toString();
    if (familyId == null || id.isEmpty) return;
    try {
      final res =
          await context.read<FamilyApiService>().likeFamilyMedia(familyId, id);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        final liked = data['liked'] == true;
        item['likedByMe'] = liked;
        final count = data['likeCount'] ?? data['likesCount'];
        if (count != null) {
          item['likeCount'] =
              count is int ? count : int.tryParse('$count') ?? _likes(item);
        } else {
          item['likeCount'] =
              liked ? _likes(item) + 1 : (_likes(item) > 0 ? _likes(item) - 1 : 0);
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _buildPeopleSearch() {
    final matches = _peopleMatches;
    FamilyMember? selected;
    if (_selectedAuthorId != null) {
      for (final m in _members) {
        if (m.userId == _selectedAuthorId || m.id == _selectedAuthorId) {
          selected = m;
          break;
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _peopleQuery,
            onChanged: (_) => setState(() {
              if (_selectedAuthorId != null) _selectedAuthorId = null;
            }),
            decoration: InputDecoration(
              hintText: 'Search people in the feed…',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: (_peopleQuery.text.isNotEmpty ||
                      _selectedAuthorId != null)
                  ? IconButton(
                      tooltip: 'Clear',
                      onPressed: () => setState(() {
                        _peopleQuery.clear();
                        _selectedAuthorId = null;
                      }),
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
              filled: true,
              fillColor: AppTheme.card,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppTheme.borderSoft),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppTheme.borderSoft),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
          if (selected != null) ...[
            const SizedBox(height: 8),
            InputChip(
              avatar: CircleAvatar(
                backgroundImage: mediaUrl(selected.avatar) != null
                    ? NetworkImage(mediaUrl(selected.avatar)!)
                    : null,
                child: mediaUrl(selected.avatar) == null
                    ? Text(selected.name.isNotEmpty
                        ? selected.name[0].toUpperCase()
                        : '?')
                    : null,
              ),
              label: Text('${selected.name}\'s posts'),
              onDeleted: () => setState(() {
                _selectedAuthorId = null;
                _peopleQuery.clear();
              }),
            ),
          ] else if (matches.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in matches)
                  ActionChip(
                    avatar: CircleAvatar(
                      backgroundImage: mediaUrl(m.avatar) != null
                          ? NetworkImage(mediaUrl(m.avatar)!)
                          : null,
                      child: mediaUrl(m.avatar) == null
                          ? Text(
                              m.name.isNotEmpty ? m.name[0].toUpperCase() : '?',
                            )
                          : null,
                    ),
                    label: Text(m.name),
                    onPressed: () => setState(() {
                      _selectedAuthorId = m.userId ?? m.id;
                      _peopleQuery.text = m.name;
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStoriesStrip() {
    final living = _members.where((m) => m.isAlive).take(16).toList();
    if (living.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        itemCount: living.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          if (i == 0) {
            return _StoryBubble(
              label: 'Post',
              isCreate: true,
              onTap: _compose,
            );
          }
          final m = living[i - 1];
          return _StoryBubble(
            label: m.name.split(' ').first,
            avatarUrl: mediaUrl(m.avatar),
            onTap: () => _openUserProfile(member: m),
          );
        },
      ),
    );
  }

  Widget _buildFeedHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPeopleSearch(),
        _buildStoriesStrip(),
      ],
    );
  }

  Widget _buildFeed() {
    final visible = _visibleMedia;
    if (_media.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 100),
        children: [
          _buildFeedHeader(),
          const SizedBox(height: 48),
          Icon(Icons.photo_library_outlined, size: 48, color: AppTheme.muted),
          const SizedBox(height: 12),
          Text(
            'No family posts yet',
            textAlign: TextAlign.center,
            style: AppTheme.display(size: 20),
          ),
          const SizedBox(height: 8),
          Text(
            'Share a photo or feeling to start your family feed.',
            textAlign: TextAlign.center,
            style: AppTheme.body(color: AppTheme.muted),
          ),
          const SizedBox(height: 20),
          Center(
            child: FilledButton.icon(
              onPressed: _compose,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Create post'),
            ),
          ),
        ],
      );
    }
    if (visible.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 100, top: 4),
        children: [
          _buildFeedHeader(),
          const SizedBox(height: 40),
          Icon(Icons.person_search_rounded, size: 44, color: AppTheme.muted),
          const SizedBox(height: 12),
          Text(
            'No posts from this person in the loaded feed',
            textAlign: TextAlign.center,
            style: AppTheme.body(color: AppTheme.muted),
          ),
        ],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: 100, top: 4),
      itemCount: visible.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) return _buildFeedHeader();
        final item = visible[i - 1];
        final url = _imageUrl(item);
        final created =
            item['createdAt'] ?? item['created_at'] ?? item['uploadedAt'];
        final when = DateTime.tryParse('$created');
        final author = _author(item);
        final liked = _likedByMe(item);
        final caption = (item['caption'] ?? '').toString();
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: AppTheme.card,
            border: Border(
              top: BorderSide(color: AppTheme.borderSoft),
              bottom: BorderSide(color: AppTheme.borderSoft),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () {
                        final photo = _authorAvatarUrl(item);
                        if (photo != null && photo.isNotEmpty) {
                          showAvatarPreview(context, src: photo, name: author);
                          return;
                        }
                        _openUserProfile(
                          member: _memberForUserId(_authorUserId(item)),
                          userId: _authorUserId(item),
                          name: author,
                          avatarUrl: _authorAvatarUrl(item),
                        );
                      },
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.forest,
                              AppTheme.emerald600,
                              const Color(0xFFD4AF68),
                            ],
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 17,
                          backgroundColor: AppTheme.card,
                          child: CircleAvatar(
                            radius: 15,
                            backgroundColor:
                                AppTheme.forest.withValues(alpha: 0.12),
                            backgroundImage: _authorAvatarUrl(item) != null
                                ? NetworkImage(_authorAvatarUrl(item)!)
                                : null,
                            child: _authorAvatarUrl(item) == null
                                ? Text(
                                    author.isNotEmpty
                                        ? author[0].toUpperCase()
                                        : '?',
                                    style: AppTheme.body(
                                      weight: FontWeight.w800,
                                      color: AppTheme.forest,
                                      size: 13,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => _openUserProfile(
                          member: _memberForUserId(_authorUserId(item)),
                          userId: _authorUserId(item),
                          name: author,
                          avatarUrl: _authorAvatarUrl(item),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              author,
                              style: AppTheme.body(
                                weight: FontWeight.w800,
                                size: 14,
                              ),
                            ),
                            if (when != null)
                              Text(
                                DateFormat.MMMd()
                                    .add_jm()
                                    .format(when.toLocal()),
                                style: AppTheme.body(
                                  size: 11,
                                  color: AppTheme.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _openPost(item),
                      icon: Icon(Icons.more_horiz, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
              if (url != null)
                GestureDetector(
                  onDoubleTap: () => _toggleLike(item),
                  onTap: () => _openPost(item),
                  // Match web feed: full image with object-contain (no square crop).
                  child: Container(
                    width: double.infinity,
                    constraints: BoxConstraints(
                      maxHeight: context.isPhone ? 360 : 420,
                    ),
                    color: AppTheme.softFill,
                    alignment: Alignment.center,
                    child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      placeholder: (_, __) => const SizedBox(
                        height: 180,
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                      errorWidget: (_, __, ___) => SizedBox(
                        height: 160,
                        child: Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (caption.isNotEmpty)
                GestureDetector(
                  onTap: () => _openPost(item),
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppTheme.forest.withValues(alpha: 0.12),
                          AppTheme.cream,
                        ],
                      ),
                    ),
                    child: Text(
                      caption,
                      style: AppTheme.display(size: 18, height: 1.35),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => _toggleLike(item),
                      icon: Icon(
                        liked ? Icons.favorite_rounded : Icons.favorite_border,
                        color: liked ? AppTheme.accentPink : AppTheme.ink,
                      ),
                    ),
                    IconButton(
                      onPressed: () => _openPost(item),
                      icon: Icon(
                        Icons.mode_comment_outlined,
                        color: AppTheme.ink,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Share to chat',
                      onPressed: () => _sharePostToChat(item),
                      icon: Icon(
                        Icons.send_outlined,
                        color: AppTheme.ink,
                      ),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: GestureDetector(
                        onTap: () => _openPost(item),
                        child: Text(
                          '${_comments(item).length} comments',
                          style: AppTheme.body(
                            size: 12,
                            weight: FontWeight.w600,
                            color: AppTheme.mutedSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                child: Text(
                  _likesLabel(item),
                  style: AppTheme.body(
                    size: 12,
                    weight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              if (caption.isNotEmpty && url != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: RichText(
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: AppTheme.body(size: 13),
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: GestureDetector(
                            onTap: () => _openUserProfile(
                              member: _memberForUserId(_authorUserId(item)),
                              userId: _authorUserId(item),
                              name: author,
                              avatarUrl: _authorAvatarUrl(item),
                            ),
                            child: Text(
                              '$author ',
                              style: AppTheme.body(
                                size: 13,
                                weight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        TextSpan(text: caption),
                      ],
                    ),
                  ),
                )
              else
                const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final familyId = context.watch<FamilySessionProvider>().familyId;
    return FtBrandedPage(
      title: 'Family Feed',
      subtitle: 'Moments that keep us close ❤️',
      actions: [
        IconButton(
          tooltip: 'Chat',
          onPressed: () => context.openShell('/family/chat'),
          icon: Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.ink),
        ),
        Builder(
          builder: (context) {
            final unread =
                context.watch<FamilyNoticesUnreadProvider>().unreadCount;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: () => context.push('/family/activity'),
                  icon: Icon(
                    Icons.notifications_outlined,
                    color: AppTheme.ink,
                  ),
                ),
                if (unread > 0)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: FtCountBadge(count: unread, compact: true),
                  ),
              ],
            );
          },
        ),
      ],
      floatingActionButton: FloatingActionButton(
        heroTag: 'feed-compose-fab',
        onPressed: _compose,
        backgroundColor: AppTheme.forest,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add_rounded),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : familyId == null
              ? const NoFamilyView()
              : _error != null
                  ? Center(child: Text(_error!))
                  : ResponsiveBody(
                      maxWidth: context.isWide ? 720 : context.contentMaxWidth,
                      padding: EdgeInsets.zero,
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: _buildFeed(),
                      ),
                    ),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({
    required this.label,
    required this.onTap,
    this.avatarUrl,
    this.isCreate = false,
  });

  final String label;
  final VoidCallback onTap;
  final String? avatarUrl;
  final bool isCreate;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(40),
      child: SizedBox(
        width: 68,
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: isCreate
                    ? null
                    : LinearGradient(
                        colors: [
                          AppTheme.forest,
                          AppTheme.emerald600,
                          const Color(0xFFD4AF68),
                        ],
                      ),
                border: isCreate
                    ? Border.all(color: AppTheme.border, width: 1.5)
                    : null,
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.card,
                  border: Border.all(color: AppTheme.card, width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: isCreate
                    ? Icon(Icons.add, color: AppTheme.forest)
                    : avatarUrl != null
                        ? CachedNetworkImage(
                            imageUrl: avatarUrl!,
                            fit: BoxFit.cover,
                          )
                        : Center(
                            child: Text(
                              label.isNotEmpty ? label[0].toUpperCase() : '?',
                              style: AppTheme.body(
                                weight: FontWeight.w800,
                                color: AppTheme.forest,
                              ),
                            ),
                          ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 11, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
