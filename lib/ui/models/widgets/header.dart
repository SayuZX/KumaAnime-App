import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/search.dart';
import 'package:material_ui/material_ui.dart';

Container buildHeader(String title, BuildContext context,
    {void Function()? afterNavigation}) {
  return Container(
    padding: const EdgeInsets.only(left: 20, top: 10, right: 20, bottom: 20),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
            child: Text(title,
                style: AppTypography.display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis)),
        IconButton(
          tooltip: AppLocalizations.of(context).navSearch,
          onPressed: () {
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (context) => const Search()))
                .then((val) {
              if (afterNavigation != null) afterNavigation();
            });
          },
          icon: Icon(
            Icons.search_rounded,
            color: AppTokens.text,
            size: 24,
          ),
        ),
      ],
    ),
  );
}
