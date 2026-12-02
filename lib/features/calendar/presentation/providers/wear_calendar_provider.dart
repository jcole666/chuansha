import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/error_log.dart';
import '../../../../core/local_store.dart';
import '../../../../data/models/wear_record.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../wardrobe/presentation/providers/wardrobe_provider.dart';

/// 重算结果：每件衣物的累计穿着次数 + 最大穿着日期
class WearCountResult {
  final Map<String, int> counts;
  final Map<String, DateTime> lastDates;

  const WearCountResult({required this.counts, required this.lastDates});
}

/// 从穿搭记录集合重算指定衣物的穿着统计（纯函数，便于单元测试）。
///
/// 口径（用户确认）：
/// - count = 该衣物在所有穿搭记录里出现的累计次数
/// - last = 所有记录里的最大日期（天然不回退）
///
/// add/update/delete 三种变更路径最终都归结为"记录集合变化后重算"，
/// 所以这里只测这一个函数即可覆盖三条路径。
WearCountResult computeWearStats(
  List<WearRecord> records,
  Set<String> itemIds,
) {
  final counts = <String, int>{};
  final lastDates = <String, DateTime>{};
  for (final r in records) {
    for (final id in r.itemIds) {
      if (!itemIds.contains(id)) continue;
      counts[id] = (counts[id] ?? 0) + 1;
      final d = r.wearDate;
      final prev = lastDates[id];
      if (prev == null || d.isAfter(prev)) {
        lastDates[id] = d;
      }
    }
  }
  return WearCountResult(counts: counts, lastDates: lastDates);
}

/// 一段时间内的穿着统计。
class WearPeriodStats {
  /// 有穿过衣服的天数（同一天多套只算一天）
  final int wearDays;

  /// 穿搭套数
  final int outfits;

  /// 最常穿单品，按出现次数从高到低
  final List<MapEntry<String, int>> topItems;

  /// 区间内的穿搭记录，日期从新到旧
  final List<WearRecord> records;

  const WearPeriodStats({
    required this.wearDays,
    required this.outfits,
    required this.topItems,
    required this.records,
  });
}

/// 穿着报告可选的统计区间。
///
/// [start] / [end] 都包含当天，只比较年月日。两端都为空表示全部记录。
class WearReportRange {
  final DateTime? start;
  final DateTime? end;

  const WearReportRange({this.start, this.end});

  /// 全部记录
  static const all = WearReportRange();

  /// 某一天所在的自然月
  factory WearReportRange.thisMonth(DateTime now) {
    return WearReportRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month + 1, 0),
    );
  }

  /// 含今天在内往前 30 天
  factory WearReportRange.recentMonth(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return WearReportRange(
      start: today.subtract(const Duration(days: 29)),
      end: today,
    );
  }

  /// 自定义闭区间。调用方保证 [start] 不晚于 [end]。
  factory WearReportRange.custom(DateTime start, DateTime end) {
    return WearReportRange(
      start: DateTime(start.year, start.month, start.day),
      end: DateTime(end.year, end.month, end.day),
    );
  }

  WearPeriodStats statsOf(List<WearRecord> records, {int topLimit = 3}) {
    return computeWearPeriodStats(
      records,
      start: start,
      end: end,
      topLimit: topLimit,
    );
  }
}

