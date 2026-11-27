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

  const CommunityPostCard({
    super.key,
    required this.post,
    required this.fullUrl,
    required this.videoStreamUrl,
    required this.toInt,
    required this.onLike,
    required this.onComment,
    required this.onReport,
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
    final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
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
      if (mounted) setState(() => _initStarted = false);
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
    final hasMedia = mediaUrl != null && mediaType != 'none';
    final createdAt = DateTime.tryParse(post['created_at'] ?? '');
    final authorPic = post['author_pic'] as String?;
    final authorName = post['author_name'] as String? ?? 'Farmer';
    final authorInitial = authorName.trim().isEmpty
        ? 'F'
        : authorName.trim()[0].toUpperCase();
    final hasAvatar =
        authorPic != null && authorPic != 'no-image' && authorPic.isNotEmpty;
    final content = post['author_user_id'] == null && post['content'] == ''
        ? 'This post was deleted.'
        : post['content'] as String? ?? '';
    final likesCount = widget.toInt(post['likes_count']);
    final commentsCount = widget.toInt(post['comments_count']);
    // ✅ ADD this
    final rawCategory = post['category'] as String? ?? '';
    final catLabel =
        _kCategoryLabels[rawCategory] ??
        (post['category_label'] as String? ?? '');

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header ─────────────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Avatar
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.primaryGreen.withOpacity(0.3),
                      width: 1.5,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.primaryGreen.withOpacity(0.1),
                    child: hasAvatar
                        ? Image.network(
                            widget.fullUrl(authorPic),
                            width: 40,
                            height: 40,
                            cacheWidth:
                                (40 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Text(
                              authorInitial,
                              style: const TextStyle(
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          )
                        : Text(
                            authorInitial,
                            style: const TextStyle(
                              color: AppColors.primaryGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),

                // Name + Category on the same row
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Author name
                      Expanded(
                        child: SmartReTranslator(
                          text: authorName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      // ✅ Category badge on the right (replaces timestamp)
                      if (catLabel.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primaryGreen.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: AppColors.primaryGreen.withOpacity(0.2),
                            ),
                          ),
                          child: SmartReTranslator(
                            text: catLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (post['is_my_post'] != true &&
                    post['author_user_id'] is String)
                  UserSafetyActions(
                    userId: post['author_user_id'] as String,
                    sourceType: 'community_post',
                    sourceId: post['id'].toString(),
                  ),
              ],
            ),
          ),
          // ── Content text ABOVE media ────────────────────────────────────────────
          if (content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SmartReTranslator(
                    text: content,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: _isExpanded ? null : 3,
                    overflow: _isExpanded ? null : TextOverflow.ellipsis,
                  ),
                  if (content.length > 120 && !_isExpanded)
                    GestureDetector(
                      onTap: () => setState(() => _isExpanded = true),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'See more',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.primaryGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

          // ── Media ───────────────────────────────────────────────────────────────
          if (hasMedia)
            ClipRRect(
              borderRadius: BorderRadius.circular(0),
              child: _buildMedia(mediaUrl, mediaType),
            ),

          // ── Action Row ──────────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Row(
              children: [
                // Like
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onLike();
                  },
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: isLiked
                          ? AppColors.primaryGreen.withOpacity(0.1)
                          : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 18,
                          color: isLiked
                              ? AppColors.primaryGreen
                              : Colors.grey.shade500,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$likesCount',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isLiked
                                ? AppColors.primaryGreen
                                : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Comment
                GestureDetector(
                  onTap: widget.onComment,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.mode_comment_outlined,
                          size: 18,
                          color: Colors.grey.shade500,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$commentsCount',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: widget.onReport,
                  icon: const Icon(Icons.flag_outlined, size: 17),
                  label: const Text('Report'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.grey.shade700,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),

                const Spacer(),

                // ✅ Upload time — bottom-right of action row
                if (createdAt != null)
                  Row(
                    children: [
                      Icon(
                        Icons.access_time_rounded,
                        size: 12,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        timeago.format(createdAt),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade400,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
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

class CommunityInlineVideo extends StatefulWidget {
  final String videoUrl;
  final String? thumbnailUrl;
  final int duration;
  const CommunityInlineVideo({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    this.duration = 0,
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
