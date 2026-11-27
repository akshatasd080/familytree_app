import 'package:flutter/material.dart';

import '../../../../app/theme.dart';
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

  void _expandAll() => setState(() => _closedGens.clear());

  void _collapseAll() {
    setState(() {
      _closedGens
        ..clear()
        ..addAll({for (var d = 1; d < _treeDepth; d++) d});
    });
  }

  void _toggleGen(int gen) {
    setState(() {
      if (_closedGens.contains(gen)) {
        _closedGens.remove(gen);
      } else {
        _closedGens.add(gen);
      }
    });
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

  @override
  Widget build(BuildContext context) {
    final forest = _forest;
    final depth = _treeDepth;
    final genButtons = <int>[
      for (var d = 1; d < depth; d++) d,
    ];
    if (genButtons.isEmpty && depth >= 1) genButtons.add(1);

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
              crossAxisAlignment: CrossAxisAlignment.start,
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
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 20, 24, 40),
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
                              lineColor: widget.theme?.lines.parent ??
                                  const Color(0xFF64748B),
                              boxBg: widget.theme?.cardBg ?? Colors.white,
                              boxBorder: widget.theme?.cardBorder ??
                                  const Color(0xFFCBD5E1),
                              boxText: widget.theme?.cardText ??
                                  const Color(0xFF0F172A),
                              boxMuted: widget.theme?.cardMuted ??
                                  const Color(0xFF64748B),
                            ),
                        ],
                      ),
                    ),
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
  final Color boxBg;
  final Color boxBorder;
  final Color boxText;
  final Color boxMuted;

  @override
  Widget build(BuildContext context) {
    final collapsed = closedGens.contains(depth);
    final showKids = node.children.isNotEmpty && !collapsed;
    final selected = node.id == selectedId;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          _NameBox(
            name: node.name,
            spouse: node.spouse,
            selected: selected,
            onTap: () => onSelect(node.id),
            bg: boxBg,
            border: selected ? AppTheme.forest : boxBorder,
            text: boxText,
            muted: boxMuted,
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
    required this.muted,
    this.spouse,
  });

  final String name;
  final String? spouse;
  final bool selected;
  final VoidCallback onTap;
  final Color bg;
  final Color border;
  final Color text;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minWidth: 96, maxWidth: 160),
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
          child: Column(
            children: [
              Text(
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
              if ((spouse ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  '& $spouse',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
