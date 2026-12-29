import 'package:kumaanime/core/app/env.dart';
import 'package:kumaanime/ui/models/widgets/backButton.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/anilist/login.dart';
import 'package:kumaanime/core/database/commentum/commentumTokenStore.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/comment.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/settingPages/account.dart';
import 'package:commentum_client/commentum_client.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Commentsection extends StatefulWidget {
  final int mediaId;
  final int? userId;
  // final Databases database;
  const Commentsection({
    super.key,
    required this.mediaId,
    required this.userId,
    // required this.database,
  });

  @override
  State<Commentsection> createState() => _CommentsectionState();
}

class _CommentsectionState extends State<Commentsection> {
  @override
  void initState() {
    super.initState();
    commentum.init().then((_) {
      fetchComments();
    });
    // genfakeComments();
  }

  final commentum = CommentumClient(
    storage: CommentumTokenStore(),
    config: CommentumConfig(
      baseUrl: KumaAnimeEnvironment.commentumApiUrl,
      enableLogging: kDebugMode,
      verboseLogging: kDebugMode,
      appClient: "kumaanime",
    ),
    preferredProvider: CommentumProvider.anilist,
  );

  final List<CommentumResponse> paginatedComments = [];
  final List<Comment> comments = [];
  // bool reachedEnd = false;

  int? totalComments = null;

  // CommentSortOrder sortType = CommentSortOrder.newest;

  bool errored = false;

  final _textController = TextEditingController();

  String? commentContentCache;

  bool showLogin = false;

  bool loading = false;

  bool replyMode = false;

  int? activeCommentIndex;

  Future<void> fetchComments({String? cursor}) async {
    setState(() {
      loading = true;
    });

    try {
      final res = await commentum.listComments(
          mediaId: widget.mediaId.toString(),
          cursor: cursor ?? paginatedComments.lastOrNull?.nextCursor);

      // if (_nextPageCursor == null) reachedEnd = true;
      paginatedComments.add(res);
      comments.addAll(res.data);
      totalComments = res.count;
    } catch (err) {
      print("$err While fetching comments.");
    }

    setState(() {
      loading = false;
    });
  }

  void showLoginDialog() {
    setState(() {
      showLogin = true;
    });
  }

