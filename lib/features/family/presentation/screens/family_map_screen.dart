import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../../app/router.dart';
import '../../../../app/theme.dart';
import '../../../../core/mixins/family_id_reload_mixin.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/widgets/ft_branded_page.dart';
import '../../../../core/widgets/responsive.dart';
import '../../data/family_api_service.dart';
import '../../data/geocode_service.dart';
import '../../data/models/family_models.dart';
import '../providers/family_providers.dart';
import '../widgets/avatar_preview_dialog.dart';

const _markerColors = <Color>[
  Color(0xFF0EA5E9),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFF14B8A6),
];

class _MapPin {
  const _MapPin({
    required this.member,
    required this.point,
    required this.locationText,
    required this.resolvedLabel,
    required this.color,
  });

  final FamilyMember member;
  final LatLng point;
  final String locationText;
  final String resolvedLabel;
  final Color color;
}

class FamilyMapScreen extends StatefulWidget {
  const FamilyMapScreen({super.key});

  @override
  State<FamilyMapScreen> createState() => _FamilyMapScreenState();
}

class _FamilyMapScreenState extends State<FamilyMapScreen>
    with FamilyIdReloadMixin, TickerProviderStateMixin {
  final _mapController = MapController();
  final _search = TextEditingController();
  final _pageScroll = ScrollController();
  final _geocoder = GeocodeService();

  List<FamilyMember> _members = const [];
  List<_MapPin> _pins = const [];
  bool _loading = true;
  bool _geoLoading = false;
  bool _mapReady = false;
  bool _pendingFit = false;
  String? _activeId;
  String _query = '';
  AnimationController? _flyAnim;

  static const _india = LatLng(22.9734, 78.6569);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      startWatchingFamilyId(_load);
      _load();
    });
  }

  @override
  void dispose() {
    stopWatchingFamilyId();
    _flyAnim?.dispose();
    _search.dispose();
    _pageScroll.dispose();
    _mapController.dispose();
    super.dispose();
  }

  String _locationText(FamilyMember m) {
    final info = m.profileInfo;
    for (final raw in [
      m.location,
      info['location'],
      info['city'],
      info['address'],
      info['hometown'],
    ]) {
      final text = (raw ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  List<_MapPin> get _filteredPins {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _pins;
    return _pins.where((p) {
      final hay = [
        p.member.name,
        p.member.relationship ?? '',
        p.locationText,
        p.resolvedLabel,
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<FamilyMember> get _missing =>
      _members.where((m) => _locationText(m).isEmpty).toList();

  List<FamilyMember> get _withLocation =>
      _members.where((m) => _locationText(m).isNotEmpty).toList();

  List<FamilyMember> get _unresolvedLocation {
    final pinned = _pins.map((p) => p.member.id).toSet();
    return _withLocation.where((m) => !pinned.contains(m.id)).toList();
  }

  _MapPin? get _activePin {
    final id = _activeId;
    if (id == null) return null;
    for (final p in _pins) {
      if (p.member.id == id) return p;
    }
    return null;
  }

  Future<void> _load() async {
    final session = context.read<FamilySessionProvider>();
    if (session.familyId == null) await session.loadMine();
    if (!mounted) return;
    final familyId = session.familyId;
    if (familyId == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _mapReady = false;
      _pins = const [];
      _activeId = null;
      _pendingFit = false;
    });
    try {
      final res =
          await context.read<FamilyApiService>().listFamilyMembers(familyId);
      final data = res.data;
      List list = const [];
      if (data is Map && data['members'] is List) {
        list = data['members'] as List;
      } else if (data is List) {
        list = data;
      }
      final members = list
          .whereType<Map>()
          .map((e) => FamilyMember.fromJson(Map<String, dynamic>.from(e)))
          // Map: only ACTIVE members (hide inactive / removed)
          .where((m) => m.isActiveMembership)
          .toList();
      if (!mounted) return;
      setState(() {
        _members = members;
        _loading = false;
      });
      await _geocodeMembers(members);
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load family members')),
        );
      }
    }
  }

  Future<void> _geocodeMembers(List<FamilyMember> members) async {
    final withLoc = members
        .map((m) => (m, _locationText(m)))
        .where((e) => e.$2.isNotEmpty)
        .toList();
    if (withLoc.isEmpty) {
      if (mounted) {
        setState(() {
          _pins = const [];
          _geoLoading = false;
        });
      }
      return;
    }
    setState(() {
      _geoLoading = true;
      _pins = const [];
    });
    final pins = <_MapPin>[];
    for (var i = 0; i < withLoc.length; i++) {
      final member = withLoc[i].$1;
      final text = withLoc[i].$2;
      final geo = await _geocoder.geocodePlace(text);
      if (!mounted) return;
      if (geo == null) continue;
      pins.add(
        _MapPin(
          member: member,
          point: LatLng(geo.lat, geo.lng),
          locationText: text,
          resolvedLabel: geo.label,
          color: _markerColors[i % _markerColors.length],
        ),
      );
      // Show pins as they resolve so the map isn't empty until the last one.
      setState(() => _pins = List<_MapPin>.from(pins));
    }
    if (!mounted) return;
    setState(() => _geoLoading = false);
    _scheduleFitAll();
  }

  void _onMapReady() {
    _mapReady = true;
    if (_pendingFit || _pins.isNotEmpty) {
      _pendingFit = false;
      // Defer so tiles finish first frame (flutter_map #1507).
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (mounted) _fitAll(animated: false);
      });
    }
  }

  void _scheduleFitAll() {
    if (!_mapReady) {
      _pendingFit = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitAll(animated: false);
    });
  }

  void _fitAll({bool animated = true}) {
    if (_pins.isEmpty) return;
    if (!_mapReady) {
      _pendingFit = true;
      return;
    }
    try {
      if (_pins.length == 1) {
        if (animated) {
          _flyTo(_pins.first.point, 11);
        } else {
          _mapController.move(_pins.first.point, 11);
        }
        return;
      }
      final bounds = LatLngBounds.fromPoints(
        _pins.map((p) => p.point).toList(),
      );
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(48),
          maxZoom: 12,
        ),
      );
    } catch (_) {
      _pendingFit = true;
    }
  }

  Future<void> _flyTo(LatLng dest, double zoom) async {
    if (!_mapReady) {
      _pendingFit = true;
      return;
    }
    _flyAnim?.dispose();
    final start = _mapController.camera.center;
    final startZoom = _mapController.camera.zoom;
    final anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _flyAnim = anim;
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeInOut);
    void tick() {
      final t = curved.value;
      final lat = start.latitude + (dest.latitude - start.latitude) * t;
      final lng = start.longitude + (dest.longitude - start.longitude) * t;
      final z = startZoom + (zoom - startZoom) * t;
      _mapController.move(LatLng(lat, lng), z);
    }

    curved.addListener(tick);
    try {
      await anim.forward();
    } finally {
      curved.removeListener(tick);
      anim.dispose();
      if (identical(_flyAnim, anim)) _flyAnim = null;
    }
  }

  Future<void> _revealMapThen(Future<void> Function() action) async {
    if (_pageScroll.hasClients && _pageScroll.offset > 8) {
      await _pageScroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    await action();
  }

  Future<void> _focusPin(_MapPin pin, {bool revealMap = true}) async {
    if (revealMap) {
      await _revealMapThen(() async {
        setState(() => _activeId = pin.member.id);
        await _flyTo(pin.point, 12);
      });
      return;
    }
    setState(() => _activeId = pin.member.id);
    await _flyTo(pin.point, 12);
  }

  Future<void> _focusMember(FamilyMember member) async {
    for (final pin in _pins) {
      if (pin.member.id == member.id) {
        await _focusPin(pin);
        return;
      }
    }
    final text = _locationText(member);
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No location saved for ${member.name}')),
      );
      return;
    }
    setState(() => _geoLoading = true);
    final geo = await _geocoder.geocodePlace(text);
    if (!mounted) return;
    setState(() => _geoLoading = false);
    if (geo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not find "$text" on the map')),
      );
      return;
    }
    final color = _markerColors[_pins.length % _markerColors.length];
    final pin = _MapPin(
      member: member,
      point: LatLng(geo.lat, geo.lng),
      locationText: text,
      resolvedLabel: geo.label,
      color: color,
    );
    setState(() {
      _pins = [..._pins.where((p) => p.member.id != member.id), pin];
    });
    await _focusPin(pin);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<FamilySessionProvider>();
    final familyName = session.current?.name ?? 'Family';
    final showEmptyCta =
        !_loading && !_geoLoading && _pins.isEmpty && _withLocation.isEmpty;

    return FtBrandedPage(
      title: 'Family Map',
      subtitle: 'Where our roots live today',
      scenicBackground: false,
      actions: [
        TextButton.icon(
          onPressed: _pins.isEmpty ? null : _fitAll,
          icon: Icon(Icons.center_focus_strong, size: 18, color: AppTheme.forest),
          label: Text(
            'Fit all',
            style: AppTheme.body(weight: FontWeight.w700, color: AppTheme.forest),
          ),
        ),
        IconButton(
          onPressed: _load,
          icon: Icon(Icons.refresh_rounded, color: AppTheme.ink),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Track where everyone lives · $familyName',
                      style: AppTheme.body(size: 12, color: AppTheme.muted),
                    ),
                  ),
                ),
                if (session.families.length > 1)
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: session.families.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final f = session.families[i];
                        return ChoiceChip(
                          label: Text(f.name),
                          selected: session.current?.id == f.id,
                          onSelected: (_) {
                            session.selectFamily(f);
                            _load();
                          },
                        );
                      },
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide =
                          constraints.maxWidth >= Breakpoints.tablet;
                      final mapStack = Stack(
                        children: [
                          FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              initialCenter: _pins.isNotEmpty
                                  ? _pins.first.point
                                  : _india,
                              initialZoom: _pins.isNotEmpty ? 5 : 4.5,
                              onMapReady: _onMapReady,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.all &
                                    ~InteractiveFlag.rotate,
                              ),
                            ),
                            children: [
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName:
                                    'com.imt.familytree_app',
                              ),
                              MarkerLayer(
                                markers: [
                                  for (final pin in _pins)
                                    Marker(
                                      point: pin.point,
                                      width: _activeId == pin.member.id
                                          ? 48
                                          : 42,
                                      height: _activeId == pin.member.id
                                          ? 56
                                          : 50,
                                      alignment: Alignment.bottomCenter,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _focusPin(
                                          pin,
                                          revealMap: false,
                                        ),
                                        child: _PinMarker(
                                          pin: pin,
                                          active:
                                              _activeId == pin.member.id,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          if (_activePin != null)
                            Positioned(
                              left: 12,
                              right: 12,
                              bottom: 16,
                              child: _ActivePinCard(
                                pin: _activePin!,
                                onClose: () =>
                                    setState(() => _activeId = null),
                              ),
                            ),
                          if (showEmptyCta)
                            Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 320),
                                child: Material(
                                  color: AppTheme.card,
                                  elevation: 6,
                                  borderRadius: BorderRadius.circular(18),
                                  child: Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.location_on,
                                          size: 36,
                                          color: Color(0xFF0284C7),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          'Start mapping your family',
                                          textAlign: TextAlign.center,
                                          style: AppTheme.display(size: 18),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'When you add a member, enter their city. Everyone with a location appears here as a pin.',
                                          textAlign: TextAlign.center,
                                          style: AppTheme.body(
                                            size: 12,
                                            color: AppTheme.muted,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF0284C7),
                                          ),
                                          onPressed: () => context
                                              .openShell('/family/profile'),
                                          child: const Text(
                                            'Add your location',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_geoLoading)
                            const Positioned(
                              bottom: 12,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Chip(
                                  avatar: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  label: Text('Locating…'),
                                ),
                              ),
                            ),
                        ],
                      );

                      final memberPanel = <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                          child: TextField(
                            controller: _search,
                            onChanged: (v) => setState(() => _query = v),
                            decoration: InputDecoration(
                              hintText: 'Search member or city…',
                              prefixIcon: const Icon(Icons.search),
                              filled: true,
                              fillColor: AppTheme.softFill,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              Text(
                                '${_pins.length} on map',
                                style: AppTheme.body(
                                  size: 12,
                                  weight: FontWeight.w800,
                                  color: AppTheme.forest,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '· ${_members.length} members',
                                style: AppTheme.body(
                                  size: 12,
                                  color: AppTheme.muted,
                                ),
                              ),
                              if (_geoLoading) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (_filteredPins.isEmpty &&
                            _withLocation.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.location_off_outlined,
                                  size: 28,
                                  color: AppTheme.muted
                                      .withValues(alpha: 0.7),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'No locations yet',
                                  style: AppTheme.body(
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => context
                                      .openShell('/family/profile'),
                                  child: const Text(
                                    'Add location from Profile',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_filteredPins.isNotEmpty) ...[
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(12, 4, 12, 0),
                            child: Text(
                              'ON MAP (${_filteredPins.length})',
                              style: AppTheme.body(
                                size: 11,
                                weight: FontWeight.w800,
                                color: AppTheme.forest,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        ..._filteredPins.map((pin) {
                          final active = _activeId == pin.member.id;
                          final url = mediaUrl(pin.member.avatar);
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                            child: Material(
                              color: active
                                  ? AppTheme.unreadFill
                                  : AppTheme.softFill,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                onTap: () => _focusPin(pin),
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 18,
                                        backgroundColor: pin.color
                                            .withValues(alpha: 0.18),
                                        backgroundImage: url != null
                                            ? NetworkImage(url)
                                            : null,
                                        child: url == null
                                            ? Text(
                                                pin.member.name.isNotEmpty
                                                    ? pin.member.name[0]
                                                        .toUpperCase()
                                                    : '?',
                                                style: TextStyle(
                                                  fontWeight:
                                                      FontWeight.w800,
                                                  color: pin.color,
                                                ),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              pin.member.name,
                                              maxLines: 1,
                                              overflow:
                                                  TextOverflow.ellipsis,
                                              style: AppTheme.body(
                                                weight: FontWeight.w800,
                                              ),
                                            ),
                                            Text(
                                              [
                                                pin.member.relationship ??
                                                    '',
                                                pin.locationText,
                                              ]
                                                  .where((e) =>
                                                      e.trim().isNotEmpty)
                                                  .join(' · '),
                                              maxLines: 1,
                                              overflow:
                                                  TextOverflow.ellipsis,
                                              style: AppTheme.body(
                                                size: 11,
                                                color: AppTheme.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.near_me_outlined,
                                        size: 18,
                                        color: pin.color,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                        if (!_geoLoading &&
                            _unresolvedLocation.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              "COULDN'T PLACE (${_unresolvedLocation.length})",
                              style: AppTheme.body(
                                size: 11,
                                weight: FontWeight.w800,
                                color: const Color(0xFFB45309),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'Tap to retry locating them on the map',
                              style: AppTheme.body(
                                size: 11,
                                color: AppTheme.muted,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          ..._unresolvedLocation.map((m) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                onTap: () => _focusMember(m),
                                leading: Icon(
                                  Icons.refresh_rounded,
                                  color: AppTheme.forest,
                                ),
                                title: Text(
                                  m.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.body(
                                    weight: FontWeight.w700,
                                    size: 13,
                                  ),
                                ),
                                subtitle: Text(
                                  _locationText(m),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.body(
                                    size: 11,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                        if (_missing.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'MISSING LOCATION (${_missing.length})',
                              style: AppTheme.body(
                                size: 11,
                                weight: FontWeight.w800,
                                color: const Color(0xFFB45309),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          ..._missing.map((m) {
                            final color = _markerColors[
                                m.name.hashCode.abs() %
                                    _markerColors.length];
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  radius: 16,
                                  backgroundColor:
                                      color.withValues(alpha: 0.18),
                                  child: Text(
                                    m.name.isNotEmpty
                                        ? m.name[0].toUpperCase()
                                        : '?',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: color,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  m.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.body(
                                    weight: FontWeight.w700,
                                    size: 13,
                                  ),
                                ),
                                subtitle: Text(
                                  m.relationship ?? 'Member',
                                  style: AppTheme.body(
                                    size: 11,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ),
                            );
                          }),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: TextButton(
                                onPressed: () =>
                                    context.openShell('/family/profile'),
                                child: const Text(
                                  'Add your location in Profile',
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                      ];

                      if (wide) {
                        return ResponsiveSplit(
                          primary: mapStack,
                          secondary: Material(
                            color: AppTheme.card,
                            elevation: 8,
                            child: ListView(
                              padding: EdgeInsets.zero,
                              children: memberPanel,
                            ),
                          ),
                        );
                      }

                      final mapH =
                          (constraints.maxHeight * 0.42).clamp(220.0, 360.0);
                      return Scrollbar(
                        controller: _pageScroll,
                        child: CustomScrollView(
                          controller: _pageScroll,
                          slivers: [
                            SliverToBoxAdapter(
                              child: SizedBox(
                                height: mapH,
                                child: mapStack,
                              ),
                            ),
                            SliverToBoxAdapter(
                              child: Material(
                                color: AppTheme.card,
                                elevation: 8,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(18),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: memberPanel,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _ActivePinCard extends StatelessWidget {
  const _ActivePinCard({required this.pin, required this.onClose});

  final _MapPin pin;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final url = mediaUrl(pin.member.avatar);
    // Compact card (web map popup); the photo opens an image-only preview.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          color: AppTheme.card,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AvatarPreviewTap(
                  src: url,
                  name: pin.member.name,
                  child: CircleAvatar(
                    radius: 15,
                    backgroundColor: pin.color,
                    backgroundImage: url != null ? NetworkImage(url) : null,
                    child: url == null
                        ? Text(
                            pin.member.name.isNotEmpty
                                ? pin.member.name[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        pin.member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                          weight: FontWeight.w800,
                          size: 12,
                          height: 1.25,
                        ),
                      ),
                      if ((pin.member.relationship ?? '').trim().isNotEmpty)
                        Text(
                          pin.member.relationship!,
                          style: AppTheme.body(
                            size: 10,
                            color: AppTheme.muted,
                            height: 1.25,
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          pin.locationText,
                          style: AppTheme.body(
                            size: 10,
                            color: AppTheme.ink,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onClose,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PinMarker extends StatelessWidget {
  const _PinMarker({required this.pin, required this.active});

  final _MapPin pin;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final url = mediaUrl(pin.member.avatar);
    return Transform.scale(
      scale: active ? 1.12 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: pin.color, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
              image: url != null
                  ? DecorationImage(
                      image: NetworkImage(url),
                      fit: BoxFit.cover,
                    )
                  : null,
            ),
            alignment: Alignment.center,
            child: url == null
                ? Text(
                    pin.member.name.isNotEmpty
                        ? pin.member.name[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: pin.color,
                    ),
                  )
                : null,
          ),
          CustomPaint(
            size: const Size(14, 10),
            painter: _PinTipPainter(pin.color),
          ),
        ],
      ),
    );
  }
}

class _PinTipPainter extends CustomPainter {
  _PinTipPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = ui.Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PinTipPainter oldDelegate) =>
      oldDelegate.color != color;
}
