import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/services/community_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/views/features/community/community_post_card.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/report_content_dialog.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/shared/user_safety_actions.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

class CommunityMemberScreen extends StatefulWidget {
  const CommunityMemberScreen({
    super.key,
    required this.sourcePostId,
    required this.fullUrl,
    required this.videoStreamUrl,
    required this.onComments,
    this.loadMember = CommunityService.getMember,
    this.setFollow = CommunityService.setMemberFollow,
  });

  final int sourcePostId;
  final String Function(String?) fullUrl;
  final String Function(String?) videoStreamUrl;
  final void Function(Map<String, dynamic>, VoidCallback) onComments;
  final Future<CommunityMemberPage> Function(int, int) loadMember;
  final Future<bool> Function(int, bool) setFollow;

  @override
  State<CommunityMemberScreen> createState() => _CommunityMemberScreenState();
}

class _CommunityMemberScreenState extends State<CommunityMemberScreen> {
  static const _canvas = Color(0xFFF3F5EF);
  static const _ink = Color(0xFF183B2B);
  final _generation = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;
  final _liking = <int>{};
  CommunityMemberPage? _member;
  List<Map<String, dynamic>> _posts = [];
  Map<String, String> _mediaHeaders = const {};
  int _request = 0;
  int _page = 0;
  bool _following = false;
  bool _loading = false;
  bool _changingFollow = false;
  String? _error;

  bool get _available => mounted && _safety.isCurrent(_generation);

  @override
  void initState() {
    super.initState();
    _safety.changes.addListener(_visibilityChanged);
    _load();
  }

  @override
  void dispose() {
    _safety.changes.removeListener(_visibilityChanged);
    super.dispose();
  }

