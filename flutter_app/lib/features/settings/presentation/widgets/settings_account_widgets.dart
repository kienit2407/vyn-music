import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../../design_system/design_system.dart';

/// Google login page the in-app webview opens for cookie sign-in.
/// `service=youtube` makes Google issue YouTube's own cookies (SAPISID and
/// friends) rather than a generic account session.
const String kGoogleSignInUrl =
    'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F';

/// Host that means Google sign-in landed: harvesting there captures the full
/// youtube.com cookie set the core needs.
const String kSignedInHost = 'music.youtube.com';

/// Spotify login page the in-app webview opens for `sp_dc` cookie sign-in.
const String kSpotifySignInUrl =
    'https://accounts.spotify.com/en/login?continue=https%3A%2F%2Fopen.spotify.com%2F';

/// Host that means Spotify sign-in landed and `sp_dc` is present in the jar.
const String kSpotifySignedInHost = 'open.spotify.com';

/// Opens the Google cookie-paste dialog and returns the trimmed cookie header,
/// or `null` when the user cancels.
Future<String?> showCookiePasteDialog(BuildContext context) =>
    Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        barrierDismissible: true,
        barrierColor: const Color(0x99000000),
        pageBuilder: (_, _, _) => const _CookiePasteDialog(
          title: 'Sign in with cookie',
          description:
              'Paste the Cookie header from a signed-in Google session. '
              'It is stored only in the app-private data directory.',
          emptyError: 'Paste the full Cookie header first.',
          obscureText: true,
          fieldKey: Key('google-cookie-paste-input'),
          submitKey: Key('google-cookie-paste-submit'),
        ),
      ),
    );

/// Opens the Spotify `sp_dc` cookie-paste dialog and returns the trimmed value,
/// or `null` when the user cancels.
Future<String?> showSpotifyCookiePasteDialog(BuildContext context) =>
    Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        barrierDismissible: true,
        barrierColor: const Color(0x99000000),
        pageBuilder: (_, _, _) => const _CookiePasteDialog(
          title: 'Sign in to Spotify with cookie',
          description:
              'Paste your sp_dc cookie from open.spotify.com to read your '
              'Spotify playlists and Liked Songs. Stored only on this device.',
          emptyError: 'Paste your sp_dc cookie value first.',
          obscureText: true,
          fieldKey: Key('spotify-cookie-paste-input'),
          submitKey: Key('spotify-cookie-paste-submit'),
        ),
      ),
    );

/// Opens the in-app Google webview sign-in and returns the harvested
/// `Cookie` header, or `null` when the user cancels.
Future<String?> showGoogleWebviewSignIn(BuildContext context) =>
    Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        fullscreenDialog: true,
        pageBuilder: (_, _, _) => const _GoogleWebviewSignInScreen(),
      ),
    );

/// Opens the in-app Spotify webview sign-in and returns the harvested `sp_dc`
/// cookie value, or `null` when the user cancels.
Future<String?> showSpotifyWebviewSignIn(BuildContext context) =>
    Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        fullscreenDialog: true,
        pageBuilder: (_, _, _) => const _SpotifyWebviewSignInScreen(),
      ),
    );

class _CookiePasteDialog extends StatefulWidget {
  const _CookiePasteDialog({
    required this.title,
    required this.description,
    required this.emptyError,
    required this.obscureText,
    required this.fieldKey,
    required this.submitKey,
  });

  final String title;
  final String description;
  final String emptyError;
  final bool obscureText;
  final Key fieldKey;
  final Key submitKey;

  @override
  State<_CookiePasteDialog> createState() => _CookiePasteDialogState();
}

