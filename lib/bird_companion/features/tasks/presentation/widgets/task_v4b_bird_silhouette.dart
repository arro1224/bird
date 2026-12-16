import 'package:flutter/material.dart';

/// V4B 设计稿原版飞鸟剪影（100% 同源 `1209_任务模块V4B_层次审美/稿/index.html` `#bird-silhouette`，viewBox 193×186）。
class TaskV4bBirdSilhouette extends StatelessWidget {
  const TaskV4bBirdSilhouette({
    super.key,
    required this.color,
    this.width = 118,
    this.height = 114,
  });

  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: _V4bBirdSilhouettePainter(color)),
  );
}

class _V4bBirdSilhouettePainter extends CustomPainter {
  _V4bBirdSilhouettePainter(this.color);

  final Color color;

  static const _rawPath =
      'M53,21 L52,28 L57,45 L60,47 L60,43 L65,49 L68,51 L62,42 L54,25 L54,23 Z '
      'M18,6 L18,14 L19,17 L26,28 L32,34 L30,35 L26,31 L20,27 L13,20 L8,17 L8,21 '
      'L10,25 L13,29 L24,39 L22,40 L11,33 L4,30 L4,33 L6,36 L17,46 L14,46 L8,44 '
      'L6,44 L6,47 L9,51 L16,57 L12,58 L12,61 L13,63 L19,68 L20,70 L19,74 L20,76 '
      'L25,81 L25,83 L27,85 L28,85 L29,87 L28,91 L34,96 L32,99 L32,101 L38,106 '
      'L39,108 L38,112 L39,114 L44,118 L44,123 L47,126 L53,128 L54,133 L63,133 '
      'L68,132 L53,144 L43,150 L45,151 L42,153 L41,151 L38,152 L37,155 L34,154 '
      'L10,165 L7,167 L8,169 L13,170 L6,175 L5,175 L4,178 L12,178 L15,176 L17,178 '
      'L21,178 L25,176 L29,173 L35,173 L41,169 L44,169 L51,165 L56,161 L57,161 '
      'L58,159 L54,158 L59,157 L60,158 L66,157 L69,160 L77,163 L83,168 L81,170 '
      'L77,171 L76,174 L77,172 L79,173 L82,171 L84,174 L83,177 L83,179 L85,180 '
      'L84,182 L89,178 L90,175 L90,169 L88,167 L81,164 L79,162 L76,161 L76,158 '
      'L78,157 L81,158 L81,160 L95,166 L97,169 L93,172 L92,175 L98,174 L95,177 '
      'L96,179 L93,182 L96,181 L100,178 L103,172 L102,167 L100,167 L89,161 '
      'L93,158 L96,157 L100,157 L103,155 L100,155 L99,154 L91,153 L87,154 '
      'L86,153 L83,154 L80,152 L74,151 L69,151 L68,149 L69,146 L67,145 L66,141 '
      'L69,138 L71,133 L74,130 L80,127 L82,127 L83,125 L99,123 L99,122 L100,121 '
      'L106,119 L107,117 L111,116 L115,117 L113,122 L111,125 L112,127 L111,131 '
      'L112,137 L115,141 L118,143 L128,144 L131,142 L136,137 L137,137 L141,133 '
      'L145,126 L150,121 L153,119 L164,114 L181,114 L179,111 L173,108 L170,108 '
      'L166,104 L169,104 L173,102 L176,102 L178,101 L177,99 L186,91 L189,84 '
      'L187,76 L183,81 L178,92 L177,89 L178,82 L176,82 L174,84 L172,87 L170,92 '
      'L168,94 L166,89 L160,95 L156,95 L157,97 L159,98 L156,99 L152,97 L139,97 '
      'L134,99 L130,102 L124,104 L114,104 L116,104 L119,107 L120,113 L118,111 '
      'L117,111 L110,104 L101,92 L96,82 L95,76 L79,60 L77,61 L71,54 L69,53 '
      'L70,55 L68,56 L64,53 L62,55 L55,51 L56,53 L57,53 L60,56 L57,57 L36,47 '
      'L30,40 L32,38 L34,38 L40,41 L46,45 L42,37 L49,42 L51,42 L53,40 L44,27 '
      'L40,19 L34,4 L32,5 L32,13 L34,20 L41,35 L29,22 Z '
      'M19,63 L21,61 L23,61 L35,65 L58,69 L61,72 L51,74 L36,74 L50,74 L60,78 '
      'L58,79 L46,81 L47,84 L42,86 L38,87 L35,86 L31,83 L44,81 L29,81 L25,77 '
      'L25,75 L27,73 L27,71 L24,71 L20,69 Z '
      'M15,53 L17,51 L23,51 L28,54 L42,59 L45,59 L56,63 L58,66 L52,67 L51,66 '
      'L45,66 L28,62 L18,58 L16,56 Z '
      'M19,43 L21,42 L24,42 L27,43 L55,57 L57,62 L49,60 L31,54 L20,48 L18,46 Z';

  static final Path _cachedBasePath = _parsePath(_rawPath);

  static Path _parsePath(String d) {
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final token in d.split(' ')) {
      if (token.isEmpty) continue;
      if (token == 'Z') {
        path.close();
      } else if (token.startsWith('M') || token.startsWith('L')) {
        final parts = token.substring(1).split(',');
        final x = double.parse(parts[0]);
        final y = double.parse(parts[1]);
        if (token.startsWith('M')) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 193.0, size.height / 186.0);
    canvas.drawPath(
      _cachedBasePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _V4bBirdSilhouettePainter oldDelegate) =>
      oldDelegate.color != color;
}