  void _visibilityChanged() {
    setState(() {
      _request++;
      _loading = false;
      _member = null;
      _posts = [];
      _mediaHeaders = const {};
    });
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (!_available || _loading) return;
    final page = more ? _page + 1 : 1;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _member = null;
        _posts = [];
        _mediaHeaders = const {};
      }
    });
    try {
      final result = await widget.loadMember(widget.sourcePostId, page);
      final headers = await CommunityService.mediaHeaders(result.posts);
      if (!_available || request != _request) return;
      final merged = <Object?, Map<String, dynamic>>{
        if (more)
          for (final post in _posts) post['id']: post,
        for (final post in result.posts) post['id']: post,
      };
      setState(() {
        _member = result;
        if (!_changingFollow) _following = result.following;
        _posts = merged.values.toList();
        if (headers.isNotEmpty) _mediaHeaders = headers;
        _page = page;
      });
    } catch (error) {
      if (!_available || request != _request) return;
      final unavailable = _memberUnavailable(error);
      setState(() {
        _error = unavailable
            ? 'This Community member is unavailable.'
            : AppFailure.from(error).message;
        if (unavailable) {
          _member = null;
          _posts = [];
          _mediaHeaders = const {};
        }
      });
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  bool _memberUnavailable(Object error) =>
      error is DioException && error.response?.statusCode == 404;

  Future<void> _changeFollow() async {
    final member = _member;
    if (!_available ||
        _loading ||
        _changingFollow ||
        member == null ||
        member.isSelf ||
        !member.followingAvailable) {
      return;
    }
    setState(() => _changingFollow = true);
    try {
      final following = await widget.setFollow(
        widget.sourcePostId,
        !_following,
      );
      if (_available && (_member == null || _member?.userId == member.userId)) {
        setState(() => _following = following);
      }
    } catch (error) {
      if (!_available) return;
      if (_memberUnavailable(error)) {
        await _load();
      } else {
        _notice('Could not update follow status. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _changingFollow = false);
    }
  }

  Future<void> _block(CommunityMemberPage member) async {
    if (!_available || member.isSelf) return;
    final blocked = await updateBlock(
      context,
      member.userId,
      blocked: true,
      sourceType: 'community_post',
      sourceId: widget.sourcePostId.toString(),
    );
    if (mounted && blocked && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  int _number(Object? value) => int.tryParse(value.toString()) ?? 0;

  Future<void> _like(Map<String, dynamic> post) async {
    final id = _number(post['id']);
    if (!_available || id <= 0 || !_liking.add(id)) return;
    try {
      final result = await CommunityService.toggleLike(id);
      if (!_available || !_posts.contains(post)) return;
      final liked = result['liked'];
      if (liked is! bool || liked == (post['is_liked_by_me'] == true)) return;
      setState(() {
        post['is_liked_by_me'] = liked;
        post['likes_count'] = (_number(post['likes_count']) + (liked ? 1 : -1))
            .clamp(0, 2147483647);
      });
    } catch (_) {
      if (_available) _notice('Could not update like. Please try again.');
    } finally {
      _liking.remove(id);
    }
  }

  void _notice(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: SmartReTranslator(text: message)));

  @override
  Widget build(BuildContext context) {
    final member = _member;
    return Scaffold(
      backgroundColor: _canvas,
      appBar: AppBar(
        backgroundColor: _canvas,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        title: const SmartReTranslator(
          text: 'Community profile',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        top: false,
        child: !_available
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to view Community.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        if (member != null)
                          SliverToBoxAdapter(
                            child: _memberHeader(context, member),
                          ),
                        if (_error case final message?)
                          SliverToBoxAdapter(
                            child: LoadErrorNotice(
                              message: message,
                              onRetry: () => _load(more: member != null),
                            ),
                          ),
                        if (_loading)
                          const SliverToBoxAdapter(
                            child: LinearProgressIndicator(
                              semanticsLabel: 'Loading member posts',
                            ),
                          ),
                        if (member != null &&
                            _posts.isEmpty &&
                            !_loading &&
                            _error == null)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: SmartReTranslator(
                                text: 'No visible posts yet.',
                              ),
                            ),
                          ),
                        SliverList.builder(
                          itemCount: _posts.length,
                          itemBuilder: (_, index) {
                            final post = _posts[index];
                            return CommunityPostCard(
                              key: ValueKey(post['id']),
                              post: post,
                              fullUrl: widget.fullUrl,
                              videoStreamUrl: widget.videoStreamUrl,
                              mediaHeaders: _mediaHeaders,
                              toInt: _number,
                              onLike: () => _like(post),
                              onComment: () => widget.onComments(post, () {
                                if (_available && _posts.contains(post)) {
                                  setState(
                                    () => post['comments_count'] =
                                        _number(post['comments_count']) + 1,
                                  );
                                }
                              }),
                              onReport: () => showReportContentDialog(
                                context,
                                contentType: 'community_post',
                                contentId: post['id'].toString(),
                              ),
                            );
                          },
                        ),
                        if (member?.hasMore == true &&
                            !_loading &&
                            _error == null)
                          SliverToBoxAdapter(
                            child: Center(
                              child: TextButton(
                                onPressed: () => _load(more: true),
                                child: const SmartReTranslator(
                                  text: 'Load more posts',
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _memberHeader(BuildContext context, CommunityMemberPage member) {
    final theme = Theme.of(context).textTheme;
    final photo = member.photoUrl?.trim();
    final category = member.category?.trim();
    final initial = member.name.trim().characters.firstOrNull?.toUpperCase();
    final avatarFallback = Center(
      child: initial == null
          ? const Icon(Icons.person_outline_rounded, color: _ink)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                initial,
                style: theme.titleLarge?.copyWith(
                  color: _ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFDCE4D8)),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 4, 12),
              child: Row(
                spacing: 10,
                children: [
                  ExcludeSemantics(
                    child: ClipOval(
                      child: SizedBox.square(
                        dimension: 54,
                        child: ColoredBox(
                          color: const Color(0xFFE9F0E5),
                          child:
                              photo == null ||
                                  photo.isEmpty ||
                                  photo == 'no-image'
                              ? avatarFallback
                              : Image.network(
                                  widget.fullUrl(photo),
                                  fit: BoxFit.cover,
                                  cacheWidth:
                                      (54 *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil(),
                                  errorBuilder: (_, _, _) => avatarFallback,
                                ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            member.name,
                            style: theme.titleLarge?.copyWith(
                              color: _ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (category != null && category.isNotEmpty)
                          SmartReTranslator(
                            text: category,
                            style: theme.bodyMedium?.copyWith(
                              color: const Color(0xFF465649),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!member.isSelf)
                    PopupMenuTheme(
                      data: const PopupMenuThemeData(
                        color: Colors.white,
                        surfaceTintColor: Colors.transparent,
                      ),
                      child: UserSafetyActions(
                        userId: member.userId,
                        sourceType: 'community_post',
                        sourceId: widget.sourcePostId.toString(),
                        tooltip: 'Community profile options',
                        onBlock: () => _block(member),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!member.isSelf)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: member.followingAvailable
                  ? FilledButton(
                      onPressed: _loading || _changingFollow
                          ? null
                          : _changeFollow,
                      child: SmartReTranslator(
                        text: _following ? 'Unfollow' : 'Follow',
                      ),
                    )
                  : const Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(2, 4, 2, 4),
                      child: SmartReTranslator(
                        text: 'Following is temporarily unavailable.',
                        style: TextStyle(color: Color(0xFF465649)),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}
