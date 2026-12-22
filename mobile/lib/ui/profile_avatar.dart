import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../state/profile.dart';

/// Foto de perfil en círculo; sin foto, el avatar de chico o chica.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.photo, required this.gender, this.size = 92});
  final String photo, gender;
  final double size;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final emoji = Center(child: Text(avatarEmoji(gender), style: TextStyle(fontSize: size / 2)));
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, color: primary.withValues(alpha: .08)),
      foregroundDecoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: primary, width: 2)),
      child: photo.isEmpty ? emoji : Image.memory(base64Decode(photo), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => emoji),
    );
  }
}
