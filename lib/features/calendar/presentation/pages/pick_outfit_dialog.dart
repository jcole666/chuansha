import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/constants/category_data.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../data/models/clothing_item.dart';
import '../../../../../data/models/wear_record.dart';
import '../../../../../shared/widgets/item_image.dart';
import '../providers/wear_calendar_provider.dart';

/// 选择某一天穿了哪些衣服。
///
/// 衣服多的时候用分类、小类筛选，每件衣服下面带上自己的标签。
/// 保存按钮在请求返回前会锁住，避免连点记成两套。
class PickOutfitDialog extends ConsumerStatefulWidget {
  final DateTime date;
  final WearRecord? existing;
  final List<ClothingItem> items;

  /// 仅在记录「今天」时传入，用来把昨天的衣服填进当前选择。
  final List<WearRecord> yesterdayRecords;

  /// 保存进行中时通知外层，避免日历页再开一次记录。
  final ValueChanged<bool> onBusy;

  const PickOutfitDialog({
    super.key,
    required this.date,
    required this.items,
    required this.onBusy,
    this.existing,
    this.yesterdayRecords = const [],
  });

  @override
  ConsumerState<PickOutfitDialog> createState() => _PickOutfitDialogState();
}

class _PickOutfitDialogState extends ConsumerState<PickOutfitDialog> {
  late final TextEditingController _nameController;
  late final Set<String> _selectedIds;
  String? _category;
  String? _subCategory;
  String? _season;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _selectedIds = {...?widget.existing?.itemIds};
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  List<String> get _categories {
    final present = widget.items.map((item) => item.category).toSet();
    final ordered = <String>[
      for (final category in CategoryData.mainCategories)
        if (present.contains(category)) category,
    ];
    final extra =
        present.where((category) => !ordered.contains(category)).toList()
          ..sort();
    return [...ordered, ...extra];
  }

  List<String> get _subCategories {
    final category = _category;
    if (category == null) return const [];
    final present = widget.items
        .where((item) => item.category == category && item.subCategory != null)
        .map((item) => item.subCategory!)
        .toSet();
    final ordered = <String>[
      for (final sub in CategoryData.getSubCategories(category))
        if (present.contains(sub)) sub,
    ];
    final extra = present.where((sub) => !ordered.contains(sub)).toList()
      ..sort();
    return [...ordered, ...extra];
  }

  List<String> get _seasons {
    final present = <String>{
      for (final item in widget.items) ...item.seasonTags,
    };
    return [
      for (final season in CategoryData.seasonTags)
        if (present.contains(season)) season,
    ];
  }

  List<ClothingItem> get _visibleItems {
    return widget.items.where((item) {
      if (_category != null && item.category != _category) {
        return false;
      }
      if (_subCategory != null && item.subCategory != _subCategory) {
        return false;
      }
      if (_season != null && !item.seasonTags.contains(_season)) {
        return false;
      }
      return true;
    }).toList();
  }

  void _selectCategory(String? category) {
    setState(() {
      if (category == null || _category == category) {
        _category = null;
      } else {
        _category = category;
      }
      _subCategory = null;
    });
  }