  Widget _viewerAvatar(double size) {
    final viewer = storedUserData;
    return FluentAvatar(
      userId: viewer == null ? null : SocialService.instance.uid,
      draftPhoto: true,
      avatar: viewer?.avatar ?? '',
      name: viewer?.name ?? '',
      size: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return PopScope(
      canPop: !replyMode,
      onPopInvokedWithResult: (didPop, result) {
        setState(() {
          if (replyMode) replyMode = false;
        });
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
        child: Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
            left: 24,
            right: 24,
            top: 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          replyMode ? "Replies" : "Comments",
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          "${replyMode ? comments[activeCommentIndex!].replies.length : totalComments ?? comments.length} items",
                          style: TextStyle(
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (replyMode)
                    KumaBackButton(
                      onTap: () {
                        setState(() {
                          replyMode = false;
                        });
                      },
                    ),
                ],
              ),
              Expanded(
                  child: showLogin
                      ? _loginDialog()
                      : loading
                          ? Center(
                              child: AppLoading(
                              color: palette.text,
                            ))
                          : replyMode
                              ? ListView.builder(
                                  itemCount: comments[activeCommentIndex!]
                                      .replies
                                      .length,
                                  itemBuilder: (context, index) {
                                    return CommentItem(
                                      comment: comments[activeCommentIndex!]
                                          .replies[index],
                                      client: commentum,
                                      replyMode: true,
                                      showLoginDialog: showLoginDialog,
                                    );
                                  })
                              : ListView.builder(
                                  itemCount: comments.length,
                                  itemBuilder: (context, index) {
                                    return GestureDetector(
                                        behavior: HitTestBehavior.translucent,
                                        onTap: () {
                                          // if (kDebugMode)
                                          setState(() {
                                            activeCommentIndex = index;
                                            replyMode = true;
                                          });
                                        },
                                        child: CommentItem(
                                          comment: comments[index],
                                          client: commentum,
                                          showLoginDialog: showLoginDialog,
                                        ));
                                  })),
              if (!showLogin)
                Row(
                  children: [
                    _viewerAvatar(44),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8, right: 8),
                        child: TextField(
                          controller: _textController,
                          onTapOutside: (event) {
                            FocusManager.instance.primaryFocus?.unfocus();
                          },
                          decoration: InputDecoration(
                            hintText: replyMode
                                ? "reply to @${comments[activeCommentIndex!].username}"
                                : "comment as ${storedUserData?.name ?? ''}",
                            hintStyle: TextStyle(
                                fontSize: 14, color: palette.textSub),
                            focusColor: palette.accent,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide:
                                  BorderSide(color: palette.text),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide:
                                  BorderSide(color: palette.text),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide:
                                  BorderSide(color: palette.text),
                            ),
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 8, vertical: 0),
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: _textController,
                      builder: (context, value, child) {
                        return IconButton.filled(
                          onPressed: value.text.isEmpty
                              ? null
                              : () async {
                                  // if (replyMode) return print("${comments[activeCommentIndex!].parentId}");
                                  if (!commentum.isLoggedIn) {
                                    print("Not logged in with commentum.");
                                    setState(() {
                                      showLogin = true;
                                    });
                                    return;
                                  }

                                  final content = _textController.text.trim();
                                  commentContentCache = content;
                                  _textController.clear();

                                  try {
                                    if (replyMode) {
                                      final cmt = await commentum.createReply(
                                          parentId:
                                              comments[activeCommentIndex!].id,
                                          content: content);
                                      // print("cmt: $cmt");
                                      comments[activeCommentIndex!]
                                          .replies
                                          .add(cmt);
                                    } else {
                                      final cmt = await commentum.createComment(
                                        mediaId: widget.mediaId.toString(),
                                        mediaProvider: "anilist",
                                        content: content,
                                      );
                                      comments.add(cmt);
                                    }
                                  } catch (e) {
                                    errored = true;
                                    _textController.text = content;
                                    Logs.app.log(e.toString());
                                  }

                                  setState(() {});
                                },
                          icon: Icon(Icons.send_rounded),
                          style: IconButton.styleFrom(
                              backgroundColor: palette.text,
                              foregroundColor: palette.background,
                              disabledForegroundColor: palette.background,
                              disabledBackgroundColor:
                                  palette.text.withAlpha(80)),
                        );
                      },
                    ),
                  ],
                )
            ],
          ),
        ),
      ),
    );
  }

  bool loggingIn = false;

  Widget _loginDialog() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SizedBox.shrink(),
        Center(
          child: loggingIn
              ? Text(
                  "Logging in...",
                  style: TextStyle(
                    fontSize: 18,
                  ),
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                    ),
                    Text(
                      "Login to Commentum",
                      style: TextStyle(
                        fontSize: 18,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                            onPressed: () {
                              setState(() {
                                showLogin = false;
                              });
                            },
                            child: Text("nah")),
                        ElevatedButton(
                          onPressed: () async {
                            setState(() {
                              loggingIn = true;
                            });

                            if (!(await AniListLogin().isAnilistLoggedIn())) {
                              Navigator.pop(context);
                              Navigator.of(context).push(MaterialPageRoute(
                                  builder: (ctx) => AccountSetting()));
                              AppNotification.warning("Login with anilist first!");
                            }
                            await commentum
                                .login(
                                    CommentumProvider.anilist,
                                    (await FlutterSecureStorage().read(
                                        key: SecureStorageKey
                                            .anilistToken.value))!)
                                .onError((er, st) {});

                            setState(() {
                              loggingIn = false;
                              showLogin = !commentum.isLoggedIn;
                            });
                          },
                          child: Text("Login"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTokens.accent,
                            foregroundColor: AppTokens.onAccent,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _viewerAvatar(30),
            Text(
              " @${storedUserData?.name ?? ''}",
              style: TextStyle(fontWeight: FontWeight.bold),
            )
          ],
        ),
      ],
    );
  }
}
