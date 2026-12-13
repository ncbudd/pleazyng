import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_classic_theme.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema 2-column Watch Together Lobby & Room screen
/// (replaces the stock single-column phone layout on TV).
Widget? ngWatchTogether(BuildContext context, TvWatchTogetherRequest request) =>
    _NgWatchTogetherPage(request: request);

class _NgWatchTogetherPage extends StatelessWidget {
  const _NgWatchTogetherPage({required this.request});

  final TvWatchTogetherRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final classic = ngClassicTheme(context);

    return Scaffold(
      backgroundColor: tokens.base,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(56, 32, 56, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                NgGlyph('users', size: 24, color: tokens.textPrimary),
                const SizedBox(width: 12),
                Text(
                  t.watchTogether.title,
                  style: NgKit.text(28, 34, tokens.textPrimary, weight: FontWeight.w700),
                ),
                const Spacer(),
                const NgClock(),
              ],
            ),
            const SizedBox(height: 24),
            Expanded(
              child: switch (request.view) {
                TvWatchTogetherView.lobby => _buildLobby(context, tokens, classic),
                TvWatchTogetherView.connecting => _buildConnecting(context, tokens),
                TvWatchTogetherView.room => _buildRoom(context, tokens, classic),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLobby(BuildContext context, NgTokens tokens, ThemeData classic) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: _GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.watchTogether.createRoom,
                  style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  t.watchTogether.description,
                  style: NgKit.text(14, 21, tokens.textSecondary, weight: FontWeight.w400),
                ),
                if (request.error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    request.error!,
                    style: NgKit.text(13.5, 19, NgKit.error, weight: FontWeight.w500),
                  ),
                ],
                const SizedBox(height: 24),
                _WtButton(
                  autofocus: true,
                  primary: true,
                  glyph: 'plus',
                  label: t.watchTogether.createRoom,
                  onPressed: request.onCreate,
                ),
                const SizedBox(height: 12),
                _WtButton(
                  glyph: 'link',
                  label: t.watchTogether.joinRoom,
                  onPressed: request.onJoin,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          flex: 6,
          child: _GlassCard(
            child: Theme(
              data: classic,
              child: SingleChildScrollView(child: request.lobbyRecentWidget),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConnecting(BuildContext context, NgTokens tokens) {
    final label = switch (request.attempt) {
      null => t.watchTogether.connecting,
      '' => t.watchTogether.creatingRoom,
      _ => t.watchTogether.joiningRoom,
    };
    return Center(
      child: SizedBox(
        width: 440,
        child: _GlassCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 20),
              Text(label, style: NgKit.text(18, 24, tokens.textPrimary, weight: FontWeight.w600)),
              const SizedBox(height: 22),
              _WtButton(
                autofocus: true,
                primary: true,
                glyph: 'x',
                label: t.common.cancel,
                onPressed: request.onCancelConnect,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoom(BuildContext context, NgTokens tokens, ThemeData classic) {
    return Theme(
      data: classic,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: _GlassCard(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: request.roomLeftWidgets,
                ),
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 6,
            child: _GlassCard(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: request.roomRightWidgets,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: tokens.panelSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
      ),
      child: child,
    );
  }
}

class _WtButton extends StatefulWidget {
  const _WtButton({
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.primary = false,
  });

  final String glyph;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool primary;

  @override
  State<_WtButton> createState() => _WtButtonState();
}

class _WtButtonState extends State<_WtButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : (widget.primary ? tokens.currentFill : tokens.restFill);
    final fg = _focused ? tokens.accentInk : tokens.textPrimary;

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              NgGlyph(widget.glyph, size: 16, color: fg),
              const SizedBox(width: 10),
              Text(widget.label, style: NgKit.text(14.5, 19, fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
