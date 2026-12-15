import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Round brand badge for Facebook / Instagram / LinkedIn
/// (same colours as the web profile + tree profile dialog).
class SocialBadge extends StatelessWidget {
  const SocialBadge({
    super.key,
    required this.network,
    this.size = 24,
    this.url,
    this.label,
  });

  /// `facebook`, `instagram` or `linkedin`.
  final String network;
  final double size;

  /// When set the badge opens this link in the browser / native app.
  final String? url;
  final String? label;

  static Future<void> open(BuildContext context, String url, String label) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Could not open $label link')),
      );
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Could not open $label link')),
        );
      }
    } catch (_) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Could not open $label link')),
      );
    }
  }

  static String labelOf(String network) {
    switch (network) {
      case 'facebook':
        return 'Facebook';
      case 'instagram':
        return 'Instagram';
      default:
        return 'LinkedIn';
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = label ?? labelOf(network);
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: network == 'facebook'
            ? const Color(0xFF1877F2)
            : network == 'linkedin'
                ? const Color(0xFF0A66C2)
                : null,
        gradient: network == 'instagram'
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF58529),
                  Color(0xFFDD2A7B),
                  Color(0xFF8134AF),
                ],
              )
            : null,
        boxShadow: url != null
            ? const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
        border: url != null ? Border.all(color: Colors.white, width: 1.5) : null,
      ),
      child: _glyph(size * 0.52),
    );
    if (url == null) return badge;
    return Semantics(
      button: true,
      label: 'Open $title profile',
      child: Tooltip(
        message: 'Open $title profile',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => open(context, url!, title),
          child: badge,
        ),
      ),
    );
  }

  Widget _glyph(double s) {
    switch (network) {
      case 'facebook':
        return Text(
          'f',
          style: TextStyle(
            color: Colors.white,
            fontSize: s * 1.35,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        );
      case 'linkedin':
        return Text(
          'in',
          style: TextStyle(
            color: Colors.white,
            fontSize: s * 1.05,
            fontWeight: FontWeight.w900,
            height: 1,
            letterSpacing: -0.5,
          ),
        );
      default:
        return SizedBox(
          width: s,
          height: s,
          child: CustomPaint(painter: _InstagramGlyphPainter()),
        );
    }
  }
}

class _InstagramGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.11;
    final rect = Rect.fromLTWH(
      stroke.strokeWidth / 2,
      stroke.strokeWidth / 2,
      size.width - stroke.strokeWidth,
      size.height - stroke.strokeWidth,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.3)),
      stroke,
    );
    canvas.drawCircle(
      size.center(Offset.zero),
      size.width * 0.22,
      stroke,
    );
    canvas.drawCircle(
      Offset(size.width * 0.74, size.height * 0.26),
      size.width * 0.055,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
