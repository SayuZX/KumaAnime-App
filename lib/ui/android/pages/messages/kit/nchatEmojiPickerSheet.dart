import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class NChatEmojiPickerSheet {
  static Future<String?> show(BuildContext context) {
    return AppBottomSheet.show<String>(
      context,
      padding: EdgeInsets.zero,
      scrollable: false,
      heightFactor: 0.6,
      child: const _NChatEmojiPickerSheet(),
    );
  }
}

class _NChatEmojiPickerSheet extends StatelessWidget {
  const _NChatEmojiPickerSheet();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) => EmojiPicker(
              onEmojiSelected: (category, emoji) {
                Navigator.of(context).pop(emoji.emoji);
              },
              config: Config(
                emojiTextStyle: TextStyle(
                  fontFamilyFallback: AppTokens.emojiFallback,
                  fontSize: 27,
                ),
                checkPlatformCompatibility: true,
                emojiViewConfig: EmojiViewConfig(
                  columns: (bounds.maxWidth / 42).floor().clamp(5, 15),
                  emojiSizeMax: 29,
                  backgroundColor: Colors.transparent,
                  gridPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  verticalSpacing: 4,
                  horizontalSpacing: 2,
                  recentsLimit: 36,
                ),
                searchViewConfig: const SearchViewConfig(
                  backgroundColor: Colors.transparent,
                ),
                categoryViewConfig: CategoryViewConfig(
                  backgroundColor: Colors.transparent,
                  indicatorColor: NChatTokens.accent,
                  iconColorSelected: NChatTokens.accent,
                ),
                bottomActionBarConfig: const BottomActionBarConfig(
                  enabled: false,
                ),
              ),
            ),
    );
  }
}
