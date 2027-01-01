import 'dart:math' as math;

import 'package:icanbefitter/core/router/tab_reset.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart' show kAppBodyMaxWidth;

/// How wide a message in the coach chat may be, whoever sends it.
double coachBubbleMaxWidth(BuildContext context) =>
    math.min(MediaQuery.sizeOf(context).width, kAppBodyMaxWidth) * 0.86;

/// The colour marks of a message: **gold**, !!amber!!, ++green++.
final RegExp _colourMarks = RegExp(r'\*\*(.*?)\*\*|!!(.*?)!!|\+\+(.*?)\+\+');

/// [text] as it reads, without its colour marks.
String coachPlainText(String text) => text.replaceAllMapped(
    _colourMarks, (m) => m[1] ?? m[2] ?? m[3] ?? '');

/// Wardroom chat bubble.
///
/// Corners 6, and 2 at the top on the sender's side. The coach speaks on
/// [AppColors.cardTop]; the user on darkened Campaign Gold ([userFill]) with
/// the same parchment ink. Error bubbles swap to the warm [AppColors.bad]
/// family with a matching subtle tint. The time stands in the lower right.
///
/// Body copy stays DM Sans (paragraph family). Timestamps switch to JB Mono
/// (Wardroom uppercase cadence). Rich-text markers map to semantic Wardroom
/// tokens: **accent gold**, !!warn amber!!, ++ok olive++.
class ChatBubble extends StatelessWidget {
  final String text;
  final bool isUser;
  final bool isLoading;
  final bool isError;
  final String? timestamp;

  /// Optional list items to render as a bullet list below the main text.
  final List<String>? bulletItems;

  /// Optional sub-text shown below the message in secondary color.
  final String? subText;

  /// URL of an attached photo (Supabase Storage).
  final String? mediaUrl;

  /// Media type (e.g. 'image').
  final String? mediaType;

  /// Bug #19 — When non-null AND [isError] is true, render a Retry button
  /// inside the error bubble. Tap re-sends the original user message.
  final VoidCallback? onRetry;

  /// Bug 2026-05-16 photo-analysis-500 — when true, the bubble renders an
  /// explicit "Photo failed to upload" failure state instead of the broken-
  /// image icon that `CachedNetworkImage.errorWidget` shows by default.
  /// Set by the provider when the photo upload itself failed OR when
  /// `ai-media-proxy` returned an error tagged `error_type='storage'`
  /// (image upload incomplete).
  ///
  /// When this is true the bubble also renders an [onMediaRetry] tap target
  /// (if provided) so the user can re-trigger the upload without typing
  /// the message again.
  final bool mediaFailed;

  /// Bug 2026-05-16 — invoked when the user taps the "Photo failed to
  /// upload — Retry" affordance. Null when no retry path is wired (e.g.
  /// the file picker has already been disposed). The widget gracefully
  /// degrades to a non-tappable failure state when null.
  final VoidCallback? onMediaRetry;

  /// Unit 8 (coach-media-consent, OI-25) — true once the AI has finished
  /// analysing this bubble's attached photo. The save-consent chip only
  /// ever appears after analysis completes (founder's migration-070
  /// design note: "After AI analysis returns, app prompts").
  final bool mediaAnalysisComplete;

  /// Unit 8 — the user's prior save/decline decision for this photo, or
  /// null if undecided. Non-null suppresses the consent chip (replaced by
  /// a small "Saved" badge when `'saved'`; nothing when `'declined'`).
  final String? mediaSaveState;

  /// Unit 8 — invoked when the user taps "Save" on the consent chip. Null
  /// when no save path is wired (e.g. no coachKey to write the decision
  /// against) — the chip does not render without it.
  final VoidCallback? onSaveMedia;

  /// Unit 8 — invoked when the user taps "No thanks" on the consent chip.
  final VoidCallback? onDeclineMedia;

