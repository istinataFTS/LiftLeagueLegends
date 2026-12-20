import 'package:flutter/material.dart';

/// A player's photo in a circle, or a person icon when there is none, it
/// is still loading, or it can't be fetched (offline).
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    required this.photoUrl,
    required this.size,
    required this.backgroundColor,
    required this.iconColor,
    super.key,
  });

  final String? photoUrl;
  final double size;
  final Color backgroundColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final Widget placeholder = Center(
      child: Icon(Icons.person, color: iconColor, size: size / 2),
    );
    final String? url = photoUrl;

    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: ColoredBox(
          color: backgroundColor,
          child: url == null || url.isEmpty
              ? placeholder
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  width: size,
                  height: size,
                  // Decode at the shown size, not the stored 512 px.
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  loadingBuilder:
                      (_, Widget child, ImageChunkEvent? progress) =>
                          progress == null ? child : placeholder,
                  errorBuilder: (_, Object error, StackTrace? stack) =>
                      placeholder,
                ),
        ),
      ),
    );
  }
}