/// 按日期区间统计穿搭。
///
/// 比较时只看年月日，所以穿着日带具体时刻也不会被区间终点漏掉。
/// [start] / [end] 任一为空表示该方向不限制。
WearPeriodStats computeWearPeriodStats(
  List<WearRecord> records, {
  DateTime? start,
  DateTime? end,
  int topLimit = 3,
}) {
  final startDay = _dateOnly(start);
  final endDay = _dateOnly(end);

  final matched = records.where((r) {
    final day = _dateOnly(r.wearDate)!;
    if (startDay != null && day.isBefore(startDay)) return false;
    if (endDay != null && day.isAfter(endDay)) return false;
    return true;
  }).toList()..sort((a, b) => b.wearDate.compareTo(a.wearDate));

  final days = matched.map((r) => _dateOnly(r.wearDate)).toSet().length;
  final counts = <String, int>{};
  for (final r in matched) {
    for (final id in r.itemIds) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  return WearPeriodStats(
    wearDays: days,
    outfits: matched.length,
    topItems: sorted.take(topLimit).toList(),
    records: matched,
  );
}

DateTime? _dateOnly(DateTime? value) {
  if (value == null) return null;
  return DateTime(value.year, value.month, value.day);
}

/// 穿搭日历状态
class WearCalendarState {
  final List<WearRecord> records;
  final bool isLoading;

  /// 当前展示的是本地缓存（网络请求失败后回退）
  final bool isOffline;

  const WearCalendarState({
    this.records = const [],
    this.isLoading = false,
    this.isOffline = false,
  });

  WearCalendarState copyWith({
    List<WearRecord>? records,
    bool? isLoading,
    bool? isOffline,
  }) {
    return WearCalendarState(
      records: records ?? this.records,
      isLoading: isLoading ?? this.isLoading,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  /// 某天是否有穿搭记录
  bool hasRecord(DateTime day) {
    return recordsFor(day).isNotEmpty;
  }

  /// 某天所有的穿搭记录（一天可多条）
  List<WearRecord> recordsFor(DateTime day) {
    final normalized = DateTime(day.year, day.month, day.day);
    return records.where((r) => _sameDay(r.wearDate, normalized)).toList();
  }

  /// 某件衣物被穿过的所有记录（按日期倒序）
  List<WearRecord> recordsForItem(String itemId) {
    return records.where((r) => r.itemIds.contains(itemId)).toList()
      ..sort((a, b) => b.wearDate.compareTo(a.wearDate));
  }

  /// 本月穿搭天数（按日期去重）
  int get wearDaysThisMonth =>
      WearReportRange.thisMonth(DateTime.now()).statsOf(records).wearDays;

  /// 本月记录套数
  int get outfitsThisMonth =>
      WearReportRange.thisMonth(DateTime.now()).statsOf(records).outfits;

  /// 本月最常穿单品 Top N（按 itemIds 出现次数）
  List<MapEntry<String, int>> mostWornItemsThisMonth({int limit = 3}) {
    return WearReportRange.thisMonth(
      DateTime.now(),
    ).statsOf(records, topLimit: limit).topItems;
  }

  static bool _sameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

/// 穿搭日历 Notifier
class WearCalendarNotifier extends StateNotifier<WearCalendarState> {
  final Ref _ref;
  WearCalendarNotifier(this._ref) : super(const WearCalendarState());

  SupabaseClient get _client => Supabase.instance.client;
  final _uuid = const Uuid();

  /// 穿着次数回写串行执行。
  ///
  /// 保存穿搭只等数据库插入，次数回写放到这条队列后面，避免用户干等
  /// 每件衣服的更新。队列保证后一次用到的是更新后的记录，不会把次数写旧。
  Future<void> _recomputeQueue = Future<void>.value();

  /// 当前用户 ID
  String? get _userId => _ref.read(currentUserIdProvider);

  /// 加载所有穿搭记录
  ///
  /// 成功时写一份本地缓存；失败时回退到缓存并标记 [WearCalendarState.isOffline]，
  /// 这样断网也能看到上次的记录，而不是日历一片空白（用户会以为记录丢了）。
  Future<void> load() async {
    final userId = _userId;
    if (userId == null) return;

    state = state.copyWith(isLoading: true);
    final cacheKey = CacheKeys.wearRecords(userId);

    try {
      final res = await _client
          .from('wear_records')
          .select()
          .eq('user_id', userId)
          .order('wear_date', ascending: false);
      final records = (res as List)
          .map((row) => WearRecord.fromJson(row as Map<String, dynamic>))
          .toList();
      state = WearCalendarState(records: records, isLoading: false);
      // 缓存写入失败不影响主流程
      await LocalStore.writeCache(
        cacheKey,
        jsonEncode(records.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      final cached = LocalStore.readCache(cacheKey);
      if (cached != null) {
        try {
          final records = (jsonDecode(cached) as List)
              .map((row) => WearRecord.fromJson(row as Map<String, dynamic>))
              .toList();
          state = state.copyWith(
            records: records,
            isLoading: false,
            isOffline: true,
          );
          return;
        } catch (_) {
          // 缓存坏了，走下面的空数据分支
        }
      }
      ErrorLog.record('加载穿搭记录', e);
      state = state.copyWith(
        // 连缓存都没有时才清空：避免残留上一个账号的穿搭记录，
        // 同时断网有缓存时走上面的回退分支，不会走到这里。
        records: const [],
        isLoading: false,
        isOffline: true,
      );
    }
  }

  /// 新增一条穿搭记录（某天穿的一套）
  ///
  /// 返回是否成功。以 insert 成功为成功；回写衣物计数失败不影响返回值
  /// （降级为警告，靠 loadItems 兜底）。
  Future<bool> addRecord({
    required DateTime date,
    String? name,
    required List<String> itemIds,
    String? note,
  }) async {
    final userId = _userId;
    if (userId == null) return false;

    final record = WearRecord(
      id: _uuid.v4(),
      userId: userId,
      wearDate: DateTime(date.year, date.month, date.day),
      name: name,
      itemIds: itemIds,
      note: note,
      createdAt: DateTime.now(),
    );
    try {
      await _client.from('wear_records').insert(record.toJson());
      state = state.copyWith(records: [...state.records, record]);
      // 次数回写不挡住保存结果，日历可以马上显示出这套穿搭
      _enqueueRecompute(itemIds);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 更新一条穿搭记录
  Future<bool> updateRecord(WearRecord updated) async {
    // 受影响衣物 = 变更前后 itemIds 的并集
    final old = state.records.where((r) => r.id == updated.id).firstOrNull;
    final affected = <String>{...?old?.itemIds, ...updated.itemIds};

    try {
      final data = updated.toJson()..remove('id');
      await _client.from('wear_records').update(data).eq('id', updated.id);
      state = state.copyWith(
        records: state.records
            .map((r) => r.id == updated.id ? updated : r)
            .toList(),
      );
      _enqueueRecompute(affected.toList());
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 删除一条穿搭记录
  Future<bool> deleteRecord(String recordId) async {
    // 受影响衣物 = 被删记录里涉及的所有衣物
    final old = state.records.where((r) => r.id == recordId).firstOrNull;
    final affected = <String>{...?old?.itemIds};

    try {
      await _client.from('wear_records').delete().eq('id', recordId);
      state = state.copyWith(
        records: state.records.where((r) => r.id != recordId).toList(),
      );
      _enqueueRecompute(affected.toList());
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 把次数回写排进队列。保存接口不必等它完成。
  void _enqueueRecompute(List<String> itemIds) {
    if (itemIds.isEmpty) return;
    // 上一次失败也不能把后面的回写丢掉
    _recomputeQueue = _recomputeQueue
        .catchError((Object _, StackTrace _) {})
        .then((_) async {
          if (!mounted) return;
          await _recomputeWearCounts(itemIds);
        });
  }

  /// 重算受影响衣物的穿着次数和上次穿着日期。
  ///
  /// 口径（用户确认）：
  /// - wear_count = 该衣物在所有穿搭记录里出现的累计次数
  /// - last_worn_date = 所有记录里的最大日期（天然不回退）
  ///
  /// 覆盖 add/update/delete 三种变更路径，保证计数与日历记录始终一致。
  Future<void> _recomputeWearCounts(List<String> itemIds) async {
    if (!mounted || itemIds.isEmpty) return;

    try {
      // 从当前内存记录重算（纯函数，见 computeWearStats）。
      // 这里读的是执行时刻的记录，所以排在后面的任务能看到刚加上的穿搭。
      final result = computeWearStats(state.records, itemIds.toSet());

      // 逐件回写 Supabase（个人衣橱数据量小，逐件可接受）
      for (final id in itemIds) {
        if (!mounted) return;
        final count = result.counts[id] ?? 0;
        final last = result.lastDates[id];
        await _client
            .from('clothing_items')
            .update({
              'wear_count': count,
              if (last != null) 'last_worn_date': last.toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', id);
      }

      if (!mounted) return;
      // 刷新衣橱内存数据，让其它 Tab 读到最新计数
      await _ref.read(wardrobeListProvider.notifier).loadItems();
    } catch (_) {
      // 回写失败不阻断主流程，计数由下次 loadItems 兜底
    }
  }
}

/// 穿搭日历 Provider
final wearCalendarProvider =
    StateNotifierProvider<WearCalendarNotifier, WearCalendarState>((ref) {
      // 监听当前用户：换账号时 provider 自动重建、状态归零，
      // 避免新账号看到上一个账号的穿搭记录（跨账号数据泄漏）。
      ref.watch(currentUserIdProvider);
      return WearCalendarNotifier(ref);
    });
