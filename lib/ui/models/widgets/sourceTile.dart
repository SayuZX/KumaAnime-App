import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:material_ui/material_ui.dart';

class SourceTile extends StatefulWidget {
  final VideoStream source;
  final VoidCallback onTap;
  const SourceTile({
    super.key,
    required this.source,
    required this.onTap,
  });

  @override
  State<SourceTile> createState() => _SourceTileState();
}

class _SourceTileState extends State<SourceTile> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: widget.onTap,
        splashColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        onFocusChange: (val) {
          setState(() => hovered = val);
        },
        onHover: (val) {
          setState(() => hovered = val);
        },
        borderRadius: BorderRadius.circular(15),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 100),
          padding: EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          decoration: BoxDecoration(
            color: hovered ? palette.layerAlt : palette.layer,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: hovered ? palette.accent.withAlpha(178) : Colors.transparent,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(38),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.video_library_rounded, color: palette.accent, size: 24),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.source.server,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: palette.text,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      "${widget.source.quality} ${widget.source.backup ? '• Backup' : ''}",
                      style: TextStyle(
                        fontSize: 14,
                        color: palette.textSub,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: palette.textSub),
            ],
          ),
        ),
      ),
    );
  }
}
