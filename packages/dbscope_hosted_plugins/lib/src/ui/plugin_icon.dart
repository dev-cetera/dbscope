import 'package:flutter/material.dart';

/// A hosted plugin's icon from its manifest, with a plain puzzle-piece
/// stand-in while it loads or if the image can't be fetched.
class PluginIcon extends StatelessWidget {
  const PluginIcon({super.key, required this.url, this.size = 28.0});
  final Uri url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = Icon(Icons.extension_outlined, size: size);
    return SizedBox.square(
      dimension: size,
      child: Image.network(
        url.toString(),
        width: size,
        height: size,
        errorBuilder: (_, _, _) => placeholder,
        loadingBuilder: (_, child, progress) => progress == null ? child : placeholder,
      ),
    );
  }
}
