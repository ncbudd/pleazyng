import 'package:flutter/material.dart';

import '../widgets/fold_browser.dart';
import '../models/catalog/catalog_item.dart';
import '../screens/catalog_item_detail_screen.dart';

/// Open a catalog item (Explore tab tap sink, routed here by the catalog
/// branches in `navigateToMediaItem` / `navigateToMediaItemDetails`).
///
/// Resolve the catalog identity inside one route. A match uses the normal
/// library title page, including its watch-state result and Back handling.
Future<void> navigateToCatalogItem(BuildContext context, CatalogItem item, {VoidCallback? onRefresh}) async {
  final changed = await FoldBrowserScope.detailNavigator(
    context,
  ).push<bool>(MaterialPageRoute<bool>(builder: (_) => CatalogItemDetailScreen(item: item)));
  if (changed == true && context.mounted) onRefresh?.call();
}
