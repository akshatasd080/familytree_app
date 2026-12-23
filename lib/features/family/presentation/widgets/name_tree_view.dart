import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../app/theme.dart';
import '../../../../core/utils/safe_bottom.dart';
import '../../../../core/utils/tree_png_download.dart';
import '../../data/models/family_models.dart';
import '../../domain/root_tree_forest.dart';
import '../../domain/tree_themes.dart';

int _maxDepthOf(List<RootTreeNode> nodes, [int depth = 1]) {
  var max = depth;
  for (final node in nodes) {
    if (node.children.isNotEmpty) {
      final childDepth = _maxDepthOf(node.children, depth + 1);
      if (childDepth > max) max = childDepth;
    }
  }
  return max;
}

/// Classic org-chart style: name-only boxes + generation collapse.
/// Spouses are two separate tappable boxes (web NameTreeView parity).
class NameTreeView extends StatefulWidget {
  const NameTreeView({
    super.key,
    required this.members,
    required this.relationships,
    this.onSelect,
    this.selectedId,
    this.focusTick = 0,
    this.familyName = 'Family',
    this.theme,
  });

  final List<FamilyMember> members;
  final List<Map<String, dynamic>> relationships;
  final ValueChanged<FamilyMember>? onSelect;
  final String? selectedId;

  /// Bumps on every search pick so the same person can be re-focused.
  final int focusTick;
  final String familyName;
  final TreeTheme? theme;

  @override
  State<NameTreeView> createState() => NameTreeViewState();
}

class NameTreeViewState extends State<NameTreeView> {
  final Set<int> _closedGens = <int>{};
  final TransformationController _tx = TransformationController();
  final GlobalKey _contentKey = GlobalKey();
  final GlobalKey _captureKey = GlobalKey();
  final Map<String, GlobalKey> _boxKeys = <String, GlobalKey>{};
  Size _viewport = Size.zero;
  Size _content = Size.zero;
  bool _userAdjustedZoom = false;
  String? _fitSignature;

  List<RootTreeNode> get _forest =>
      buildRootForest(widget.members, widget.relationships);

  Map<String, FamilyMember> get _byId => {
        for (final m in widget.members)
          if (m.id.isNotEmpty) m.id: m,
      };

  int get _treeDepth {
    final forest = _forest;
    return forest.isEmpty ? 1 : _maxDepthOf(forest);
  }

  int get _people => countForestPeople(_forest);

  double get _zoom {
    final m = _tx.value.getMaxScaleOnAxis();
    return m.isFinite && m > 0 ? m : 1.0;
  }

  @override
  void dispose() {
    _tx.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if ((widget.selectedId ?? '').isNotEmpty && widget.focusTick > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
    }
  }

