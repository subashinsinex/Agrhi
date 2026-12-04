import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:agrhi/views/shared/user_safety_actions.dart';
import 'package:flutter/services.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:video_player/video_player.dart';

final _activeVideoId = ValueNotifier<String?>(null);

const _kCategoryLabels = <String, String>{
  'general': 'General',
  'crop_disease': 'Disease',
  'tips': 'Tips',
  'weather': 'Weather',
  'market': 'Market',
  'equipment': 'Equipment',
};

class CommunityPostCard extends StatefulWidget {
  final Map<String, dynamic> post;
  final String Function(String?) fullUrl;
  final String Function(String?) videoStreamUrl;
  final int Function(dynamic) toInt;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final VoidCallback onReport;
  final VoidCallback? onAuthor;
  final Map<String, String> mediaHeaders;

  const CommunityPostCard({
    super.key,
    required this.post,
    required this.fullUrl,
    required this.videoStreamUrl,
    required this.toInt,
    required this.onLike,
    required this.onComment,
    required this.onReport,
    this.onAuthor,
    this.mediaHeaders = const {},
  });

  @override
  State<CommunityPostCard> createState() => _CommunityPostCardState();
}

class _CommunityPostCardState extends State<CommunityPostCard> {
  bool _isExpanded = false;

  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _isPlaying = false;
  bool _isMuted = true;
  bool _initStarted = false;
  bool _showThumbnail = true;

  @override
  void initState() {
    super.initState();
    _activeVideoId.addListener(_onActiveVideoChanged);
  }

  void _onActiveVideoChanged() {
    final myId = widget.post['id']?.toString();
    if (_activeVideoId.value != myId &&
        _isPlaying &&
        _videoController != null) {
      _videoController!.pause();
      if (mounted) setState(() => _isPlaying = false);
    }
  }

  @override
  void dispose() {
    _activeVideoId.removeListener(_onActiveVideoChanged);
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _initVideo(String url) async {
    if (_initStarted) return;
    _initStarted = true;
    final ctrl = VideoPlayerController.networkUrl(
      Uri.parse(url),
      httpHeaders: widget.mediaHeaders,
    );
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(0);
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      setState(() {
        _videoController = ctrl;
        _isVideoInitialized = true;
        _isPlaying = true;
        _isMuted = true;
        _showThumbnail = false;
      });
      _activeVideoId.value = widget.post['id']?.toString();
      await ctrl.play();
    } catch (_) {
      ctrl.dispose();
      if (mounted) {
        setState(() {
          _initStarted = false;
          _showThumbnail = true;
          _videoController = null;
          _isVideoInitialized = false;
        });
      }
    }
  }

  void _onThumbnailTap(String streamUrl) {
    setState(() => _showThumbnail = false);
    _initVideo(streamUrl);
  }

  void _togglePlayPause() {
    if (_videoController == null) return;
    if (_isPlaying) {
      _videoController!.pause();
      if (_activeVideoId.value == widget.post['id']?.toString()) {
        _activeVideoId.value = null;
      }
    } else {
      _videoController!.play();
      _activeVideoId.value = widget.post['id']?.toString();
    }
    setState(() => _isPlaying = !_isPlaying);
  }

  void _toggleMute() {
    if (_videoController == null) return;
    _videoController!.setVolume(_isMuted ? 1.0 : 0.0);
    setState(() => _isMuted = !_isMuted);
  }

