import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/constants/app_constants.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../data/models/clothing_item.dart';
import '../../../../../shared/widgets/empty_state.dart';
import '../../../../../shared/widgets/item_image.dart';
import '../../../../../data/models/wear_record.dart';
import '../../../calendar/presentation/providers/wear_calendar_provider.dart';
import '../../../wardrobe/presentation/providers/wardrobe_provider.dart';

/// 统计分析页面
///
/// - 穿着报告（本月 / 近一个月 / 自选区间 / 全部，含这段时间的穿着记录）
/// - 穿着频次排行
/// - 性价比分析
/// - 最常穿 / 久未穿
/// - 分类分布
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

enum _ReportSpan { month, recent, custom, all }

class _StatsPageState extends ConsumerState<StatsPage> {
  _ReportSpan _span = _ReportSpan.month;
  DateTime? _customStart;
  DateTime? _customEnd;

  @override
  void initState() {
    super.initState();
    // 本月报告依赖穿搭记录，进入页面主动加载
    Future.microtask(() {
      ref.read(wearCalendarProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(wardrobeListProvider).allItems;
    final calendar = ref.watch(wearCalendarProvider);
    final records = calendar.records;

    // 早退条件：衣服和穿搭记录都为空才显示空态
    // （衣服可能删光但穿搭记录还在，此时仍应显示本月报告）
    if (items.isEmpty && records.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('穿着统计')),
        body: const EmptyState(
          icon: Icons.insights_outlined,
          title: '还没有可统计的数据',
          subtitle: '先录入几件衣服，或记录一次穿搭\n这里就会出现你的穿着报告',
        ),
      );
    }

    // 「久未穿着」先算一次：0 件时整块隐藏，不再留一个空标题
    final longNotWorn = _longNotWorn(items);
    final now = DateTime.now();
    final range = _rangeFor(now);
    final period = range.statsOf(records);
    final history = _historyLines(period.records);
    final itemsById = {for (final item in items) item.id: item};

    return Scaffold(
      appBar: AppBar(title: const Text('穿着统计')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildMonthlyReport(
                  context,
                  period: period,
                  rangeLabel: _rangeLabel(range, now),
                  items: items,
                ),
                if (history.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _buildSectionTitle(context, '📅 穿着记录 · ${period.outfits} 套'),
                ],
              ]),
            ),
          ),
          if (history.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) =>
                      _buildHistoryLine(context, history[index], itemsById),
                  childCount: history.length,
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildSectionTitle(context, '👑 穿着最多'),
                ..._topWorn(items).map((i) => _rankRow(context, i, 'worn')),

                const SizedBox(height: 20),
                _buildSectionTitle(context, '💸 性价比最低'),
                ..._worstCpw(items).map((i) => _rankRow(context, i, 'cpw')),

                // ⏰ 久未穿着（都还在穿时给一句说明，而不是空标题 + 空列表）
                if (longNotWorn.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _buildSectionTitle(context, '⏰ 久未穿着'),
                  ...longNotWorn.map((i) => _rankRow(context, i, 'notworn')),
                ] else if (items.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _buildSectionTitle(context, '⏰ 久未穿着'),
                  Text(
                    '最近都在穿，没有闲置超过 ${AppConstants.longNotWornDays} 天的衣物',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.textSecondaryColor,
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                _buildSectionTitle(context, '📊 分类分布'),
                _buildCategoryChart(context, items),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  WearReportRange _rangeFor(DateTime now) {
    switch (_span) {
      case _ReportSpan.month:
        return WearReportRange.thisMonth(now);
      case _ReportSpan.recent:
        return WearReportRange.recentMonth(now);
      case _ReportSpan.custom:
        return WearReportRange.custom(_customStart!, _customEnd!);
      case _ReportSpan.all:
        return WearReportRange.all;
    }
  }

  String _rangeLabel(WearReportRange range, DateTime now) {
    switch (_span) {
      case _ReportSpan.month:
        return '${now.year}年${now.month}月';
      case _ReportSpan.recent:
      case _ReportSpan.custom:
        return '${_formatDay(range.start!)} – ${_formatDay(range.end!)}';
      case _ReportSpan.all:
        return '全部记录';
    }
  }

  String _formatDay(DateTime day) {
    final year = day.year == DateTime.now().year ? '' : '${day.year}年';
    return '$year${day.month}月${day.day}日';
  }

  String _chipText(_ReportSpan span) {
    switch (span) {
      case _ReportSpan.month:
        return '本月';
      case _ReportSpan.recent:
        return '近一个月';
      case _ReportSpan.custom:
        if (_customStart != null && _customEnd != null) {
          return '${_customStart!.month}/${_customStart!.day}'
              '–${_customEnd!.month}/${_customEnd!.day}';
        }
        return '自定义';
      case _ReportSpan.all:
        return '全部';
    }
  }

  String get _emptyHint {
    switch (_span) {
      case _ReportSpan.month:
        return '这个月还没有穿过衣服';
      case _ReportSpan.recent:
        return '近一个月还没有穿过衣服';
      case _ReportSpan.custom:
        return '这段时间还没有穿过衣服';
      case _ReportSpan.all:
        return '还没有穿过衣服';
    }
  }

  String get _topTitle => _span == _ReportSpan.month ? '这个月最常穿' : '最常穿';

  Future<void> _onSpanTap(_ReportSpan span) async {
    if (span == _ReportSpan.custom) {
      await _pickCustomRange();
      return;
    }
    setState(() => _span = span);
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var start = _customStart ?? DateTime(now.year, now.month, 1);
    var end = _customEnd ?? today;
    if (start.isAfter(today)) start = today;
    if (end.isAfter(today)) end = today;
    if (start.isAfter(end)) start = end;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: today,
      initialDateRange: DateTimeRange(start: start, end: end),
      helpText: '选择统计区间',
      cancelText: '取消',
      saveText: '确定',
      locale: const Locale('zh', 'CN'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _span = _ReportSpan.custom;
      _customStart = DateTime(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      );
      _customEnd = DateTime(picked.end.year, picked.end.month, picked.end.day);
    });
  }

  List<_HistoryLine> _historyLines(List<WearRecord> records) {
    final lines = <_HistoryLine>[];
    DateTime? previous;
    for (final record in records) {
      final day = DateTime(
        record.wearDate.year,
        record.wearDate.month,
        record.wearDate.day,
      );
      if (previous != day) {
        lines.add(_HistoryLine.header(day));
        previous = day;
      }
      lines.add(_HistoryLine.outfit(record));
    }
    return lines;
  }

  Widget _buildHistoryLine(
    BuildContext context,
    _HistoryLine line,
    Map<String, ClothingItem> itemsById,
  ) {
    final day = line.day;
    if (day != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(
          _dayHeading(day),
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: context.textSecondaryColor),
        ),
      );
    }