  /// Round-2 review (2026-07-30) — true while a save is in flight for this
  /// bubble's photo (the network round-trip copying the Storage object).
  /// Swaps the bookmark icon for a spinner and disables both tap targets,
  /// so a slow connection reads as "working," not as "nothing happened" —
  /// closing the repo's own documented save-confirmation pitfall (every
  /// save action needs a visible signal; see
  /// `lib/features/ai_coach/CLAUDE.md` common-pitfalls) and, as a side
  /// effect, making a decline tap physically unreachable during the window
  /// the handler-level `_savingCoachMediaKeys` guard also covers.
  final bool isSavingMedia;

  /// The user's mark on this answer: a thumb beside the time. Null: none.
  final bool? helpful;

  const ChatBubble({
    super.key,
    required this.text,
    required this.isUser,
    this.isLoading = false,
    this.isError = false,
    this.timestamp,
    this.bulletItems,
    this.subText,
    this.mediaUrl,
    this.mediaType,
    this.onRetry,
    this.mediaFailed = false,
    this.onMediaRetry,
    this.mediaAnalysisComplete = false,
    this.mediaSaveState,
    this.onSaveMedia,
    this.onDeclineMedia,
    this.isSavingMedia = false,
    this.helpful,
  });

  @override
  Widget build(BuildContext context) {
    // Sharp Wardroom corners — 6 px on body, 2 px on the tail side.
    const soft = Radius.circular(6);
    const tail = Radius.circular(2);

    final Color bg;
    final Color borderColor;
    if (isUser) {
      bg = userFill;
      borderColor = AppColors.accent.withValues(alpha: 0.28);
    } else if (isError) {
      // Opaque: the picture behind it has bright water.
      bg = Color.alphaBlend(
          AppColors.bad.withValues(alpha: 0.12), AppColors.bg);
      borderColor = AppColors.bad.withValues(alpha: 0.35);
    } else {
      bg = AppColors.cardTop;
      borderColor = AppColors.line2;
    }

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: coachBubbleMaxWidth(context),
        ),
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: isUser
              ? const BorderRadius.only(
                  topLeft: soft,
                  topRight: tail,
                  bottomLeft: soft,
                  bottomRight: soft,
                )
              : const BorderRadius.only(
                  topLeft: tail,
                  topRight: soft,
                  bottomLeft: soft,
                  bottomRight: soft,
                ),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: isLoading ? _buildWaiting() : _buildContent(),
      ),
    );
  }

  /// The user's own fill: Campaign Gold, darkened so a long chat stays calm
  /// and the words on it are the same parchment as everywhere.
  static final Color userFill = Color.alphaBlend(
      AppColors.accent.withValues(alpha: 0.34), AppColors.bg);

  /// The ink of everything that stands on [userFill] or on the coach's fill:
  /// one place, so no part of a bubble is left black on dark.
  static const Color _ink = AppColors.textPrimary;
  static const Color _dimInk = AppColors.textDim;

  /// While the coach works the compass in the header turns; the bubble says it
  /// in words, for a screen reader too.
  Widget _buildWaiting() => Semantics(
        liveRegion: true,
        child: Text(
          'Plotting a course…',
          style: AppTypography.body.copyWith(color: _dimInk),
        ),
      );

  Widget _buildContent() {
    // Bug 2026-05-16 photo-analysis-500 — explicit failure state:
    // mediaFailed=true OR mediaUrl is null/empty while mediaType indicates
    // a photo message → render "Photo failed to upload" with optional
    // Retry button. Pre-fix the only failure surface was
    // CachedNetworkImage's broken-image icon, which gave no actionable
    // context. The user reported "the image he sent is NOT visible in
    // the chat — only the 'Analyse this photo' caption shows over a blank
    // black square."
    final bool isPhotoMessage =
        (mediaType ?? '').toLowerCase().startsWith('image') ||
            (mediaType ?? '').isNotEmpty;
    final bool hasMediaUrl = mediaUrl != null && mediaUrl!.isNotEmpty;
    final bool showFailedSlot =
        mediaFailed || (isPhotoMessage && !hasMediaUrl);

    final bool hasMore = (bulletItems?.isNotEmpty ?? false) ||
        subText != null ||
        helpful != null ||
        (isError && onRetry != null);
    final bool timeBesideText = timestamp != null && !hasMore && text.isNotEmpty;
    // As wide as its widest line, so the time can stand at the right of it.
    final bool hugs = hasMore && !showFailedSlot && !hasMediaUrl;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Image thumbnail (if media attached)
        if (showFailedSlot) ...[
          _buildPhotoFailedTile(),
          if (text.isNotEmpty) const SizedBox(height: 6),
        ] else if (hasMediaUrl) ...[
          Builder(builder: (ctx) => GestureDetector(
            onTap: () => _openFullScreenImage(ctx, mediaUrl!),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sharp),
              child: CachedNetworkImage(
                imageUrl: mediaUrl!,
                width: 120,
                height: 120,
                fit: BoxFit.cover,
                placeholder: (context, url) => Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: AppColors.input,
                    borderRadius: BorderRadius.circular(AppRadius.sharp),
                  ),
                  child: const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ),
                // Bug 2026-05-16 — when CachedNetworkImage itself can't
                // load the URL (CDN propagation, ACL drift), surface the
                // same "Photo failed to upload" tile as the no-URL case.
                // Keeps a single failure mode visible to the user.
                errorWidget: (context, url, error) => _buildPhotoFailedTile(),
              ),
            ),
          )),
          if (text.isNotEmpty) const SizedBox(height: 6),
        ],

        // Unit 8 (coach-media-consent, OI-25) — save-for-later consent chip.
        // Only on the user's OWN photo bubble, once analysis has completed
        // and no decision has been made yet. Visual language mirrors the
        // Retry chip below (same padding/border/icon-size conventions).
        if (isUser &&
            hasMediaUrl &&
            !showFailedSlot &&
            mediaAnalysisComplete &&
            mediaSaveState == null &&
            onSaveMedia != null) ...[
          const SizedBox(height: 8),
          _buildMediaConsentChip(),
        ] else if (isUser && hasMediaUrl && mediaSaveState == 'saved') ...[
          const SizedBox(height: 8),
          _buildMediaSavedBadge(),
        ],

        // Main message text
        if (text.isNotEmpty)
          timeBesideText
              ? _TextWithTime(
                  span: _richSpan(text), time: timestamp!, timeStyle: _timeStyle)
              : Text.rich(_richSpan(text)),

        // Bullet list
        if (bulletItems != null && bulletItems!.isNotEmpty) ...[
          const SizedBox(height: 6),
          ...bulletItems!.map((item) => Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '\u2022 ',
                      style: AppTypography.bodySm.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: isUser ? _ink : AppColors.accent, height: 1.5),
                    ),
                    Expanded(child: Text.rich(_richSpan(item, height: 1.5))),
                  ],
                ),
              )),
        ],

        // Sub text (e.g. "Shall I update today's session?")
        if (subText != null) ...[
          const SizedBox(height: 8),
          Text(
            subText!,
            style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w400, fontStyle: FontStyle.italic, color: _dimInk),
          ),
        ],

        // Bug #19 — Retry button on failed AI bubbles. Re-sends the original
        // user message; the provider reuses the same coachBox row so history
        // doesn't duplicate.
        if (isError && onRetry != null) ...[
          const SizedBox(height: 2),
          _TapTarget(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(AppRadius.sharp),
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.55),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.refresh_rounded,
                    size: 13,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'RETRY',
                    style: AppTypography.monoXs.copyWith(
                      color: AppColors.accent,
                      letterSpacing: 2.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        // The time, when it does not stand beside the last line.
        if (timestamp != null && !timeBesideText) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            widthFactor: hugs ? null : 1,
            child: helpful == null
                ? Text(timestamp!, style: _timeStyle)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        helpful! ? Icons.thumb_up : Icons.thumb_down,
                        size: 14,
                        color: _dimInk,
                        semanticLabel: helpful!
                            ? 'Marked helpful'
                            : 'Marked not helpful',
                      ),
                      const SizedBox(width: 6),
                      Flexible(child: Text(timestamp!, style: _timeStyle)),
                    ],
                  ),
          ),
        ],
      ],
    );
    return hugs ? IntrinsicWidth(child: column) : column;
  }

  static final TextStyle _timeStyle = AppTypography.mono.copyWith(
      letterSpacing: 0, fontWeight: FontWeight.w500, color: _dimInk);

  /// Parses simple markup for highlighted text:
  ///   **text** → gold highlight
  ///   !!text!! → orange warning
  ///   ++text++ → green positive
  TextSpan _richSpan(String content, {double height = 1.42}) {
    final defaultStyle =
        AppTypography.body.copyWith(fontSize: 15, color: _ink, height: height);

    final spans = <TextSpan>[];
    int lastEnd = 0;

    for (final match in _colourMarks.allMatches(content)) {
      // Text before the match
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: content.substring(lastEnd, match.start),
          style: defaultStyle,
        ));
      }

      if (match.group(1) != null) {
        // **accent** — Campaign Gold emphasis.
        spans.add(TextSpan(
          text: match.group(1),
          style: defaultStyle.copyWith(
            color: isUser ? _ink : AppColors.accent,
            fontWeight: FontWeight.w700,
          ),
        ));
      } else if (match.group(2) != null) {
        // !!warn!! — amber warning.
        spans.add(TextSpan(
          text: match.group(2),
          style: defaultStyle.copyWith(
            color: isUser ? _ink : AppColors.warn,
            fontWeight: FontWeight.w700,
          ),
        ));
      } else if (match.group(3) != null) {
        // ++ok++ — olive success.
        spans.add(TextSpan(
          text: match.group(3),
          style: defaultStyle.copyWith(
            color: isUser ? _ink : AppColors.ok,
            fontWeight: FontWeight.w700,
          ),
        ));
      }

      lastEnd = match.end;
    }

    // Remaining text
    if (lastEnd < content.length) {
      spans.add(TextSpan(
        text: content.substring(lastEnd),
        style: defaultStyle,
      ));
    }

    return TextSpan(children: spans);
  }

  /// Bug 2026-05-16 photo-analysis-500 — replaces the broken-image icon
  /// with a 120×120 tile that explicitly says "Photo failed to upload"
  /// and exposes an optional Retry tap target. Wired from two sites:
  ///   (a) `_buildContent` when `mediaFailed=true` OR mediaUrl missing on
  ///       a photo-message.
  ///   (b) `CachedNetworkImage.errorWidget` — same failure mode for CDN /
  ///       ACL drift cases where the URL is set but doesn't resolve.
  Widget _buildPhotoFailedTile() {
    final tile = Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(
        color: AppColors.input,
        borderRadius: BorderRadius.circular(AppRadius.sharp),
        border: Border.all(color: AppColors.bad.withValues(alpha: 0.4)),
      ),
      padding: const EdgeInsets.all(8),
      // The tile keeps its size; with large text its words shrink to it.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_not_supported_outlined,
              color: AppColors.bad.withValues(alpha: 0.85),
              size: 22,
            ),
            const SizedBox(height: 6),
            Text(
              'PHOTO FAILED',
              textAlign: TextAlign.center,
              style: AppTypography.monoXs.copyWith(
                fontSize: 9,
                letterSpacing: 1.2,
                color: AppColors.bad,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Tap to retry',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(fontSize: 10, fontWeight: FontWeight.w500, color: AppColors.textMute),
            ),
          ],
        ),
      ),
    );
    if (onMediaRetry == null) return tile;
    return Semantics(
      button: true,
      child: GestureDetector(onTap: onMediaRetry, child: tile),
    );
  }

  /// Unit 8 (coach-media-consent, OI-25) — "Save this photo?" consent chip.
  /// Only ever rendered on a USER bubble. Two tap targets: Save (framed) and
  /// No thanks (words only: declining is the quieter action).
  Widget _buildMediaConsentChip() {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _TapTarget(
          onTap: isSavingMedia ? null : onSaveMedia,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: isSavingMedia ? 0.08 : 0.2),
              borderRadius: BorderRadius.circular(AppRadius.sharp),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: isSavingMedia ? 0.3 : 0.6),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSavingMedia)
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: _dimInk,
                    ),
                  )
                else
                  const Icon(
                    Icons.bookmark_add_outlined,
                    size: 13,
                    color: _ink,
                  ),
                const SizedBox(width: 6),
                Text(
                  isSavingMedia ? 'SAVING…' : 'SAVE PHOTO',
                  style: AppTypography.monoXs.copyWith(
                    color: isSavingMedia ? _dimInk : _ink,
                    letterSpacing: 2.0,
                  ),
                ),
              ],
            ),
          ),
        ),
        _TapTarget(
          onTap: isSavingMedia ? null : onDeclineMedia,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Text(
              'NO THANKS',
              style: AppTypography.monoXs.copyWith(
                color: _dimInk.withValues(alpha: isSavingMedia ? 0.5 : 1),
                letterSpacing: 2.0,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Unit 8 — small non-interactive confirmation once a photo has been
  /// saved to coach-media, so the user has feedback the decision stuck
  /// (mirrors the save-confirmation-signal pattern from the AI breakdown
  /// card — every save action needs a visible confirmation, per
  /// `lib/features/ai_coach/CLAUDE.md`'s common-pitfalls table).
  Widget _buildMediaSavedBadge() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 13,
          color: _dimInk,
        ),
        const SizedBox(width: 5),
        Text(
          'SAVED FOR LATER',
          style: AppTypography.monoXs.copyWith(
            color: _dimInk,
            letterSpacing: 1.4,
          ),
        ),
      ],
    );
  }

  /// Opens a full-screen image viewer for the attached photo.
  void _openFullScreenImage(BuildContext context, String imageUrl) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ViewOnlyRoute(child: _FullScreenImageViewer(imageUrl: imageUrl)),
      ),
    );
  }
}

