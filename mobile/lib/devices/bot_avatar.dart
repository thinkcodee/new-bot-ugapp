import 'dart:convert';
import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:new_bot_mobile/devices/device.dart';
import 'package:new_bot_mobile/generated/strings.dart';

const botShapes = 12;
const botColors = [
  Color(0xfff0468c),
  Color(0xff427fef),
  Color(0xff00ad88),
  Color(0xff8054ef),
  Color(0xffff9535),
  Color(0xff15abc7),
  Color(0xffff5965),
  Color(0xff23c48e),
  Color(0xffd974bd),
  Color(0xff242427),
];

extension BotLabel on Bot {
  Color tint(Brightness brightness) => color == null
      ? switch (id) {
          'chief' =>
            brightness == Brightness.dark
                ? const Color(0xff515159)
                : const Color(0xff1e1e22),
          _ => botColors[style % botColors.length],
        }
      : Color(color!);

  String label(Strings strings) => name.isNotEmpty
      ? name
      : switch (id) {
          'chief' => strings.chief,
          _ => strings.secretary,
        };
}

class BotAvatar extends StatelessWidget {
  const BotAvatar(this.bot, {super.key, required this.size});

  final Bot bot;
  final double size;

  @override
  Widget build(BuildContext context) => bot.photo?.isNotEmpty == true
      ? ClipOval(
          child: Image.memory(
            base64Decode(bot.photo!),
            height: size,
            width: size,
            fit: BoxFit.cover,
          ),
        )
      : CustomPaint(
          size: Size.square(size),
          painter: _BotPainter(bot, CupertinoTheme.brightnessOf(context)),
        );
}

class _BotPainter extends CustomPainter {
  _BotPainter(this.bot, this.brightness);

