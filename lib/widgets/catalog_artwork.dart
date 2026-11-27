import '../theme/app_theme.dart';
import 'package:flutter/material.dart';

class CatalogArtwork extends StatelessWidget {
  const CatalogArtwork(
      {super.key, required this.url, this.title = '', this.child});
  final String url;
  final String title;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final valid = uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || uri.scheme == 'http');
    return Stack(fit: StackFit.expand, children: [
      if (url.startsWith('assets/series/'))
        Image.asset(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _OriginalCover(title: title),
        )
      else if (valid)
        Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _OriginalCover(title: title),
        )
      else
        _OriginalCover(title: title),
      if (child != null) child!,
    ]);
  }
}

class _OriginalCover extends StatelessWidget {
  const _OriginalCover({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final accent = _accentFor(title);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _FruitCoverPainter(accent)),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Color(0xCC0B1220),
                Color(0xF20B1220),
              ],
              stops: [0.35, 0.72, 1],
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'FRUTISERIE',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.8,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title.isEmpty ? 'Nueva historia' : title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  height: 1.05,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _accentFor(String title) {
    final normalized = title.toLowerCase();
    if (normalized.contains('banana')) return const Color(0xFFF2C94C);
    if (normalized.contains('fresa') ||
        normalized.contains('cereza') ||
        normalized.contains('rosa')) {
      return const Color(0xFFEF5B76);
    }
    if (normalized.contains('limón') ||
        normalized.contains('limon') ||
        normalized.contains('pepino') ||
        normalized.contains('brócoli') ||
        normalized.contains('brocoli') ||
        normalized.contains('aguacate')) {
      return const Color(0xFF62C68A);
    }
    if (normalized.contains('naranja') ||
        normalized.contains('zanahoria') ||
        normalized.contains('mango')) {
      return const Color(0xFFF2994A);
    }
    if (normalized.contains('coco') || normalized.contains('cocardo')) {
      return const Color(0xFFB98257);
    }
    const palette = [
      Color(0xFF7C67D8),
      Color(0xFF298B9A),
      Color(0xFFCF5F8A),
      Color(0xFF56866B),
      Color(0xFFB57735),
    ];
    final hash = title.codeUnits
        .fold<int>(0, (value, unit) => (value * 31 + unit) & 0x7fffffff);
    return palette[hash % palette.length];
  }
}

class _FruitCoverPainter extends CustomPainter {
  const _FruitCoverPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.35),
            AppColors.surface,
            const Color(0xFF101A31),
          ],
        ).createShader(bounds),
    );

    final fruit = Rect.fromCenter(
      center: Offset(size.width * 0.68, size.height * 0.42),
      width: size.width * 0.54,
      height: size.height * 0.4,
    );
    canvas.drawOval(
      fruit,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withValues(alpha: 0.65), accent],
        ).createShader(fruit),
    );

    final leaf = Path()
      ..moveTo(size.width * 0.63, size.height * 0.22)
      ..quadraticBezierTo(
        size.width * 0.76,
        size.height * 0.1,
        size.width * 0.84,
        size.height * 0.2,
      )
      ..quadraticBezierTo(
        size.width * 0.75,
        size.height * 0.29,
        size.width * 0.63,
        size.height * 0.22,
      );
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF8ED081));
    canvas.drawLine(
      Offset(size.width * 0.67, size.height * 0.28),
      Offset(size.width * 0.68, size.height * 0.2),
      Paint()
        ..color = const Color(0xFF59402F)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(size.width * 0.18, size.height * 0.24),
      size.shortestSide * 0.035,
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      Offset(size.width * 0.86, size.height * 0.55),
      size.shortestSide * 0.025,
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(_FruitCoverPainter oldDelegate) =>
      oldDelegate.accent != accent;
}
