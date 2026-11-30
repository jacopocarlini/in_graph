import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'dart:math';
import 'package:flutter/material.dart';

class SupabaseService {
  static const String supabaseUrl = 'https://gprbutmjpxgupofuqxez.supabase.co';
  static const String supabaseKey = 'sb_publishable_UZyhgUGZgwmvCLDsKGhF-g_-TbNlhmg';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: supabaseKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;

  static User? get currentUser => client.auth.currentUser;

  static Future<AuthResponse> signIn(String email, String password) async {
    return await client.auth.signInWithPassword(email: email, password: password);
  }

  static Future<AuthResponse> signUp(String email, String password) async {
    return await client.auth.signUp(email: email, password: password);
  }

  static Future<void> signOut() async {
    await client.auth.signOut();
  }

  static Future<bool> isProUser() async {
    final user = currentUser;
    if (user == null) return false;
    
    try {
      final response = await client
          .from('profiles')
          .select('is_pro')
          .eq('id', user.id)
          .single();
      return response['is_pro'] == true;
    } catch (e) {
      return false;
    }
  }
}

class UserPresence {
  final String id;
  final String name;
  final Color color;
  final Offset position;

  UserPresence({
    required this.id,
    required this.name,
    required this.color,
    this.position = Offset.zero,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color.toARGB32(),
    'x': position.dx,
    'y': position.dy,
  };

  factory UserPresence.fromJson(Map<String, dynamic> json) => UserPresence(
    id: json['id']?.toString() ?? 'unknown',
    name: json['name']?.toString() ?? 'Unknown User',
    color: Color((json['color'] as num?)?.toInt() ?? 0xFF000000),
    position: Offset(
      (json['x'] as num?)?.toDouble() ?? 0.0,
      (json['y'] as num?)?.toDouble() ?? 0.0,
    ),
  );
}

class CollaborationManager {
  static final String myId = const Uuid().v4();
  static final String myName = _generateRandomName();
  static final Color myColor = _generateRandomColor();

  static String _generateRandomName() {
    final names = ['Archimede', 'Leonardo', 'Tesla', 'Galileo', 'Newton', 'Einstein', 'Curie', 'Hypatia'];
    return names[Random().nextInt(names.length)] + ' ' + (Random().nextInt(900) + 100).toString();
  }

  static Color _generateRandomColor() {
    final colors = [Colors.red, Colors.blue, Colors.green, Colors.orange, Colors.purple, Colors.pink, Colors.teal, Colors.indigo];
    return colors[Random().nextInt(colors.length)];
  }
}