  void _applyYesterday(WearRecord record) {
    setState(() {
      _category = null;
      _subCategory = null;
      _season = null;
      _selectedIds
        ..clear()
        ..addAll(record.itemIds);
      final name = record.name?.trim();
      if (_nameController.text.trim().isEmpty &&
          name != null &&
          name.isNotEmpty) {
        _nameController.text = name;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _selectedIds.isEmpty) return;
    _saving = true;
    setState(() {});
    widget.onBusy(true);

    final name = _nameController.text.trim();
    final itemIds = _selectedIds.toList();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final isNew = widget.existing == null;
    var ok = false;

    try {
      final notifier = ref.read(wearCalendarProvider.notifier);
      if (isNew) {
        ok = await notifier.addRecord(
          date: widget.date,
          name: name.isEmpty ? null : name,
          itemIds: itemIds,
        );
      } else {
        ok = await notifier.updateRecord(
          widget.existing!.copyWith(
            name: name.isEmpty ? null : name,
            clearName: name.isEmpty,
            itemIds: itemIds,
          ),
        );
      }
    } catch (_) {
      ok = false;
    }

    if (!mounted) {
      widget.onBusy(false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(ok ? (isNew ? '已记录穿搭' : '已保存') : '保存失败，请检查网络后重试'),
        ),
      );
      return;
    }

    if (ok) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(isNew ? '已记录穿搭' : '已保存')));
    } else {
      setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(content: Text('保存失败，请检查网络后重试')));
    }
    widget.onBusy(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = _visibleItems;
    final subs = _subCategories;
    final seasons = _seasons;
    final gridHeight = (MediaQuery.sizeOf(context).height * 0.34).clamp(
      180.0,
      320.0,
    );

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.existing == null ? '记录穿搭' : '修改穿搭'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                enabled: !_saving,
                decoration: const InputDecoration(
                  hintText: '穿搭名称（如：白天、晚上、约会，可空）',
                  isDense: true,
                ),
              ),
              if (widget.existing == null &&
                  widget.yesterdayRecords.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('从昨天接着穿', style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                _buildYesterdayChips(),
              ],
              const SizedBox(height: 10),
              _buildCategoryBar(),
              if (_category != null && subs.isNotEmpty) ...[
                const SizedBox(height: 6),
                _buildSubCategoryBar(subs),
              ],
              if (seasons.isNotEmpty) ...[
                const SizedBox(height: 6),
                _buildSeasonBar(seasons),
              ],
              const SizedBox(height: 8),
              Text(
                '已选 ${_selectedIds.length} 件 · 显示 ${visible.length} 件',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              SizedBox(height: gridHeight, child: _buildGrid(visible)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: (_saving || _selectedIds.isEmpty) ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
    );
  }

  Widget _buildYesterdayChips() {
    final records = widget.yesterdayRecords;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: records.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, index) {
          return ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.history, size: 16),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                _yesterdayLabel(records[index], index, records.length),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            onPressed: _saving ? null : () => _applyYesterday(records[index]),
          );
        },
      ),
    );
  }

  String _yesterdayLabel(WearRecord record, int index, int total) {
    if (total == 1) return '填入昨天的穿搭';
    final name = record.name?.trim();
    if (name != null && name.isNotEmpty) return '填入：$name';
    return '填入昨天第 ${index + 1} 套';
  }

  Widget _buildCategoryBar() {
    final categories = _categories;
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _FilterTag(
            label: '全部 ${widget.items.length}',
            selected: _category == null,
            onTap: () => _selectCategory(null),
          ),
          for (final category in categories)
            _FilterTag(
              label:
                  '$category ${widget.items.where((item) => item.category == category).length}',
              selected: _category == category,
              onTap: () => _selectCategory(category),
            ),
        ],
      ),
    );
  }

  Widget _buildSubCategoryBar(List<String> subs) {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _FilterTag(
            label: '全部',
            selected: _subCategory == null,
            onTap: () => setState(() => _subCategory = null),
          ),
          for (final sub in subs)
            _FilterTag(
              label: sub,
              selected: _subCategory == sub,
              onTap: () => setState(() {
                _subCategory = _subCategory == sub ? null : sub;
              }),
            ),
        ],
      ),
    );
  }

  Widget _buildSeasonBar(List<String> seasons) {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _FilterTag(
            label: '全部季节',
            selected: _season == null,
            onTap: () => setState(() => _season = null),
          ),
          for (final season in seasons)
            _FilterTag(
              label: season,
              selected: _season == season,
              onTap: () => setState(() {
                _season = _season == season ? null : season;
              }),
            ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<ClothingItem> items) {
    if (widget.items.isEmpty) {
      return Center(
        child: Text(
          '衣橱还是空的，先去添加衣服',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.textSecondaryColor),
        ),
      );
    }
    if (items.isEmpty) {
      return Center(
        child: Text(
          '没有符合这些标签的衣服',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.textSecondaryColor),
        ),
      );
    }

    return GridView.builder(
      primary: false,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.62,
      ),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        final selected = _selectedIds.contains(item.id);
        return _OutfitItemTile(
          item: item,
          tag: _tagLine(item),
          selected: selected,
          onTap: _saving
              ? null
              : () => setState(() {
                  if (!_selectedIds.remove(item.id)) {
                    _selectedIds.add(item.id);
                  }
                }),
        );
      },
    );
  }

  String _tagLine(ClothingItem item) {
    final parts = <String>[item.subCategory ?? item.category];
    if (item.seasonTags.isNotEmpty) {
      parts.add(item.seasonTags.join('/'));
    }
    if (item.occasionTags.isNotEmpty) {
      parts.add(item.occasionTags.first);
    }
    return parts.join(' · ');
  }
}

class _FilterTag extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTag({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: selected ? primary : context.subtleFillColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? Colors.white : null,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutfitItemTile extends StatelessWidget {
  final ClothingItem item;
  final String tag;
  final bool selected;
  final VoidCallback? onTap;

  const _OutfitItemTile({
    required this.item,
    required this.tag,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected ? primary : context.subtleFillColor,
                        width: selected ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: ItemImage(
                        imageUrl: item.imageUrl,
                        fit: BoxFit.cover,
                        thumbnailWidth: 240,
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          Text(
            tag,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: primary, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