  @override
  void didUpdateWidget(covariant NameTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.members != widget.members ||
        oldWidget.relationships != widget.relationships) {
      _userAdjustedZoom = false;
      _fitSignature = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndFit());
    }
    if ((widget.selectedId ?? '').isNotEmpty &&
        (oldWidget.selectedId != widget.selectedId ||
            oldWidget.focusTick != widget.focusTick)) {
      _revealSelected();
    }
  }

  GlobalKey _keyFor(String id) =>
      _boxKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'nt-$id'));

  /// Generation (1-based) of every person on the tree, spouses included.
  Map<String, int> _depthById() {
    final out = <String, int>{};
    void walk(List<RootTreeNode> nodes, int depth) {
      for (final node in nodes) {
        out[node.id] = depth;
        if ((node.spouseId ?? '').isNotEmpty) out[node.spouseId!] = depth;
        if (node.children.isNotEmpty) walk(node.children, depth + 1);
      }
    }

    walk(_forest, 1);
    return out;
  }

  /// Search / selection: open hidden generations, then centre the person.
  void _revealSelected() {
    final id = widget.selectedId;
    if (id == null || id.isEmpty) return;
    final depth = _depthById()[id];
    if (depth == null) return;
    var changed = false;
    for (var d = 1; d < depth; d++) {
      if (_closedGens.remove(d)) changed = true;
    }
    if (changed) setState(() {});
    void scroll() => _scrollToBox(id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scroll();
      Future<void>.delayed(const Duration(milliseconds: 160), () {
        if (mounted) scroll();
      });
    });
  }

  void _scrollToBox(String id) {
    final boxCtx = _boxKeys[id]?.currentContext;
    final contentCtx = _contentKey.currentContext;
    if (boxCtx == null || contentCtx == null || _viewport == Size.zero) return;
    final box = boxCtx.findRenderObject() as RenderBox?;
    final content = contentCtx.findRenderObject() as RenderBox?;
    if (box == null || content == null || !box.hasSize || !content.hasSize) {
      return;
    }
    // Position inside the (untransformed) content, plus the padding the
    // InteractiveViewer child adds around it.
    final local = box.localToGlobal(Offset.zero, ancestor: content);
    final center = Offset(
      local.dx + box.size.width / 2 + 16,
      local.dy + box.size.height / 2 + 24,
    );
    final scale = _zoom.clamp(0.85, 1.6).toDouble();
    _tx.value = Matrix4.identity()
      ..translateByDouble(
        _viewport.width / 2 - center.dx * scale,
        _viewport.height / 2 - center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
    _userAdjustedZoom = true;
    if (mounted) setState(() {});
  }

  /// Export the whole name tree as a PNG and save it to Downloads / Photos
  /// (web NameTreeView `download`).
  Future<String> exportPng(String familyName) async {
    final boundary =
        _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _forest.isEmpty) {
      throw Exception('Name tree is not ready');
    }
    const pixelRatio = 2.0;
    const pad = 40.0;
    const header = 64.0;
    final body = await boundary.toImage(pixelRatio: pixelRatio);
    final width = body.width / pixelRatio + pad * 2;
    final height = body.height / pixelRatio + header + pad;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelRatio);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = widget.theme?.canvasBg ?? const Color(0xFFF8FAFC),
    );
    final title = TextPainter(
      text: TextSpan(
        text: familyName,
        style: TextStyle(
          color: widget.theme?.cardText ?? const Color(0xFF0F172A),
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width - pad * 2);
    title.paint(canvas, const Offset(pad, 14));
    final sub = TextPainter(
      text: TextSpan(
        text: '$_people ${_people == 1 ? 'person' : 'people'} · name tree',
        style: TextStyle(
          color: widget.theme?.cardMuted ?? const Color(0xFF64748B),
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - pad * 2);
    sub.paint(canvas, const Offset(pad, 42));
    canvas.save();
    canvas.translate(pad, header);
    canvas.scale(1 / pixelRatio);
    canvas.drawImage(body, Offset.zero, Paint());
    canvas.restore();
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (width * pixelRatio).ceil(),
      (height * pixelRatio).ceil(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    body.dispose();
    image.dispose();
    if (bytes == null) throw Exception('Could not download the name tree');

    final safe = familyName.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
    return saveTreePng(
      bytes: bytes.buffer.asUint8List(),
      fileName: '${safe.isEmpty ? 'family' : safe}-name-tree.png',
    );
  }

  void _expandAll() {
    setState(() => _closedGens.clear());
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndFit());
  }

  void _collapseAll() {
    setState(() {
      _closedGens
        ..clear()
        ..addAll({for (var d = 1; d < _treeDepth; d++) d});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndFit());
  }

  void _toggleGen(int gen) {
    setState(() {
      if (_closedGens.contains(gen)) {
        _closedGens.remove(gen);
      } else {
        _closedGens.add(gen);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndFit());
  }

  void _select(String id) {
    final member = _byId[id];
    if (member != null) widget.onSelect?.call(member);
  }

  TreeThemeBand _band(int index) {
    final bands = widget.theme?.bands ?? const <TreeThemeBand>[];
    if (bands.isEmpty) {
      return const TreeThemeBand(bg: Color(0xFFDCFCE7), ink: Color(0xFF166534));
    }
    return bands[index % bands.length];
  }

  void _measureAndFit({bool force = false}) {
    final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final next = box.size;
    if (next.width <= 0 || next.height <= 0) return;
    if ((next.width - _content.width).abs() > 0.5 ||
        (next.height - _content.height).abs() > 0.5) {
      _content = next;
    }
    _fitToViewport(force: force);
  }

  void _fitToViewport({bool force = false}) {
    if (_viewport == Size.zero || _content == Size.zero) return;
    if (_userAdjustedZoom && !force) return;

    final signature =
        '${widget.members.length}_${_content.width.round()}_${_viewport.width.round()}_${_viewport.height.round()}_${_closedGens.length}';
    if (!force && _fitSignature == signature) return;
    _fitSignature = signature;
    _userAdjustedZoom = false;

    final isPhone = _viewport.width < 700;
    final pad = isPhone ? 16.0 : 28.0;
    final sx = (_viewport.width - pad * 2) / math.max(_content.width, 1);
    final sy = (_viewport.height - pad * 2) / math.max(_content.height, 1);
    final fitAll = math.min(sx, sy);
    final scale = fitAll.clamp(0.35, isPhone ? 1.35 : 1.5).toDouble();

    final dx = (_viewport.width - _content.width * scale) / 2;
    final dy = (_viewport.height - _content.height * scale) / 2;
    _tx.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
    if (mounted) setState(() {});
  }

  void _setZoom(double next) {
    if (_viewport == Size.zero) return;
    final target = next.clamp(0.35, 2.5).toDouble();
    final current = _zoom;
    if (current <= 0 || (target - current).abs() < 0.001) return;

    final factor = target / current;
    final focal = Offset(_viewport.width / 2, _viewport.height / 2);
    final before = _tx.toScene(focal);
    final scaled = _tx.value.clone()
      ..scaleByDouble(factor, factor, factor, 1);
    _tx.value = scaled;
    final after = _tx.toScene(focal);
    _tx.value = scaled.clone()
      ..translateByDouble(before.dx - after.dx, before.dy - after.dy, 0, 1);
    _userAdjustedZoom = true;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final forest = _forest;
    final depth = _treeDepth;
    final genButtons = <int>[
      for (var d = 1; d < depth; d++) d,
    ];
    if (genButtons.isEmpty && depth >= 1) genButtons.add(1);

    final lineColor =
        widget.theme?.lines.parent ?? const Color(0xFF64748B);
    final spouseLine =
        widget.theme?.lines.spouse ?? const Color(0xFFE11D48);
    final boxBorder =
        widget.theme?.cardBorder ?? const Color(0xFFCBD5E1);
    final boxText = widget.theme?.cardText ?? const Color(0xFF0F172A);
    final boxMuted =
        widget.theme?.cardMuted ?? const Color(0xFF64748B);

    if (forest.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.park_outlined, size: 36, color: AppTheme.muted),
              const SizedBox(height: 8),
              Text(
                'No hierarchy yet',
                style: AppTheme.body(weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Add parent–child links on the Diagram, then open Names to see everyone by name.',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 12, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      );
    }

    return ColoredBox(
      color: widget.theme?.canvasBg ?? const Color(0xFFF8FAFC),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.card.withValues(alpha: 0.92),
              border: Border(bottom: BorderSide(color: AppTheme.borderSoft)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.familyName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                          size: 12,
                          weight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$_people ${_people == 1 ? 'person' : 'people'} · names only',
                        style: AppTheme.body(size: 10, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: _expandAll,
                  icon: const Icon(Icons.unfold_more_rounded, size: 16),
                  label: const Text('Expand'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppTheme.muted,
                  ),
                ),
                TextButton.icon(
                  onPressed: _collapseAll,
                  icon: const Icon(Icons.unfold_less_rounded, size: 16),
                  label: const Text('Collapse'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 84,
                  child: ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (var i = 0; i < genButtons.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Material(
                            color: widget.theme?.badgeBg ??
                                Colors.white.withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _toggleGen(genButtons[i]),
                              child: Container(
                                height: 32,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.black.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _closedGens.contains(genButtons[i])
                                          ? Icons.chevron_right_rounded
                                          : Icons.expand_more_rounded,
                                      size: 16,
                                      color: _band(i).ink,
                                    ),
                                    const SizedBox(width: 2),
                                    Expanded(
                                      child: Text(
                                        'Gen ${genButtons[i]}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _band(i).ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final next = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      if ((next.width - _viewport.width).abs() > 0.5 ||
                          (next.height - _viewport.height).abs() > 0.5) {
                        _viewport = next;
                        WidgetsBinding.instance
                            .addPostFrameCallback((_) => _measureAndFit());
                      }
                      return Stack(
                        children: [
                          InteractiveViewer(
                            transformationController: _tx,
                            constrained: false,
                            boundaryMargin: const EdgeInsets.all(200),
                            minScale: 0.35,
                            maxScale: 2.5,
                            onInteractionStart: (_) {
                              _userAdjustedZoom = true;
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 24, 32, 72),
                              child: KeyedSubtree(
                                key: _contentKey,
                                child: RepaintBoundary(
                                  key: _captureKey,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final root in forest)
                                        _NameNode(
                                          node: root,
                                          depth: 1,
                                          selectedId: widget.selectedId,
                                          focusTick: widget.focusTick,
                                          boxKeyFor: _keyFor,
                                          closedGens: _closedGens,
                                          onSelect: _select,
                                          lineColor: lineColor,
                                          spouseLine: spouseLine,
                                          bandFor: _band,
                                          dark: widget.theme?.mode == 'dark',
                                          boxMuted: boxMuted,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 8 + safeBottomInset(context),
                            child: Center(
                              child: Material(
                                color: (widget.theme?.cardBg ?? Colors.white)
                                    .withValues(alpha: 0.96),
                                elevation: 3,
                                borderRadius: BorderRadius.circular(16),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Zoom out',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _setZoom(_zoom - 0.15),
                                        icon: Icon(
                                          Icons.remove,
                                          size: 18,
                                          color: boxText,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 44,
                                        child: Text(
                                          '${(_zoom * 100).round()}%',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: boxText,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Zoom in',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _setZoom(_zoom + 0.15),
                                        icon: Icon(
                                          Icons.add,
                                          size: 18,
                                          color: boxText,
                                        ),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 26,
                                        color: boxBorder,
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          _userAdjustedZoom = false;
                                          _measureAndFit(force: true);
                                        },
                                        child: Text(
                                          'Fit',
                                          style: AppTheme.body(
                                            size: 11,
                                            weight: FontWeight.w700,
                                            color: AppTheme.forest,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Height of the drop from the children's bar to each child.
const double _childDrop = 16;

/// One child's share of the connector: its drop line, plus half of the bar
/// towards each neighbouring sibling (web `.nt-tree li::before/::after`).
class _BranchPainter extends CustomPainter {
  const _BranchPainter({
    required this.color,
    required this.joinLeft,
    required this.joinRight,
  });

  final Color color;
  final bool joinLeft;
  final bool joinRight;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final x = size.width / 2;
    const y = 1.0; // centre of the 2px bar
    const r = 6.0; // rounded outer corners
    final path = Path();
    if (joinLeft && joinRight) {
      path
        ..moveTo(0, y)
        ..lineTo(size.width, y)
        ..moveTo(x, y)
        ..lineTo(x, size.height);
    } else if (joinRight) {
      path
        ..moveTo(x, size.height)
        ..lineTo(x, y + r)
        ..quadraticBezierTo(x, y, x + r, y)
        ..lineTo(size.width, y);
    } else if (joinLeft) {
      path
        ..moveTo(x, size.height)
        ..lineTo(x, y + r)
        ..quadraticBezierTo(x, y, x - r, y)
        ..lineTo(0, y);
    } else {
      // Only child: a straight line, no bar.
      path
        ..moveTo(x, 0)
        ..lineTo(x, size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BranchPainter old) =>
      old.color != color ||
      old.joinLeft != joinLeft ||
      old.joinRight != joinRight;
}

class _NameNode extends StatelessWidget {
  const _NameNode({
    required this.node,
    required this.depth,
    required this.selectedId,
    required this.focusTick,
    required this.boxKeyFor,
    required this.closedGens,
    required this.onSelect,
    required this.lineColor,
    required this.spouseLine,
    required this.bandFor,
    required this.dark,
    required this.boxMuted,
  });

  final RootTreeNode node;
  final int depth;
  final String? selectedId;
  final int focusTick;
  final GlobalKey Function(String id) boxKeyFor;
  final Set<int> closedGens;
  final ValueChanged<String> onSelect;
  final Color lineColor;
  final Color spouseLine;

  /// Box colours per generation (0-based), same as the web.
  final TreeThemeBand Function(int index) bandFor;
  final bool dark;
  final Color boxMuted;

  @override
  Widget build(BuildContext context) {
    final collapsed = closedGens.contains(depth);
    final showKids = node.children.isNotEmpty && !collapsed;
    final hasSpouse =
        (node.spouseId ?? '').isNotEmpty && (node.spouse ?? '').trim().isNotEmpty;

    final band = bandFor(depth - 1);
    Widget box(String id, String name) => _NameBox(
          key: boxKeyFor(id),
          name: name,
          selected: id == selectedId,
          focusTick: focusTick,
          onTap: () => onSelect(id),
          band: band,
          dark: dark,
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          if (hasSpouse)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                box(node.id, node.name),
                Container(
                  width: 14,
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: spouseLine,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                box(node.spouseId!, node.spouse!),
              ],
            )
          else
            box(node.id, node.name),
          if (showKids) ...[
            Container(width: 2, height: 20, color: lineColor),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < node.children.length; i++)
                  // Each child draws its own piece of the bar, so the line
                  // runs only from the first child to the last one (web).
                  Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: _childDrop,
                        child: CustomPaint(
                          painter: _BranchPainter(
                            color: lineColor,
                            joinLeft: i > 0,
                            joinRight: i < node.children.length - 1,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: _childDrop),
                        child: _NameNode(
                          node: node.children[i],
                          depth: depth + 1,
                          selectedId: selectedId,
                          focusTick: focusTick,
                          boxKeyFor: boxKeyFor,
                          closedGens: closedGens,
                          onSelect: onSelect,
                          lineColor: lineColor,
                          spouseLine: spouseLine,
                          bandFor: bandFor,
                          dark: dark,
                          boxMuted: boxMuted,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ] else if (node.children.isNotEmpty && collapsed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Icon(
                Icons.more_horiz_rounded,
                size: 18,
                color: boxMuted,
              ),
            ),
        ],
      ),
    );
  }
}

/// Name-only box. The searched / selected person gets the web's amber
/// highlight with a short pulse.
class _NameBox extends StatefulWidget {
  const _NameBox({
    super.key,
    required this.name,
    required this.selected,
    required this.focusTick,
    required this.onTap,
    required this.band,
    required this.dark,
  });

  final String name;
  final bool selected;
  final int focusTick;
  final VoidCallback onTap;
  final TreeThemeBand band;
  final bool dark;

  @override
  State<_NameBox> createState() => _NameBoxState();
}

class _NameBoxState extends State<_NameBox>
    with SingleTickerProviderStateMixin {
  static const _amber = Color(0xFFF59E0B);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.selected && widget.focusTick > 0) _pulse.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant _NameBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected &&
        (!oldWidget.selected || oldWidget.focusTick != widget.focusTick)) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        // Three soft pulses, then rest on the static highlight.
        final t = _pulse.isAnimating ? _pulse.value : 1.0;
        final wave = t >= 1 ? 0.0 : (math.sin(t * math.pi * 6)).abs();
        return Transform.scale(
          scale: selected ? 1 + 0.05 * wave : 1,
          child: child,
        );
      },
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 96, maxWidth: 148),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFFFFBEB) : null,
                gradient: selected
                    ? null
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          widget.band.bg,
                          Color.lerp(
                            widget.dark ? Colors.black : Colors.white,
                            widget.band.bg,
                            0.78,
                          )!,
                        ],
                      ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected
                      ? _amber
                      : Color.lerp(widget.band.bg, widget.band.ink, 0.4)!,
                  width: selected ? 2.4 : 1.2,
                ),
                boxShadow: [
                  if (selected)
                    BoxShadow(
                      color: _amber.withValues(alpha: 0.35),
                      blurRadius: 0,
                      spreadRadius: 4,
                    ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                widget.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? const Color(0xFF0F172A) : widget.band.ink,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}