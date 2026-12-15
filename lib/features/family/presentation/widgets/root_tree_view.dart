import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../../../app/theme.dart';
import '../../data/models/family_models.dart';
import '../../domain/root_tree_forest.dart';

/// Web-parity Root tree: embeds the same `family-tree-generic.html` used by
/// the web panel iframe (tree / circle views, search focus, PNG export),
/// topped by the web toolbar (Back · people count · Focused chip · Download).
class RootTreeView extends StatefulWidget {
  const RootTreeView({
    super.key,
    required this.members,
    required this.relationships,
    this.onSelect,
    this.selectedId,
    this.familyName = 'Family',
    this.onExit,
    this.onDownload,
    this.downloading = false,
  });

  final List<FamilyMember> members;
  final List<Map<String, dynamic>> relationships;
  final ValueChanged<FamilyMember>? onSelect;
  final String? selectedId;
  final String familyName;

  /// Back to the Family Tree (diagram) view.
  final VoidCallback? onExit;
  final VoidCallback? onDownload;
  final bool downloading;

  @override
  State<RootTreeView> createState() => RootTreeViewState();
}

class RootTreeViewState extends State<RootTreeView> {
  static const _ink = Color(0xFF334155);
  static const _emerald = Color(0xFF059669);

  WebViewController? _controller;
  bool _ready = false;
  bool _pageLoaded = false;
  bool _loadingHtml = true;
  bool _openingProfile = false;
  String? _loadError;
  String? _focusName;
  Completer<Map<String, dynamic>>? _exportCompleter;
  String? _exportReqId;

  late List<RootTreeNode> _forest;
  late int _people;

  @override
  void initState() {
    super.initState();
    _rebuildForest();
    _initWebView();
  }

