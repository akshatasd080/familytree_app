import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme.dart';
import '../../../../core/utils/safe_bottom.dart';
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
    this.familyName = 'Family',
    this.theme,
  });

  final List<FamilyMember> members;
  final List<Map<String, dynamic>> relationships;
  final ValueChanged<FamilyMember>? onSelect;
  final String? selectedId;
  final String familyName;
  final TreeTheme? theme;

  @override
  State<NameTreeView> createState() => _NameTreeViewState();
}

class _NameTreeViewState extends State<NameTreeView> {
  final Set<int> _closedGens = <int>{};
  final TransformationController _tx = TransformationController();
  final GlobalKey _contentKey = GlobalKey();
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
  void didUpdateWidget(covariant NameTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.members != widget.members ||
        oldWidget.relationships != widget.relationships) {
      _userAdjustedZoom = false;
      _fitSignature = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndFit());
    }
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
    final boxBg = widget.theme?.cardBg ?? Colors.white;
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
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final root in forest)
                                      _NameNode(
                                        node: root,
                                        depth: 1,
                                        selectedId: widget.selectedId,
                                        closedGens: _closedGens,
                                        onSelect: _select,
                                        lineColor: lineColor,
                                        spouseLine: spouseLine,
                                        boxBg: boxBg,
                                        boxBorder: boxBorder,
                                        boxText: boxText,
                                        boxMuted: boxMuted,
                                      ),
                                  ],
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

class _NameNode extends StatelessWidget {
  const _NameNode({
    required this.node,
    required this.depth,
    required this.selectedId,
    required this.closedGens,
    required this.onSelect,
    required this.lineColor,
    required this.spouseLine,
    required this.boxBg,
    required this.boxBorder,
    required this.boxText,
    required this.boxMuted,
  });

  final RootTreeNode node;
  final int depth;
  final String? selectedId;
  final Set<int> closedGens;
  final ValueChanged<String> onSelect;
  final Color lineColor;
  final Color spouseLine;
  final Color boxBg;
  final Color boxBorder;
  final Color boxText;
  final Color boxMuted;

  @override
  Widget build(BuildContext context) {
    final collapsed = closedGens.contains(depth);
    final showKids = node.children.isNotEmpty && !collapsed;
    final hasSpouse =
        (node.spouseId ?? '').isNotEmpty && (node.spouse ?? '').trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          if (hasSpouse)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _NameBox(
                  name: node.name,
                  selected: node.id == selectedId,
                  onTap: () => onSelect(node.id),
                  bg: boxBg,
                  border: node.id == selectedId ? AppTheme.forest : boxBorder,
                  text: boxText,
                ),
                Container(
                  width: 18,
                  height: 3,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: spouseLine,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                _NameBox(
                  name: node.spouse!,
                  selected: node.spouseId == selectedId,
                  onTap: () => onSelect(node.spouseId!),
                  bg: boxBg,
                  border:
                      node.spouseId == selectedId ? AppTheme.forest : boxBorder,
                  text: boxText,
                ),
              ],
            )
          else
            _NameBox(
              name: node.name,
              selected: node.id == selectedId,
              onTap: () => onSelect(node.id),
              bg: boxBg,
              border: node.id == selectedId ? AppTheme.forest : boxBorder,
              text: boxText,
            ),
          if (showKids) ...[
            Container(width: 2, height: 20, color: lineColor),
            IntrinsicWidth(
              child: Column(
                children: [
                  Container(
                    height: 2,
                    color: node.children.length > 1 ? lineColor : null,
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final child in node.children)
                        Column(
                          children: [
                            Container(width: 2, height: 16, color: lineColor),
                            _NameNode(
                              node: child,
                              depth: depth + 1,
                              selectedId: selectedId,
                              closedGens: closedGens,
                              onSelect: onSelect,
                              lineColor: lineColor,
                              spouseLine: spouseLine,
                              boxBg: boxBg,
                              boxBorder: boxBorder,
                              boxText: boxText,
                              boxMuted: boxMuted,
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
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

class _NameBox extends StatelessWidget {
  const _NameBox({
    required this.name,
    required this.selected,
    required this.onTap,
    required this.bg,
    required this.border,
    required this.text,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final Color bg;
  final Color border;
  final Color text;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minWidth: 96, maxWidth: 148),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: border,
              width: selected ? 2 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: text,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}