class _CookiePasteDialogState extends State<_CookiePasteDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final cookie = _controller.text.trim();
    if (cookie.isEmpty) {
      setState(() => _error = widget.emptyError);
      return;
    }
    Navigator.of(context).pop(cookie);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ColoredBox(
      color: const Color(0x00000000),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420.0),
          child: Container(
            decoration: BoxDecoration(
              color: theme.colors.surface,
              borderRadius: BorderRadius.circular(16.0),
              border: Border.all(color: theme.colors.divider, width: 1.0),
            ),
            margin: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    widget.title,
                    style: theme.typography.body.copyWith(
                      color: theme.colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.description,
                    style: theme.typography.bodySmall.copyWith(
                      color: theme.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10.0),
                      border: Border.all(
                        color: theme.colors.divider.withValues(alpha: 0.5),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.0,
                      vertical: 10.0,
                    ),
                    child: EditableText(
                      key: widget.fieldKey,
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      obscureText: widget.obscureText,
                      maxLines: widget.obscureText ? 1 : 4,
                      minLines: widget.obscureText ? 1 : 3,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      keyboardAppearance: theme.colors.brightness,
                      selectionColor: theme.colors.accent.withValues(
                        alpha: 0.30,
                      ),
                      style: theme.typography.body.copyWith(
                        color: theme.colors.textPrimary,
                      ),
                      cursorColor: theme.colors.accent,
                      backgroundCursorColor: theme.colors.surfaceElevated,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: theme.typography.bodySmall.copyWith(
                        color: theme.colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: VynPressable(
                          semanticLabel: 'Cancel cookie sign-in',
                          onPressed: () => Navigator.of(context).pop(),
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12.0,
                              ),
                              child: Center(
                                child: Text(
                                  'Cancel',
                                  style: theme.typography.body.copyWith(
                                    color: theme.colors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: VynPressable(
                          key: widget.submitKey,
                          semanticLabel: 'Sign in with pasted cookie',
                          onPressed: _submit,
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12.0,
                              ),
                              child: Center(
                                child: Text(
                                  'Sign in',
                                  style: theme.typography.body.copyWith(
                                    color: theme.colors.accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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

class _GoogleWebviewSignInScreen extends StatefulWidget {
  const _GoogleWebviewSignInScreen();

  @override
  State<_GoogleWebviewSignInScreen> createState() =>
      _GoogleWebviewSignInScreenState();
}

class _GoogleWebviewSignInScreenState extends State<_GoogleWebviewSignInScreen> {
  String _status = 'Loading Google sign-in…';
  bool _busy = false;

  Future<void> _harvestAndFinish() async {
    if (_busy) return;
    _busy = true;
    setState(() => _status = 'Harvesting session cookies…');
    try {
      final cookie = await _harvestCookieHeader();
      if (!mounted) return;
      if (cookie == null) {
        setState(() {
          _busy = false;
          _status = 'No session cookie yet — finish signing in, then retry.';
        });
        return;
      }
      Navigator.of(context).pop(cookie);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Cookie harvest failed: $error';
      });
    }
  }

  /// Reads the webview cookie jar for `music.youtube.com` and sends the full
  /// domain cookie header so authenticated InnerTube requests have every token.
  Future<String?> _harvestCookieHeader() async {
    final mgr = CookieManager.instance();
    var cookies = await mgr.getCookies(url: WebUri('https://music.youtube.com'));
    if (cookies.isEmpty) {
      final all = await mgr.getAllCookies();
      cookies = all.where((c) {
        final domain = (c.domain ?? '').toLowerCase();
        return domain.isEmpty ||
            domain.contains('youtube.com') ||
            domain.contains('google.com');
      }).toList();
    }
    final pairs = <String>[];
    final seen = <String>{};
    for (final cookie in cookies) {
      final val = cookie.value?.toString() ?? '';
      if (cookie.name.isEmpty || val.isEmpty) continue;
      if (seen.add(cookie.name)) {
        pairs.add('${cookie.name}=$val');
      }
    }
    if (pairs.isEmpty) return null;
    return pairs.join('; ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ColoredBox(
      color: theme.colors.background,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 6.0,
              ),
              child: Row(
                children: <Widget>[
                  VynPressable(
                    semanticLabel: 'Cancel Google sign-in',
                    onPressed: () => Navigator.of(context).pop(),
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: VynIcon.id(
                        VynIconId.x,
                        size: 20.0,
                        color: theme.colors.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Google sign-in',
                      textAlign: TextAlign.center,
                      style: theme.typography.body.copyWith(
                        color: theme.colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  VynPressable(
                    semanticLabel: 'Capture Google session cookie',
                    enabled: !_busy,
                    onPressed: _harvestAndFinish,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Text(
                        'Done',
                        style: theme.typography.body.copyWith(
                          color: theme.colors.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(kGoogleSignInUrl)),
                onProgressChanged: (controller, progress) {
                  if (progress >= 100 && mounted) {
                    setState(() => _status = 'Signed in? Tap Done to capture.');
                  }
                },
                onLoadStop: (controller, url) async {
                  // Landed on YouTube Music: the session cookies are all
                  // there, so finish without waiting for Done.
                  if (!mounted || _busy) return;
                  final host = url?.host ?? '';
                  if (host == kSignedInHost || host.endsWith('.$kSignedInHost')) {
                    await _harvestAndFinish();
                  }
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Text(
                _status,
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotifyWebviewSignInScreen extends StatefulWidget {
  const _SpotifyWebviewSignInScreen();

  @override
  State<_SpotifyWebviewSignInScreen> createState() =>
      _SpotifyWebviewSignInScreenState();
}

class _SpotifyWebviewSignInScreenState
    extends State<_SpotifyWebviewSignInScreen> {
  String _status = 'Loading Spotify sign-in…';
  bool _busy = false;

  Future<void> _harvestAndFinish() async {
    if (_busy) return;
    _busy = true;
    setState(() => _status = 'Harvesting Spotify sp_dc cookie…');
    try {
      final spDc = await _harvestSpDc();
      if (!mounted) return;
      if (spDc == null || spDc.isEmpty) {
        setState(() {
          _busy = false;
          _status = 'No sp_dc cookie yet — finish signing in, then tap Done.';
        });
        return;
      }
      Navigator.of(context).pop(spDc);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Spotify cookie harvest failed: $error';
      });
    }
  }

  Future<String?> _harvestSpDc() async {
    final mgr = CookieManager.instance();
    final scoped = await mgr.getCookies(url: WebUri('https://open.spotify.com'));
    for (final c in scoped) {
      if (c.name == 'sp_dc') {
        final v = c.value?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    final all = await mgr.getAllCookies();
    for (final c in all) {
      if (c.name == 'sp_dc') {
        final v = c.value?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ColoredBox(
      color: theme.colors.background,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 6.0,
              ),
              child: Row(
                children: <Widget>[
                  VynPressable(
                    semanticLabel: 'Cancel Spotify sign-in',
                    onPressed: () => Navigator.of(context).pop(),
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: VynIcon.id(
                          VynIconId.x,
                          size: 20.0,
                          color: theme.colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Spotify sign-in',
                      textAlign: TextAlign.center,
                      style: theme.typography.body.copyWith(
                        color: theme.colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  VynPressable(
                    semanticLabel: 'Capture Spotify sp_dc cookie',
                    enabled: !_busy,
                    onPressed: _harvestAndFinish,
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.all(12.0),
                        child: Text(
                          'Done',
                          style: theme.typography.body.copyWith(
                            color: theme.colors.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(kSpotifySignInUrl)),
                onProgressChanged: (controller, progress) {
                  if (progress >= 100 && mounted) {
                    setState(() => _status = 'Signed in? Tap Done to capture.');
                  }
                },
                onLoadStop: (controller, url) async {
                  if (!mounted || _busy) return;
                  final host = url?.host ?? '';
                  if (host == kSpotifySignedInHost ||
                      host.endsWith('.$kSpotifySignedInHost')) {
                    await _harvestAndFinish();
                  }
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Text(
                _status,
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}