import 'package:flutter/material.dart';

import '../models/lab_models.dart';

/// A status in words on its colour.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.level, this.text});

  final StatusLevel level;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final color = level.color(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: level.surface(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text ?? level.label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
