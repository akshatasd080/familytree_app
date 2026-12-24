import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme.dart';

class MediaPhotoCarousel extends StatefulWidget {
  const MediaPhotoCarousel({
    super.key,
    required this.urls,
    this.fit = BoxFit.contain,
    this.onTap,
    this.onDoubleTap,
    this.compact = false,
  });

  final List<String> urls;
  final BoxFit fit;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool compact;

  @override
  State<MediaPhotoCarousel> createState() => _MediaPhotoCarouselState();
}

class _MediaPhotoCarouselState extends State<MediaPhotoCarousel> {
  late final PageController _controller;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
  }

  @override
  void didUpdateWidget(covariant MediaPhotoCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.urls.join('|') != widget.urls.join('|')) {
      _index = 0;
      if (_controller.hasClients) _controller.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    if (urls.isEmpty) return const SizedBox.shrink();
    if (urls.length == 1) {
      return _PhotoFrame(
        url: urls.first,
        fit: widget.fit,
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        compact: widget.compact,
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        PageView.builder(
          controller: _controller,
          itemCount: urls.length,
          onPageChanged: (value) => setState(() => _index = value),
          itemBuilder: (_, i) => _PhotoFrame(
            url: urls[i],
            fit: widget.fit,
            onTap: widget.onTap,
            onDoubleTap: widget.onDoubleTap,
            compact: widget.compact,
          ),
        ),
        Positioned(
          top: widget.compact ? 6 : 10,
          right: widget.compact ? 6 : 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${_index + 1} / ${urls.length}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (!widget.compact) ...[
          Positioned(
            left: 8,
            child: _NavButton(
              icon: Icons.chevron_left_rounded,
              onPressed: () {
                final next = (_index - 1 + urls.length) % urls.length;
                _controller.animateToPage(
                  next,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                );
              },
            ),
          ),
          Positioned(
            right: 8,
            child: _NavButton(
              icon: Icons.chevron_right_rounded,
              onPressed: () {
                final next = (_index + 1) % urls.length;
                _controller.animateToPage(
                  next,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                );
              },
            ),
          ),
          Positioned(
            bottom: 10,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < urls.length; i++)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _index
                          ? AppTheme.forest
                          : Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PhotoFrame extends StatelessWidget {
  const _PhotoFrame({
    required this.url,
    required this.fit,
    required this.compact,
    this.onTap,
    this.onDoubleTap,
  });

  final String url;
  final BoxFit fit;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: ColoredBox(
        color: AppTheme.softFill,
        child: CachedNetworkImage(
          imageUrl: url,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          placeholder: (_, _) => Center(
            child: SizedBox(
              width: compact ? 16 : 22,
              height: compact ? 16 : 22,
              child: const CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          errorWidget: (_, _, _) => Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: AppTheme.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 22, color: AppTheme.ink),
        ),
      ),
    );
  }
}