  final Bot bot;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final isChief = bot.id == Bot.chief.id;
    final body = Paint()..color = bot.tint(brightness);
    final feet = Paint()
      ..color = brightness == Brightness.dark
          ? const Color(0xffaaaaaf)
          : const Color(0xff1e1e22);
    for (final left in [32.0, 58.0]) {
      canvas.drawRRect(
        RRect.fromLTRBR(left, 79, left + 10, 96, const Radius.circular(5)),
        feet,
      );
    }
    final glasses = bot.id == 'secretary';
    if (isChief) {
      canvas.drawRRect(
        RRect.fromLTRBR(14, 20, 86, 88, const Radius.circular(18)),
        body,
      );
      _crown(canvas);
    } else {
      _body(canvas, body);
      if (glasses) _hat(canvas);
    }
    final rims = Paint()
      ..color = const Color(0xff29242a)
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke;
    if (glasses) {
      canvas.drawLine(const Offset(24, 46), const Offset(76, 46), rims);
    }
    for (final side in [-1, 1]) {
      final center = Offset(
        50.0 +
            side *
                (isChief
                    ? 14
                    : glasses
                    ? 11
                    : 9),
        isChief ? 54 : 50,
      );
      canvas.drawCircle(
        center,
        isChief ? 11 : 8,
        Paint()..color = CupertinoColors.white,
      );
      canvas.drawCircle(
        center.translate(isChief ? 6.8 : 0, 0),
        isChief ? 7 : 4,
        Paint()..color = const Color(0xff111111),
      );
      if (glasses) canvas.drawCircle(center, 11.4, rims);
      canvas.drawOval(
        Rect.fromCenter(
          center: center.translate(side * 4, isChief ? 16 : 12),
          width: 10,
          height: 5,
        ),
        Paint()
          ..color = isChief ? const Color(0xb3ff8fa8) : const Color(0x55ffffff),
      );
    }
  }

  void _body(Canvas canvas, Paint paint) {
    const center = Offset(50, 52);
    void oval(double width, double height) {
      canvas.drawOval(
        Rect.fromCenter(center: center, width: width, height: height),
        paint,
      );
    }

    switch (bot.style % botShapes) {
      case 0:
        for (final offset in const [
          Offset(34, 36),
          Offset(66, 36),
          Offset(34, 68),
          Offset(66, 68),
          center,
        ]) {
          canvas.drawCircle(offset, 22, paint);
        }
      case 1:
        canvas.drawCircle(center, 39, paint);
      case 2:
        canvas.drawRRect(
          RRect.fromLTRBR(8, 17, 92, 87, const Radius.circular(23)),
          paint,
        );
      case 3:
        canvas.drawPath(
          Path()
            ..moveTo(50, 8)
            ..cubicTo(40, 28, 13, 42, 13, 62)
            ..cubicTo(13, 99, 87, 99, 87, 62)
            ..cubicTo(87, 42, 60, 28, 50, 8),
          paint,
        );
      case 4:
        canvas.drawPath(
          Path()
            ..moveTo(38, 20)
            ..quadraticBezierTo(50, 2, 62, 20)
            ..lineTo(91, 70)
            ..quadraticBezierTo(99, 88, 77, 88)
            ..lineTo(23, 88)
            ..quadraticBezierTo(1, 88, 9, 70)
            ..close(),
          paint,
        );
      case 5:
      case 6:
        final petals = bot.style == 5 ? 6 : 10;
        canvas.drawCircle(center, 32, paint);
        for (var index = 0; index < petals; index++) {
          final angle = index * 2 * pi / petals;
          canvas.drawCircle(
            center + Offset(cos(angle) * 26, sin(angle) * 24),
            petals == 6 ? 16 : 14,
            paint,
          );
        }
      case 7:
        oval(90, 69);
      case 8:
        canvas.drawPath(
          Path()
            ..moveTo(12, 56)
            ..lineTo(16, 15)
            ..quadraticBezierTo(18, 9, 37, 24)
            ..lineTo(63, 24)
            ..quadraticBezierTo(82, 9, 84, 15)
            ..lineTo(88, 56)
            ..close(),
          paint,
        );
        oval(80, 70);
      case 9:
        canvas.drawPath(
          Path()
            ..moveTo(12, 50)
            ..cubicTo(12, -2, 88, -2, 88, 50)
            ..lineTo(88, 78)
            ..quadraticBezierTo(88, 98, 69, 82)
            ..quadraticBezierTo(50, 98, 31, 82)
            ..quadraticBezierTo(12, 98, 12, 78)
            ..close(),
          paint,
        );
      case 10:
        canvas.drawRRect(
          RRect.fromLTRBR(12, 13, 88, 88, const Radius.circular(9)),
          paint,
        );
      case 11:
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            8,
            13,
            92,
            88,
            topLeft: const Radius.circular(42),
            topRight: const Radius.circular(42),
            bottomLeft: const Radius.circular(13),
            bottomRight: const Radius.circular(13),
          ),
          paint,
        );
    }
  }

  void _hat(Canvas canvas) {
    canvas.save();
    canvas.translate(52, 24);
    canvas.rotate(-.14);
    final hat = Path()
      ..moveTo(-12, 3)
      ..lineTo(0, -20)
      ..lineTo(12, 3)
      ..quadraticBezierTo(0, 6, -12, 3);
    canvas.drawPath(hat, Paint()..color = const Color(0xff367aff));
    canvas.drawCircle(
      const Offset(0, -19),
      3.4,
      Paint()..color = const Color(0xffff5965),
    );
    canvas.clipPath(hat);
    for (final height in [-10.0, -4.0]) {
      canvas.drawLine(
        Offset(-12, height),
        Offset(12, height),
        Paint()
          ..color = const Color(0xffffc743)
          ..strokeWidth = 2,
      );
    }
    canvas.restore();
  }

  void _crown(Canvas canvas) {
    canvas.save();
    canvas.translate(50, 25);
    canvas.rotate(-.14);
    final gold = Paint()..color = const Color(0xfff5c542);
    canvas.drawPath(
      Path()
        ..moveTo(-23, 0)
        ..lineTo(-26, -18)
        ..lineTo(-13, -7)
        ..lineTo(-13, -14)
        ..lineTo(0, -22)
        ..lineTo(13, -14)
        ..lineTo(13, -7)
        ..lineTo(26, -18)
        ..lineTo(23, 0)
        ..close(),
      gold,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(-25, -5, 25, 3, const Radius.circular(3)),
      Paint()..color = const Color(0xffe0a92a),
    );
    for (final point in const [
      Offset(-26, -18),
      Offset(-13, -14),
      Offset(0, -22),
      Offset(13, -14),
      Offset(26, -18),
    ]) {
      canvas.drawCircle(point, 4, Paint()..color = const Color(0xffff6b6b));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BotPainter oldDelegate) =>
      bot != oldDelegate.bot || brightness != oldDelegate.brightness;
}