    final record = line.record!;
    final names = <String>[];
    final thumbs = <Widget>[];
    for (final id in record.itemIds) {
      final item = itemsById[id];
      names.add(item?.name ?? '已删除');
      thumbs.add(
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 40,
              height: 40,
              child: item == null
                  ? ColoredBox(
                      color: context.subtleFillColor,
                      child: const Icon(
                        Icons.close,
                        size: 16,
                        color: Colors.grey,
                      ),
                    )
                  : ItemImage(
                      imageUrl: item.imageUrl,
                      fit: BoxFit.cover,
                      thumbnailWidth: 120,
                    ),
            ),
          ),
        ),
      );
    }

    final title = (record.name == null || record.name!.trim().isEmpty)
        ? '穿搭'
        : record.name!.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: thumbs,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  names.join('、'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dayHeading(DateTime day) {
    const weeks = ['一', '二', '三', '四', '五', '六', '日'];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final prefix = day == today
        ? '今天 · '
        : day == yesterday
        ? '昨天 · '
        : '';
    final year = day.year == today.year ? '' : '${day.year}年';
    return '$prefix$year${day.month}月${day.day}日 周${weeks[day.weekday - 1]}';
  }

  /// 穿着报告卡片。区间可以是本月、近一个月、自定义或全部。
  Widget _buildMonthlyReport(
    BuildContext context, {
    required WearPeriodStats period,
    required String rangeLabel,
    required List<ClothingItem> items,
  }) {
    final theme = Theme.of(context);
    final days = period.wearDays;
    final outfits = period.outfits;
    final top = period.topItems;
    final title = _span == _ReportSpan.month ? '本月报告' : '穿着报告';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assessment, color: AppTheme.primaryColor, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              rangeLabel,
              style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final span in _ReportSpan.values)
                  ChoiceChip(
                    label: Text(_chipText(span)),
                    selected: _span == span,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _onSpanTap(span),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // 三列统计
            Row(
              children: [
                _buildMonthlyStat(
                  context,
                  icon: Icons.calendar_today,
                  value: '$days',
                  label: '穿搭天数',
                ),
                const SizedBox(width: 12),
                _buildMonthlyStat(
                  context,
                  icon: Icons.style,
                  value: '$outfits',
                  label: '记录套数',
                ),
                const SizedBox(width: 12),
                _buildMonthlyStat(
                  context,
                  icon: Icons.checkroom,
                  value: top.isEmpty ? '—' : '${top.first.value}',
                  label: '最常穿次数',
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 最常穿 Top3
            if (top.isNotEmpty) ...[
              Text(
                _topTitle,
                style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey),
              ),
              const SizedBox(height: 8),
              ...top.asMap().entries.map((e) {
                final idx = e.key;
                final id = e.value.key;
                final count = e.value.value;
                final item = items.where((i) => i.id == id).firstOrNull;
                return _buildTopItemRow(context, idx, item, count);
              }),
            ] else
              Text(
                _emptyHint,
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
              ),
          ],
        ),
      ),
    );
  }

  /// 单列统计
  Widget _buildMonthlyStat(
    BuildContext context, {
    required IconData icon,
    required String value,
    required String label,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: context.subtleFillColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: AppTheme.primaryColor),
            const SizedBox(height: 6),
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  /// 最常穿单品行（衣物被删时兜底显示"已删除衣物"）
  Widget _buildTopItemRow(
    BuildContext context,
    int index,
    ClothingItem? item,
    int count,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          // 排名
          SizedBox(
            width: 24,
            child: Text(
              '${index + 1}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: index == 0 ? const Color(0xFFFFB300) : Colors.grey,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          // 缩略图
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 36,
              height: 36,
              child: item != null
                  ? ItemImage(
                      imageUrl: item.imageUrl,
                      fit: BoxFit.cover,
                      thumbnailWidth: 150,
                    )
                  : Container(
                      color: context.subtleFillColor,
                      child: const Icon(
                        Icons.close,
                        size: 18,
                        color: Colors.grey,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          // 名称
          Expanded(
            child: Text(
              item?.name ?? '已删除衣物',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: item != null ? null : Colors.grey,
              ),
            ),
          ),
          Text(
            '穿 $count 次',
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppTheme.primaryColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  /// Top 5 穿着最多
  List<ClothingItem> _topWorn(List<ClothingItem> items) {
    final sorted = List<ClothingItem>.from(items)
      ..sort((a, b) => b.wearCount.compareTo(a.wearCount));
    return sorted.take(5).where((i) => i.wearCount > 0).toList();
  }

  /// Top 5 最贵但穿得少
  List<ClothingItem> _worstCpw(List<ClothingItem> items) {
    final withPrice = items.where((i) => i.price != null && i.price! > 0);
    final sorted = List<ClothingItem>.from(withPrice)
      ..sort((a, b) {
        final cpwA = a.wearCount > 0 ? a.price! / a.wearCount : a.price! * 100;
        final cpwB = b.wearCount > 0 ? b.price! / b.wearCount : b.price! * 100;
        return cpwB.compareTo(cpwA);
      });
    return sorted.take(5).toList();
  }

  /// 超过 [AppConstants.longNotWornDays] 天没穿过的（含「从未穿过」）
  ///
  /// 之前只是按 lastWornDate 升序取前 5 件，等于「随便挑 5 件」——
  /// 小衣橱里昨天刚穿过的衣服也会被列进「久未穿着」，名不副实。
  /// 现在先按阈值过滤（复用 ClothingItem.isLongNotWorn），再按最久未穿排序。
  List<ClothingItem> _longNotWorn(List<ClothingItem> items) {
    final filtered = items.where(
      (i) => i.isLongNotWorn(AppConstants.longNotWornDays),
    );
    final sorted = List<ClothingItem>.from(filtered)
      ..sort((a, b) {
        // 「从未穿过」（lastWornDate == null）排在最前面，其余按日期从早到晚
        final da = a.lastWornDate;
        final db = b.lastWornDate;
        if (da == null && db == null) return 0;
        if (da == null) return -1;
        if (db == null) return 1;
        return da.compareTo(db);
      });
    return sorted.take(5).toList();
  }

  Widget _rankRow(BuildContext context, ClothingItem item, String type) {
    String stat;
    Color statColor;
    switch (type) {
      case 'worn':
        stat = '穿 ${item.wearCount} 次';
        statColor = AppTheme.primaryColor;
        break;
      case 'cpw':
        final cpw = item.costPerWear;
        stat = cpw != null ? '¥${cpw.toStringAsFixed(0)}/次' : '未穿';
        statColor = Colors.red;
        break;
      case 'notworn':
        final days = item.lastWornDate != null
            ? DateTime.now().difference(item.lastWornDate!).inDays
            : 999;
        stat = item.lastWornDate != null ? '$days天未穿' : '从未穿';
        statColor = Colors.orange;
        break;
      default:
        stat = '';
        statColor = Colors.grey;
    }

    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: statColor.withValues(alpha: 0.1),
        child: Text(
          '${item.wearCount}',
          style: TextStyle(fontSize: 11, color: statColor),
        ),
      ),
      title: Text(item.name, style: Theme.of(context).textTheme.bodyMedium),
      subtitle: Text(
        item.subCategory ?? item.category,
        style: Theme.of(context).textTheme.labelSmall,
      ),
      trailing: Text(
        stat,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13,
          color: statColor,
        ),
      ),
    );
  }

  Widget _buildCategoryChart(BuildContext context, List<ClothingItem> items) {
    final counts = <String, int>{};
    for (final item in items) {
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // 简单柱状图（V2 手工画，后续可换 fl_chart）
    final maxCount = entries.isNotEmpty ? entries.first.value : 1;

    return Column(
      children: entries.map((e) {
        final ratio = e.value / maxCount;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  e.key,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Container(
                      height: 20,
                      decoration: BoxDecoration(
                        color: context.subtleFillColor,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: ratio,
                      child: Container(
                        height: 20,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 24,
                child: Text(
                  '${e.value}',
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _HistoryLine {
  final DateTime? day;
  final WearRecord? record;

  const _HistoryLine.header(this.day) : record = null;
  _HistoryLine.outfit(this.record) : day = null;
}
