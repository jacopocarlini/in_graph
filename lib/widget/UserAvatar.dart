import 'package:flutter/material.dart';

class UserAvatar extends StatelessWidget {
  final String name;
  final Color color;
  final bool isMe;
  final double radius;

  const UserAvatar({
    super.key,
    required this.name,
    required this.color,
    this.isMe = false,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isMe ? "$name (You)" : name,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color,
            width: isMe ? 2.5 : 1.5,
          ),
          boxShadow: isMe ? [
            BoxShadow(
              color: color.withOpacity(0.3),
              blurRadius: 4,
              spreadRadius: 1,
            )
          ] : null,
        ),
        child: CircleAvatar(
          radius: radius,
          backgroundColor: color.withOpacity(0.2),
          child: Text(
            name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
            style: TextStyle(
              fontSize: radius * 0.75,
              fontWeight: isMe ? FontWeight.bold : FontWeight.normal,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}