  String _fmt(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final isLiked = post['is_liked_by_me'] as bool? ?? false;
    final mediaUrl = post['media_url'] as String?;
    final mediaType = post['media_type'] as String? ?? 'none';
    final createdAt = DateTime.tryParse(post['created_at']?.toString() ?? '');
    final authorPic = post['author_pic'] as String?;
    final authorName = (post['author_name'] as String? ?? '').trim();
    final name = authorName.isEmpty ? 'Farmer' : authorName;
    final hasAvatar =
        authorPic != null && authorPic != 'no-image' && authorPic.isNotEmpty;
    final content = post['author_user_id'] == null && post['content'] == ''
        ? 'This post was deleted.'
        : post['content'] as String? ?? '';
    final likes = widget.toInt(post['likes_count']);
    final comments = widget.toInt(post['comments_count']);
    final category =
        _kCategoryLabels[post['category']] ??
        (post['category_label'] as String? ?? '');
    final text = Theme.of(context).textTheme;
    const ink = Color(0xFF183B2B);
    const muted = Color(0xFF465649);
    const border = Color(0xFFDCE4D8);
    const tint = Color(0xFFE9F0E5);
    final avatarText = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        name.characters.first.toUpperCase(),
        style: text.titleSmall?.copyWith(
          color: ink,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    final hasLongText = content.length > 120;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(13, 10, 5, 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ClipOval(
                      child: SizedBox.square(
                        dimension: 38,
                        child: ColoredBox(
                          color: tint,
                          child: hasAvatar
                              ? Image.network(
                                  widget.fullUrl(authorPic),
                                  cacheWidth:
                                      (38 *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil(),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      Center(child: avatarText),
                                )
                              : Center(child: avatarText),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        InkWell(
                          onTap: widget.onAuthor,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: SmartReTranslator(
                              text: name,
                              style: text.titleMedium?.copyWith(
                                color: widget.onAuthor == null
                                    ? ink
                                    : AppColors.primaryGreen,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 9,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (category.isNotEmpty)
                              SmartReTranslator(
                                text: category,
                                style: text.bodySmall?.copyWith(
                                  color: AppColors.primaryGreen,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (createdAt != null)
                              Text(
                                timeago.format(createdAt),
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (post['is_my_post'] != true &&
                      post['author_user_id'] is String)
                    PopupMenuTheme(
                      data: const PopupMenuThemeData(
                        color: Colors.white,
                        surfaceTintColor: Colors.transparent,
                      ),
                      child: UserSafetyActions(
                        userId: post['author_user_id'] as String,
                        sourceType: 'community_post',
                        sourceId: post['id'].toString(),
                      ),
                    ),
                ],
              ),
            ),
            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 0, 13, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmartReTranslator(
                      text: content,
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.textPrimary,
                        height: 1.45,
                      ),
                      maxLines: hasLongText && !_isExpanded ? 3 : null,
                      overflow: hasLongText && !_isExpanded
                          ? TextOverflow.ellipsis
                          : null,
                    ),
                    if (hasLongText)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(48, 42),
                          foregroundColor: AppColors.primaryGreen,
                        ),
                        onPressed: () =>
                            setState(() => _isExpanded = !_isExpanded),
                        child: SmartReTranslator(
                          text: _isExpanded ? 'See less' : 'See more',
                        ),
                      ),
                  ],
                ),
              ),
            if (mediaUrl != null && mediaType != 'none')
              _buildMedia(mediaUrl, mediaType),
            const Divider(height: 1, color: border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              child: Wrap(
                spacing: 5,
                runSpacing: 0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _PostAction(
                    label: '$likes',
                    tooltip: isLiked ? 'Unlike post' : 'Like post',
                    icon: isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    selected: isLiked,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.onLike();
                    },
                  ),
                  _PostAction(
                    label: '$comments',
                    tooltip: 'View comments',
                    icon: Icons.chat_bubble_outline_rounded,
                    onTap: widget.onComment,
                  ),
                  _PostAction(
                    label: 'Report',
                    tooltip: 'Report post',
                    icon: Icons.flag_outlined,
                    onTap: widget.onReport,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMedia(String? mediaUrl, String mediaType) {
    final url = widget.fullUrl(mediaUrl);

    if (mediaType == 'video') {
      final streamUrl = widget.videoStreamUrl(mediaUrl);
      final thumbUrl = widget.post['video_thumbnail'] != null
          ? widget.fullUrl(widget.post['video_thumbnail'] as String)
          : null;

      // STATE 1: Thumbnail
      if (_showThumbnail) {
        return AspectRatio(
          aspectRatio: 16 / 9,
          child: GestureDetector(
            onTap: () => _onThumbnailTap(streamUrl),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: thumbUrl != null && thumbUrl.isNotEmpty
                      ? Image.network(
                          thumbUrl,
                          headers: widget.mediaHeaders,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              Container(color: Colors.black87),
                        )
                      : Container(color: Colors.black87),
                ),
                Positioned.fill(
                  child: Container(color: Colors.black.withOpacity(0.2)),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 38,
                  ),
                ),
                // Duration badge
                if (widget.post['video_duration'] != null)
                  Positioned(
                    bottom: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _fmt(widget.toInt(widget.post['video_duration'])),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                // Video badge
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Video',
                          style: TextStyle(fontSize: 11, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      // STATE 2: Loading
      if (!_isVideoInitialized || _videoController == null) {
        return AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: thumbUrl != null && thumbUrl.isNotEmpty
                    ? Image.network(
                        thumbUrl,
                        headers: widget.mediaHeaders,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Container(color: Colors.black87),
                      )
                    : Container(color: Colors.black87),
              ),
              Positioned.fill(
                child: Container(color: Colors.black.withOpacity(0.35)),
              ),
              CircularProgressIndicator(
                color: AppColors.primaryGreen,
                strokeWidth: 3,
              ),
            ],
          ),
        );
      }

      // STATE 3: Playing
      return AspectRatio(
        aspectRatio: _videoController!.value.aspectRatio,
        child: GestureDetector(
          onTap: _togglePlayPause,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(_videoController!),
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: 1.0,
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.25),
                      shape: BoxShape.circle,
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 8,
                right: 8,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _toggleMute,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: VideoProgressIndicator(
                  _videoController!,
                  allowScrubbing: false,
                  colors: VideoProgressColors(
                    playedColor: AppColors.primaryGreen,
                    bufferedColor: Colors.white38,
                    backgroundColor: Colors.white12,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Image
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: Image.network(
        url,
        headers: widget.mediaHeaders,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: Colors.grey.shade100,
          child: Icon(
            Icons.broken_image_outlined,
            color: Colors.grey.shade400,
            size: 40,
          ),
        ),
      ),
    );
  }
}

// ─── Inline Video Player ──────────────────────────────────────────────────────

class _PostAction extends StatelessWidget {
  const _PostAction({
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: selected
              ? AppColors.primaryGreen
              : const Color(0xFF465649),
          backgroundColor: selected ? const Color(0xFFE9F0E5) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(48, 44),
          iconSize: 18,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon),
            const SizedBox(width: 5),
            Flexible(child: SmartReTranslator(text: label)),
          ],
        ),
      ),
    );
  }
}

class CommunityInlineVideo extends StatefulWidget {
  final String videoUrl;
  final String? thumbnailUrl;
  final int duration;
  final Map<String, String> mediaHeaders;
  const CommunityInlineVideo({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    this.duration = 0,
    this.mediaHeaders = const {},
  });

  @override
  State<CommunityInlineVideo> createState() => _CommunityInlineVideoState();
}

class _CommunityInlineVideoState extends State<CommunityInlineVideo> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _isPlaying = false;
  bool _showControls = true;
  bool _isLoading = false;

  String _fmt(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  Future<void> _initAndPlay() async {
    if (_initialized) {
      _togglePlay();
      return;
    }
    if (_isLoading) return;
    setState(() => _isLoading = true);
    VideoPlayerController? initializing;
    try {
      final c = initializing = VideoPlayerController.networkUrl(
        Uri.parse(widget.videoUrl),
        httpHeaders: widget.mediaHeaders,
      );
      await c.initialize();
      if (!mounted) {
        c.dispose();
        return;
      }
      setState(() {
        _controller = c;
        _initialized = true;
        _isLoading = false;
      });
      await c.play();
      if (!mounted) return;
      setState(() => _isPlaying = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _isPlaying) setState(() => _showControls = false);
      });
    } catch (_) {
      if (initializing != _controller) await initializing?.dispose();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _togglePlay() {
    if (_controller == null) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
      setState(() {
        _isPlaying = false;
        _showControls = true;
      });
    } else {
      _controller!.play();
      setState(() {
        _isPlaying = true;
        _showControls = true;
      });
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _isPlaying) setState(() => _showControls = false);
      });
    }
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls && _isPlaying) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _isPlaying) setState(() => _showControls = false);
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasThumbnail =
        widget.thumbnailUrl != null && widget.thumbnailUrl!.isNotEmpty;
    return GestureDetector(
      onTap: _initialized ? _toggleControls : _initAndPlay,
      child: AspectRatio(
        aspectRatio: _initialized && _controller != null
            ? _controller!.value.aspectRatio
            : 16 / 9,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_initialized && _controller != null)
              VideoPlayer(_controller!)
            else if (hasThumbnail)
              Image.network(
                widget.thumbnailUrl!,
                headers: widget.mediaHeaders,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(color: Colors.black87),
              )
            else
              Container(color: Colors.black87),
            if (_isLoading)
              Container(
                color: Colors.black45,
                child: Center(
                  child: CircularProgressIndicator(
                    color: AppColors.primaryGreen,
                    strokeWidth: 2.5,
                  ),
                ),
              ),
            if (!_isLoading && (!_initialized || _showControls))
              AnimatedOpacity(
                opacity: _showControls ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 250),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.25),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.55),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 38,
                      ),
                    ),
                  ),
                ),
              ),
            if (_initialized && _controller != null)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: VideoProgressIndicator(
                  _controller!,
                  allowScrubbing: true,
                  colors: VideoProgressColors(
                    playedColor: AppColors.primaryGreen,
                    bufferedColor: Colors.white38,
                    backgroundColor: Colors.white12,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                ),
              ),
            if (widget.duration > 0 && !_initialized)
              Positioned(
                bottom: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.65),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _fmt(widget.duration),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (_initialized && _showControls)
              Positioned(
                top: 10,
                right: 10,
                child: GestureDetector(
                  onTap: () {
                    final muted = _controller!.value.volume == 0;
                    _controller!.setVolume(muted ? 1.0 : 0.0);
                    setState(() {});
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _controller!.value.volume == 0
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── My Post Detail Sheet ─────────────────────────────────────────────────────
