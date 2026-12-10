import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/ui_hooks.dart';
import '../debug/ng_legacy_detector.dart';
import '../home/ng_home_cards.dart';
import '../home/ng_home_screen.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';

/// The TV sign-in page (S2 parts): the warm vignette, the PleazyNG mark and name top-left, and the body
/// (the ways to sign in, the Plex link wait, or the progress state) centred inside the 5% safe area.
abstract final class NgSignInLayout {
  /// The safe area: 5% of 960 x 540.
  static const double safeX = 48;
  static const double safeY = 27;
  static const double markSize = 26;
  static const double choicesWidth = 360;
  static const double choiceHeight = 40;
  static const double choiceGap = 6;
  static const double qrSize = 196;
}

Widget buildNgTvAuthFrame(BuildContext context, Widget body) => NgSignInFrame(body: body);

Widget buildNgTvAuthChoices(BuildContext context, List<TvAuthChoice> choices, String? error) =>
    NgSignInChoices(choices: choices, error: error);

Widget buildNgPlexPinWait(BuildContext context, PlexPinWaitRequest request) => NgPlexLinkWait(request: request);

class NgSignInFrame extends StatelessWidget {
  const NgSignInFrame({super.key, required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgSurface(
      name: 'sign-in',
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox.expand(
          child: DecoratedBox(
            decoration: const BoxDecoration(gradient: NgHomeScreen.vignette),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: NgSignInLayout.safeX, vertical: NgSignInLayout.safeY),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Image.asset(
                        'assets/pleazyng.webp',
                        width: NgSignInLayout.markSize,
                        height: NgSignInLayout.markSize,
                        filterQuality: FilterQuality.medium,
                      ),
                      const SizedBox(width: 10),
                      Text('PleazyNG', style: tokens.text(18, 22, tokens.textPrimary, weight: FontWeight.w700)),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        child: DefaultTextStyle(style: tokens.body, child: body),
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
}

/// The ways to sign in, one row each; the first way (Plex) has focus first.
class NgSignInChoices extends StatelessWidget {
  const NgSignInChoices({super.key, required this.choices, this.error});

  final List<TvAuthChoice> choices;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    // Centred: the upstream flow lays its builder out in a stretched column.
    return FocusTraversalGroup(
      child: Center(
        child: SizedBox(
          width: NgSignInLayout.choicesWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < choices.length; i++) ...[
                if (i > 0) SizedBox(height: choices[i].quiet ? 14 : NgSignInLayout.choiceGap),
                NgSignInButton(
                  autofocus: choices[i].primary,
                  onPressed: choices[i].onPressed,
                  builder: (context, focused) => choices[i].quiet
                      ? Center(
                          child: Text(
                            choices[i].label,
                            style: tokens.text(
                              13,
                              18,
                              focused ? tokens.textPrimary : tokens.textTertiary,
                              weight: focused ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        )
                      : NgListRow(
                          focused: focused,
                          current: choices[i].primary,
                          label: choices[i].label,
                          height: NgSignInLayout.choiceHeight,
                          leading: choices[i].badge,
                        ),
                ),
              ],
              if (error != null && error!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(error!, textAlign: TextAlign.center, style: tokens.text(13, 18, tokens.accent)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The Plex wait: the plex.tv/link step and its big code on the left, the QR on the right, Retry and Cancel
/// under the code.
class NgPlexLinkWait extends StatelessWidget {
  const NgPlexLinkWait({super.key, required this.request});

  final PlexPinWaitRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final code = request.code.toUpperCase();
    final shortCode = code.length <= 8;
    return FocusTraversalGroup(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.ng.plexLinkStep, style: tokens.rowTitle),
                const SizedBox(height: 14),
                if (code.isNotEmpty)
                  Text(
                    code,
                    key: const ValueKey('ng-plex-link-code'),
                    maxLines: 1,
                    style: tokens
                        .text(shortCode ? 64 : 28, shortCode ? 72 : 34, tokens.textPrimary, weight: FontWeight.w700)
                        .copyWith(letterSpacing: shortCode ? 10 : 2),
                  ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    NgSignInButton(
                      autofocus: true,
                      onPressed: request.onRetry,
                      builder: (context, focused) => NgPillButton(label: t.common.retry, focused: focused),
                    ),
                    const SizedBox(width: 10),
                    NgSignInButton(
                      onPressed: request.onCancel,
                      builder: (context, focused) => NgPillButton(label: t.common.cancel, focused: focused),
                    ),
                  ],
                ),
                if (request.error != null && request.error!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(request.error!, style: tokens.text(13, 18, tokens.accent)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 56),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: NgSignInLayout.qrSize,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.chipRadius * 2),
                  child: QrImageView(
                    data: request.authUrl,
                    size: NgSignInLayout.qrSize,
                    version: QrVersions.auto,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(t.ng.plexLinkScan, style: tokens.meta),
            ],
          ),
        ],
      ),
    );
  }
}

/// A focusable control on the sign-in page: OK (or a tap) presses it; the D-pad moves between controls.
class NgSignInButton extends StatefulWidget {
  const NgSignInButton({super.key, required this.onPressed, required this.builder, this.autofocus = false});

  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool focused) builder;
  final bool autofocus;

  @override
  State<NgSignInButton> createState() => _NgSignInButtonState();
}

class _NgSignInButtonState extends State<NgSignInButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (node, event) => ngHandleCardKey(event, (key) {
        if (key != NgCardKey.select) return false;
        widget.onPressed?.call();
        return true;
      }),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Opacity(opacity: enabled ? 1 : 0.5, child: widget.builder(context, _focused)),
      ),
    );
  }
}
