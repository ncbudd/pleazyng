import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_foreign_focus.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';
import 'ng_detail_actions.dart';
import 'ng_detail_backdrop.dart';
import 'ng_detail_parts.dart';
import 'ng_detail_route.dart';
import 'ng_detail_title.dart';
import 'ng_movie_page.dart';
import 'ng_synopsis.dart';

/// Explore, Search and related titles share the library's canvas, desktop Back
/// affordance and the actual movie/show pages as soon as a server is known.
Widget? ngCatalogDetail(
  BuildContext context,
  TvCatalogDetailRequest request, {
  NgDetailSource? source,
  NgDetailActions actions = const AppDetailActions(),
}) => ngDetailFrame(_NgCatalogDetailPage(request: request, source: source, actions: actions));

class _NgCatalogDetailPage extends StatefulWidget {
  const _NgCatalogDetailPage({required this.request, this.source, required this.actions});
  final NgDetailSource? source;
  final NgDetailActions actions;
  final TvCatalogDetailRequest request;

  @override
  State<_NgCatalogDetailPage> createState() => _NgCatalogDetailPageState();
}

class _NgCatalogDetailPageState extends State<_NgCatalogDetailPage> {
  final Set<String> _gone = {};
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.request;
    final matches = req.matches.where((item) => !_gone.contains(item.globalKey)).toList();
    if (matches.isNotEmpty) {
      final primary = matches.first;
      return NgDetailPage(
        key: ValueKey(primary.globalKey),
        item: primary,
        source: widget.source,
        actions: widget.actions,
        matchedCopies: matches,
        initialSeasonIndex: req.initialSeasonIndex,
        // A cached hit may have been deleted. Try the next real copy in place.
        onUnavailable: () {
          if (req.onUnavailable case final remove?) {
            remove(primary);
          } else {
            setState(() => _gone.add(primary.globalKey));
          }
        },
        catalogAction: req.onExplore == null
            ? null
            : NgPill(
                key: const ValueKey('catalog-provider'),
                label: t.navigation.explore,
                icon: 'compass',
                detail: req.availability,
                detailMaxWidth: 200,
                height: NgMovieLayout.mainRow,
                underlay: ngDetailUnderlay,
                onPressed: req.onExplore,
              ),
      );
    }
    return _provider(context, req);
  }

  /// A provider-only title has no server metadata or playable media index.
  /// Keep the movie composition but offer only real provider actions.
  Widget _provider(BuildContext context, TvCatalogDetailRequest req) {
    final tokens = NgTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    final titleStyle = NgKit.text(34, 38, tokens.textPrimary, weight: FontWeight.w700);
    final title = Text(
      ngTitleLines(req.title, titleStyle, NgMovieLayout.titleWidth),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final art = req.artwork;
    final status = req.availability ?? (_gone.isEmpty ? null : t.explore.notInLibrary);
    return Scaffold(
      backgroundColor: tokens.base,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null) NgDetailBackdrop(item: art, size: size),
          SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(NgMovieLayout.left, 0, NgMovieLayout.right, 60),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: NgMovieLayout.titleWidth,
                  height: NgMovieLayout.logoBottom,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: art == null
                        ? title
                        : NgDetailTitle(item: art, ready: true, text: title, box: NgMovieLayout.logoBox),
                  ),
                ),
                const SizedBox(height: NgMovieLayout.metaTop - NgMovieLayout.logoBottom),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final fact in [
                      if (req.metaLine.isNotEmpty) req.metaLine,
                      if (req.genres.isNotEmpty) req.genres.take(3).join(' · '),
                      if (req.ratingBadge != null) '★ ${req.ratingBadge}',
                    ])
                      Text(fact, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
                  ],
                ),
                if (req.overview?.trim() case final overview? when overview.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: NgMovieLayout.synopsisWidth,
                    child: NgSynopsis(
                      text: overview,
                      width: NgMovieLayout.synopsisWidth,
                      style: NgKit.text(12.5, 18, tokens.textBody),
                    ),
                  ),
                ],
                if (status != null) ...[
                  const SizedBox(height: NgMovieLayout.lastLineGap),
                  Text(status, style: NgKit.text(13, 18, tokens.textSecondary)),
                ],
                const SizedBox(height: 14),
                // Coming back up to the buttons brings the title back: nothing above them takes focus, so the page
                // would otherwise stay scrolled with its top cut off.
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (has) {
                    if (has && _scroll.hasClients && _scroll.offset > 0) {
                      unawaited(
                        _scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic),
                      );
                    }
                  },
                  child: Wrap(
                    spacing: ngDetailPillGap,
                    runSpacing: 10,
                    children: [
                      for (final (i, copy) in req.libraryCopies.indexed)
                        NgPill(
                          key: ValueKey('catalog-copy-$i'),
                          label: t.ng.inLibrary(title: copy.title),
                          detail: copy.subtitle.isEmpty ? null : copy.subtitle,
                          detailMaxWidth: 180,
                          icon: 'play',
                          underlay: ngDetailUnderlay,
                          height: NgMovieLayout.mainRow,
                          autofocus: i == 0,
                          onPressed: copy.onOpen,
                        ),
                      for (final (i, action) in req.actions.indexed)
                        NgPill(
                          key: ValueKey(action.id),
                          label: action.label,
                          icon: action.glyph,
                          underlay: ngDetailUnderlay,
                          height: NgMovieLayout.mainRow,
                          autofocus: i == 0 && req.libraryCopies.isEmpty,
                          onPressed: action.onPressed,
                        ),
                    ],
                  ),
                ),
                if (req.cast.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  NgRowTitle(req.castTitle ?? t.explore.cast),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 114,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: req.cast.length,
                      separatorBuilder: (_, _) => const SizedBox(width: NgPersonTile.pitch - NgPersonTile.textWidth),
                      itemBuilder: (_, i) {
                        final person = req.cast[i];
                        return NgPersonTile(
                          person: NgPerson(id: null, name: person.name, role: person.role, thumbPath: person.photoUrl),
                          serverId: null,
                          onPressed: person.onOpen,
                          // A provider's cast has no pages to open; the row is still walked with the remote.
                          browsable: true,
                        );
                      },
                    ),
                  ),
                ],
                if (req.related.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  NgRowTitle(t.discover.moreLikeThis),
                  SizedBox(
                    height: tokens.posterSize.height + 70,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      scrollDirection: Axis.horizontal,
                      itemCount: req.related.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, i) => NgRelatedPoster(
                        item: req.related[i],
                        index: i,
                        onOpen: () => unawaited(navigateToMediaItemDetails(context, req.related[i])),
                      ),
                    ),
                  ),
                ],
                if (req.tagline?.trim() case final tagline? when tagline.isNotEmpty)
                  Text(tagline, style: NgKit.text(13, 18, tokens.textSecondary).copyWith(fontStyle: FontStyle.italic)),
                if (req.providerSections case final sections?) ...[
                  const SizedBox(height: 16),
                  // The shared screen's own sections: give whatever takes the remote in them a focus mark that
                  // can be seen from across a room.
                  NgForeignFocusRing(child: sections),
                ] else
                  for (final (label, value) in req.facts)
                    Text('$label   $value', style: NgKit.text(13, 18, tokens.textSecondary)),
              ],
            ),
          ),
          const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
        ],
      ),
    );
  }
}