  @override
  void dispose() {
    _controller = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant RootTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.members != widget.members ||
        oldWidget.relationships != widget.relationships) {
      _rebuildForest();
      _focusName = null;
      if (_ready) _pushForest();
    }
  }

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Widget _buildWebView() {
    final controller = _controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    // Hybrid composition avoids Texture-layer black surfaces when the
    // Root tree is remounted after a profile route on Android.
    if (_isAndroid && controller.platform is AndroidWebViewController) {
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: controller.platform as AndroidWebViewController,
          displayWithHybridComposition: true,
        ),
      );
    }
    return WebViewWidget(controller: controller);
  }

  void _rebuildForest() {
    _forest = buildRootForest(widget.members, widget.relationships);
    _people = countForestPeople(_forest);
  }

  /// The web page talks to `window.parent`; inside the Flutter WebView there
  /// is no parent frame, so route those calls through a JS channel instead.
  static String _patchForEmbed(String raw) {
    const hostShim =
        '<script>window.__host={postMessage:function(d){'
        'try{if(window.ParivaarBridge)ParivaarBridge.postMessage('
        'JSON.stringify(d));}catch(e){}}};</script>';
    return raw
        .replaceFirst('<script>', '$hostShim<script>')
        .replaceAll('e.source!==window.parent', 'false')
        .replaceAll('window.parent.postMessage(', 'window.__host.postMessage(')
        .replaceAll('window.parent!==window', 'true');
  }

  Future<void> _initWebView() async {
    try {
      final raw = await rootBundle.loadString(
        'assets/web/family-tree-generic.html',
      );
      final html = _patchForEmbed(raw);

      final controller = WebViewController();
      controller
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..addJavaScriptChannel(
          'ParivaarBridge',
          onMessageReceived: _onBridgeMessage,
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) async {
              await Future<void>.delayed(const Duration(milliseconds: 160));
              if (!mounted) return;
              setState(() {
                _pageLoaded = true;
                _ready = true;
              });
              await _pushForest();
            },
          ),
        );

      await controller.loadHtmlString(html, baseUrl: 'https://local.parivaar/');

      if (!mounted) return;
      setState(() {
        _controller = controller;
        _loadingHtml = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingHtml = false;
        _loadError = e.toString();
      });
    }
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    try {
      final data = jsonDecode(message.message);
      if (data is! Map) return;
      final type = data['type']?.toString();
      if (type == 'parivaar-ready') {
        if (mounted) {
          setState(() {
            _ready = true;
            _pageLoaded = true;
            _loadError = null;
          });
        } else {
          _ready = true;
          _pageLoaded = true;
        }
        _pushForest();
        return;
      }
      if (type == 'parivaar-cleared') {
        if (mounted) setState(() => _focusName = null);
        return;
      }
      if (type == 'parivaar-export-result') {
        final reqId = data['reqId']?.toString() ?? '';
        if (_exportCompleter == null ||
            _exportCompleter!.isCompleted ||
            (reqId.isNotEmpty && reqId != _exportReqId)) {
          return;
        }
        _exportCompleter!.complete(Map<String, dynamic>.from(data));
        return;
      }
      if (type == 'parivaar-select') {
        final id = data['memberId']?.toString() ?? '';
        if (id.isEmpty) return;
        FamilyMember? member;
        for (final m in widget.members) {
          if (m.id == id) {
            member = m;
            break;
          }
        }
        if (member == null) return;
        if (data['view']?.toString() == 'circle') {
          // Circle view: open the complete profile.
          if (_openingProfile) return;
          if (mounted) setState(() => _focusName = null);
          _openingProfile = true;
          // Host must unmount this WebView while the profile is open.
          widget.onSelect?.call(member);
          Future<void>.delayed(const Duration(milliseconds: 800), () {
            _openingProfile = false;
          });
        } else {
          // Tree view: the page narrows the tree to this person's family.
          if (mounted) setState(() => _focusName = member!.name);
        }
      }
    } catch (_) {
      // Ignore malformed bridge payloads.
    }
  }

  /// Search → focus this person inside the page (web `focusMember`).
  Future<bool> focusMember(String memberId) async {
    final c = _controller;
    if (c == null || !_ready || memberId.isEmpty) return false;
    final payload = jsonEncode({
      'type': 'parivaar-focus',
      'memberId': memberId,
    });
    try {
      await c.runJavaScript("window.postMessage($payload, '*');");
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Capture the tree via the page's `parivaar-export` and share the PNG.
  Future<void> exportPng(String familyName) async {
    if (_forest.isEmpty) {
      throw Exception('Nothing to download');
    }
    final c = _controller;
    if (c == null || !_pageLoaded) {
      throw Exception('Root tree is not ready');
    }
    if (_exportCompleter != null && !_exportCompleter!.isCompleted) {
      throw Exception('Export already in progress');
    }

    final reqId = 'export-${DateTime.now().millisecondsSinceEpoch}';
    _exportReqId = reqId;
    final completer = Completer<Map<String, dynamic>>();
    _exportCompleter = completer;

    final safeTitle = familyName.trim().isEmpty
        ? 'Family Tree'
        : familyName.trim();
    final payload = jsonEncode({
      'type': 'parivaar-export',
      'reqId': reqId,
      'title': safeTitle,
    });

    try {
      await c.runJavaScript("window.postMessage($payload, '*');");
      final result = await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => <String, dynamic>{'error': 'Export timed out'},
      );
      final error = result['error']?.toString();
      if (error != null && error.isNotEmpty) {
        throw Exception(error);
      }
      final dataUrl = result['dataUrl']?.toString() ?? '';
      if (!dataUrl.startsWith('data:image')) {
        throw Exception('Could not download the root tree');
      }
      final comma = dataUrl.indexOf(',');
      if (comma < 0) throw Exception('Could not download the root tree');
      final bytes = base64Decode(dataUrl.substring(comma + 1));
      final safe = familyName.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/${safe.isEmpty ? 'family-tree' : safe}-root-tree.png',
      );
      await file.writeAsBytes(Uint8List.fromList(bytes));
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: '$familyName root tree'),
      );
    } finally {
      _exportCompleter = null;
      _exportReqId = null;
    }
  }

  Future<void> _pushForest() async {
    final c = _controller;
    if (c == null || (!_ready && !_pageLoaded)) return;
    final rootsJson = jsonEncode(_forest.map((e) => e.toJson()).toList());
    final js =
        '''
(function(){
  try {
    window.postMessage({ type: 'parivaar-bootstrap', roots: $rootsJson }, '*');
  } catch (e) {}
})();
''';
    try {
      await c.runJavaScript(js);
    } catch (_) {}
  }

  Future<void> clearFocus() async {
    final c = _controller;
    if (c != null) {
      try {
        await c.runJavaScript(
          "window.postMessage({ type: 'parivaar-clear' }, '*');",
        );
      } catch (_) {}
    }
    if (mounted) setState(() => _focusName = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_forest.isEmpty) {
      return Container(
        color: const Color(0xFF060B12),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.park_outlined, size: 36, color: Colors.amber.shade300),
            const SizedBox(height: 10),
            Text(
              'Root tree is not ready yet',
              style: AppTheme.body(
                weight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Add first-generation members and parent/child relations — then the living tree will grow from the oldest to the newest generation.',
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 12, color: const Color(0xFF94A3B8)),
            ),
            if (widget.onExit != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: widget.onExit,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Back to Family Tree'),
              ),
            ],
          ],
        ),
      );
    }

    final showLoader =
        _loadError == null &&
        (_loadingHtml || _controller == null || !_pageLoaded);

    return ColoredBox(
      color: Colors.white,
      child: Column(
        children: [
          _buildToolbar(),
          Expanded(
            child: _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load root tree.\n$_loadError',
                        textAlign: TextAlign.center,
                        style: AppTheme.body(color: Colors.redAccent, size: 13),
                      ),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_controller != null) _buildWebView(),
                      if (showLoader)
                        const ColoredBox(
                          color: Colors.white,
                          child: Center(
                            child: CircularProgressIndicator(color: _emerald),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.onExit != null)
            InkWell(
              onTap: widget.onExit,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.arrow_back_rounded, size: 15, color: _ink),
                    SizedBox(width: 4),
                    Text(
                      'Back',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.park_outlined, size: 15, color: _emerald),
              const SizedBox(width: 5),
              Text(
                '$_people people · Root tree',
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],
          ),
          if (_focusName != null)
            Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width - 24,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: 11, color: _ink),
                        children: [
                          const TextSpan(text: 'Focused · '),
                          TextSpan(
                            text: _focusName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: clearFocus,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.close, size: 12, color: _ink),
                          SizedBox(width: 2),
                          Text(
                            'Clear',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (widget.onDownload != null)
            InkWell(
              onTap: widget.downloading ? null : widget.onDownload,
              borderRadius: BorderRadius.circular(6),
              child: Opacity(
                opacity: widget.downloading ? 0.6 : 1,
                child: Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: _emerald,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.download_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        widget.downloading ? 'Downloading…' : 'Download',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
