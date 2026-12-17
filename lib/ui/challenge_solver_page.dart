// Full-screen fallback page shown when the automatic headless challenge
// solver could not clear DDoS-Guard on its own (e.g. a real human CAPTCHA).
// The page loads the blocked URL in a visible InAppWebView, waits until the
// challenge is gone and the page has fully rendered, stores the captured HTML
// in ChallengeHtmlCache (keyed by request URL) and pops itself. The caller then
// simply retries - the cached HTML is used instead of a doomed Dio request.

// Flutter imports:
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:openlib/l10n/app_localizations.dart';

// Package imports:
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

// Project imports:
import 'package:openlib/services/challenge_html_cache.dart';
import 'package:openlib/services/logger.dart';
import 'package:openlib/services/webview_challenge_solver.dart';

class ChallengeSolverPage extends StatefulWidget {
  const ChallengeSolverPage({super.key, required this.url});

  final String url;

  @override
  State<ChallengeSolverPage> createState() => _ChallengeSolverPageState();
}

class _ChallengeSolverPageState extends State<ChallengeSolverPage> {
  final AppLogger _logger = AppLogger();
  Timer? _pollTimer;
  bool _done = false;

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling(InAppWebViewController controller) {
    _pollTimer?.cancel();
    var reading = false;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (_done || !mounted || reading) return;
      reading = true;
      try {
        final html = await WebviewChallengeSolver.captureMobileHtml(controller);
        if (html == null || !mounted || !timer.isActive || _done) return;
        if (ModalRoute.of(context)?.isCurrent != true) return;

        _done = true;
        timer.cancel();
        ChallengeHtmlCache.store(widget.url, html);
        _logger.info('Solver page captured HTML',
            tag: 'ChallengeSolver',
            metadata: {'url': widget.url, 'length': html.length});
        Navigator.pop(context, true);
      } on Exception catch (e) {
        _logger.debug('Visible page read interrupted',
            tag: 'ChallengeSolver', metadata: {'error': e.toString()});
      } finally {
        reading = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).verifyingAccess)),
      body: SafeArea(
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(widget.url)),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            supportZoom: false,
          ),
          onWebViewCreated: _startPolling,
        ),
      ),
    );
  }
}