/// A small drawn button with room for a finger round it, told as a button to a
/// screen reader.
class _TapTarget extends StatelessWidget {
  const _TapTarget({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      );
}

/// The words with the time at the lower right: beside the last line when there
/// is room, else on a line of its own.
class _TextWithTime extends StatelessWidget {
  const _TextWithTime({
    required this.span,
    required this.time,
    required this.timeStyle,
  });

  final TextSpan span;
  final String time;
  final TextStyle timeStyle;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    TextPainter measure(TextSpan s, double width) =>
        TextPainter(text: s, textScaler: scaler, textDirection: direction)
          ..layout(maxWidth: width);
    return LayoutBuilder(
      builder: (context, box) {
        // Measured exactly as `Text` lays it out.
        final words =
            measure(TextSpan(style: base, children: [span]), box.maxWidth);
        final clock = measure(
            TextSpan(text: time, style: base.merge(timeStyle)), box.maxWidth);
        final lines = words.computeLineMetrics();
        final longest = lines.fold(0.0, (w, l) => math.max(w, l.width));
        final last = lines.isEmpty ? 0.0 : lines.last.width;
        final needed = last + _gap + clock.width;
        final beside = needed <= box.maxWidth;
        final width =
            math.min(box.maxWidth, math.max(longest, beside ? needed : clock.width).ceilToDouble() + 1);
        final under = beside ? 0.0 : clock.height + 2;
        words.dispose();
        clock.dispose();
        return SizedBox(
          width: width,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: under),
                child: Text.rich(span),
              ),
              Positioned(
                  right: 0, bottom: 0, child: Text(time, style: timeStyle)),
            ],
          ),
        );
      },
    );
  }
}

/// Full-screen image viewer with dark background and close button.
class _FullScreenImageViewer extends StatelessWidget {
  final String imageUrl;

  const _FullScreenImageViewer({required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: CachedNetworkImage(
            imageUrl: imageUrl,
            fit: BoxFit.contain,
            placeholder: (context, url) => const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
            errorWidget: (context, url, error) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  color: AppColors.textSecondary,
                  size: 48,
                ),
                const SizedBox(height: 12),
                Text(
                  'Failed to load image',
                  style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
