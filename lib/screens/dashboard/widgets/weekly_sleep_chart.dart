import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../models/dashboard_data.dart';
import '../../../../services/api_service.dart';
import '../../../../theme/colors.dart';
import '../../../../utils/time_formatter.dart';
import '../../../../widgets/glass_card.dart';

enum SleepPeriodFilter { weekly, monthly }

enum SleepChartView { schedule, trend, duration }

typedef SleepRangeLoader = Future<List<WeeklySleepItem>> Function(
  String startDate,
  String endDate,
);

class WeeklySleepChart extends StatefulWidget {
  final List<WeeklySleepItem> weeklyData;
  final String? targetBedtime;
  final String? latestCutoff;
  final SleepRangeLoader? onFetchRange;
  final ValueChanged<String>? onOpenDayDetails;

  const WeeklySleepChart({
    super.key,
    required this.weeklyData,
    this.targetBedtime,
    this.latestCutoff,
    this.onFetchRange,
    this.onOpenDayDetails,
  });

  @override
  State<WeeklySleepChart> createState() => _WeeklySleepChartState();
}

class _WeeklySleepChartState extends State<WeeklySleepChart> {
  SleepPeriodFilter _periodFilter = SleepPeriodFilter.weekly;
  SleepChartView _currentView = SleepChartView.schedule;
  int _periodOffset = 0; // 0 = current week/month, -1 = previous, etc.
  int? _selectedDayIndex;
  bool _showHistoryList = false;

  bool _isLoadingRange = false;
  String? _rangeError;
  final Map<String, List<WeeklySleepItem>> _rangeCache = {};
  ApiService? _fallbackApiService;

  @override
  void initState() {
    super.initState();
    _selectDefaultDay(widget.weeklyData);
  }

  @override
  void didUpdateWidget(covariant WeeklySleepChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weeklyData != widget.weeklyData) {
      _rangeCache.clear();
      if (_periodFilter == SleepPeriodFilter.weekly && _periodOffset == 0) {
        _selectDefaultDay(widget.weeklyData);
      } else {
        _loadActiveRange(force: true);
      }
    }
  }

  DateTime get _anchorDate {
    if (widget.weeklyData.isNotEmpty) {
      final parsed = DateTime.tryParse(widget.weeklyData.last.date);
      if (parsed != null) {
        return DateTime(parsed.year, parsed.month, parsed.day);
      }
    }
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  ({DateTime start, DateTime end, String startStr, String endStr, String label})
      get _activeRange {
    final anchor = _anchorDate;
    if (_periodFilter == SleepPeriodFilter.weekly) {
      final end = anchor.add(Duration(days: _periodOffset * 7));
      final start = end.subtract(const Duration(days: 6));
      final startStr = DateFormat('yyyy-MM-dd').format(start);
      final endStr = DateFormat('yyyy-MM-dd').format(end);
      final label = start.month == end.month
          ? '${DateFormat('MMM d').format(start)}–${DateFormat('d').format(end)}'
          : '${DateFormat('MMM d').format(start)} – ${DateFormat('MMM d').format(end)}';
      return (
        start: start,
        end: end,
        startStr: startStr,
        endStr: endStr,
        label: label,
      );
    } else {
      final monthStart = DateTime(anchor.year, anchor.month + _periodOffset, 1);
      final monthEnd = DateTime(monthStart.year, monthStart.month + 1, 0);
      return (
        start: monthStart,
        end: monthEnd,
        startStr: DateFormat('yyyy-MM-dd').format(monthStart),
        endStr: DateFormat('yyyy-MM-dd').format(monthEnd),
        label: DateFormat('MMMM yyyy').format(monthStart),
      );
    }
  }

  List<WeeklySleepItem> get _activeData {
    if (_periodFilter == SleepPeriodFilter.weekly && _periodOffset == 0) {
      return widget.weeklyData;
    }
    final range = _activeRange;
    final key = '${range.startStr}:${range.endStr}';
    return _rangeCache[key] ?? const [];
  }

  void _selectDefaultDay(List<WeeklySleepItem> items) {
    if (items.isEmpty) {
      _selectedDayIndex = null;
      return;
    }
    // Prefer the most recent day with recorded bedtime/wake/hours
    for (int i = items.length - 1; i >= 0; i--) {
      final item = items[i];
      if (item.bedtime != null || item.wakeTime != null || item.sleepHours != null) {
        _selectedDayIndex = i;
        return;
      }
    }
    _selectedDayIndex = items.length - 1;
  }

  Future<void> _loadActiveRange({bool force = false}) async {
    if (_periodFilter == SleepPeriodFilter.weekly && _periodOffset == 0) {
      setState(() {
        _isLoadingRange = false;
        _rangeError = null;
        _selectDefaultDay(widget.weeklyData);
      });
      return;
    }

    final range = _activeRange;
    final key = '${range.startStr}:${range.endStr}';

    if (!force && _rangeCache.containsKey(key)) {
      setState(() {
        _isLoadingRange = false;
        _rangeError = null;
        _selectDefaultDay(_rangeCache[key]!);
      });
      return;
    }

    setState(() {
      _isLoadingRange = true;
      _rangeError = null;
    });

    try {
      final List<WeeklySleepItem> items;
      if (widget.onFetchRange != null) {
        items = await widget.onFetchRange!(range.startStr, range.endStr);
      } else {
        _fallbackApiService ??= ApiService();
        final res = await _fallbackApiService!.getSleepCalendar(
          startDate: range.startStr,
          endDate: range.endStr,
        );
        items = res.days.map(WeeklySleepItem.fromCalendarDay).toList();
      }

      if (!mounted) return;
      final currentRange = _activeRange;
      final currentKey = '${currentRange.startStr}:${currentRange.endStr}';
      _rangeCache[key] = items;

      if (currentKey == key) {
        setState(() {
          _isLoadingRange = false;
          _rangeError = null;
          _selectDefaultDay(items);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingRange = false;
        _rangeError = 'Could not load ${range.label} sleep history';
      });
    }
  }

  void _setPeriodFilter(SleepPeriodFilter filter) {
    if (_periodFilter == filter) return;
    setState(() {
      _periodFilter = filter;
      _periodOffset = 0;
      _rangeError = null;
    });
    _loadActiveRange();
  }

  void _stepPeriod(int delta) {
    if (delta > 0 && _periodOffset >= 0) return;
    setState(() {
      _periodOffset = (_periodOffset + delta).clamp(-36, 0);
      _rangeError = null;
    });
    _loadActiveRange();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _activeData;
    final range = _activeRange;

    final targetStr = widget.targetBedtime ?? '02:00';
    final cutoffStr = widget.latestCutoff ?? '02:45';
    final targetParsed = TimeFormatter.parseTime(targetStr);
    final cutoffParsed = TimeFormatter.parseTime(cutoffStr);
    final targetMins = targetParsed != null
        ? TimeFormatter.toMinutesPastNoon(targetParsed.hour, targetParsed.minute)
        : 840;
    final cutoffMins = cutoffParsed != null
        ? TimeFormatter.toMinutesPastNoon(cutoffParsed.hour, cutoffParsed.minute)
        : 885;

    final stats = _computeStats(data, cutoffMins);

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Title + Weekly/Monthly Period Filter
          Row(
            children: [
              const Icon(Icons.nights_stay_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'SLEEP & WAKE TRENDS',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              _buildSegmentedPill<SleepPeriodFilter>(
                value: _periodFilter,
                options: const [
                  (SleepPeriodFilter.weekly, 'Weekly'),
                  (SleepPeriodFilter.monthly, 'Monthly'),
                ],
                onChanged: _setPeriodFilter,
                activeColor: AppColors.primary,
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Row 2: Period Date Navigator (< Dec 7-13 >) + Chart View Toggle (Schedule / Trend / Duration)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildPeriodNavigator(range.label),
              const SizedBox(width: 6),
              _buildSegmentedPill<SleepChartView>(
                value: _currentView,
                options: const [
                  (SleepChartView.schedule, 'Schedule'),
                  (SleepChartView.trend, 'Trend'),
                  (SleepChartView.duration, 'Duration'),
                ],
                onChanged: (view) => setState(() => _currentView = view),
                activeColor: AppColors.primary,
              ),
            ],
          ),

          const SizedBox(height: 14),

          if (_isLoadingRange)
            _buildLoadingPlaceholder()
          else if (_rangeError != null)
            _buildErrorPlaceholder()
          else if (data.isEmpty || stats.trackedCount == 0)
            _buildEmptyPlaceholder(range.label)
          else ...[
            // Row 3: Trend KPI Summary Strip
            _buildTrendSummaryStrip(stats),
            const SizedBox(height: 14),

            // Active Chart Visualization
            if (_currentView == SleepChartView.schedule)
              _buildScheduleChart(
                context: context,
                data: data,
                stats: stats,
                targetMins: targetMins,
                cutoffMins: cutoffMins,
                targetStr: targetStr,
                cutoffStr: cutoffStr,
              )
            else if (_currentView == SleepChartView.trend)
              _buildTrendLineChart(
                context: context,
                data: data,
                stats: stats,
                targetMins: targetMins,
                cutoffMins: cutoffMins,
                targetStr: targetStr,
              )
            else
              _buildDurationChart(context, data, stats),

            const SizedBox(height: 10),

            // Concise Trend Callout
            _buildTrendInsightBanner(stats, targetMins),

            const SizedBox(height: 12),

            // Selected Night Detail Card
            if (_selectedDayIndex != null && _selectedDayIndex! < data.length)
              _buildDayDetailCard(data[_selectedDayIndex!], cutoffMins),

            const SizedBox(height: 8),

            // Collapsible History Table
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showHistoryList = !_showHistoryList),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _showHistoryList
                          ? 'Hide Daily History Table'
                          : (_periodFilter == SleepPeriodFilter.weekly
                              ? 'View 7-Day History Table'
                              : 'View Monthly History Table'),
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(
                      _showHistoryList ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),

            if (_showHistoryList) ...[
              const SizedBox(height: 8),
              _buildHistoryTable(data, cutoffMins),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildPeriodNavigator(String label) {
    final canGoForward = _periodOffset < 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: _isLoadingRange ? null : () => _stepPeriod(-1),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.chevron_left_rounded, size: 15, color: AppColors.textPrimary),
            ),
          ),
          GestureDetector(
            onTap: _periodOffset != 0 && !_isLoadingRange
                ? () {
                    setState(() => _periodOffset = 0);
                    _loadActiveRange();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: canGoForward && !_isLoadingRange ? () => _stepPeriod(1) : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: canGoForward ? AppColors.textPrimary : AppColors.textTertiary.withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedPill<T>({
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
    required Color activeColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final isSelected = opt.$1 == value;
          return GestureDetector(
            onTap: () => onChanged(opt.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: isSelected ? activeColor : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                opt.$2,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.black : AppColors.textSecondary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTrendSummaryStrip(_SleepTrendStats stats) {
    final avgBedStr = stats.avgBedMin != null
        ? TimeFormatter.formatMinutesPastNoon(stats.avgBedMin!)
        : '--';
    final avgWakeStr = stats.avgWakeMin != null
        ? TimeFormatter.formatMinutesPastNoon(stats.avgWakeMin!)
        : '--';
    final avgSleepStr = stats.avgSleepHours != null
        ? TimeFormatter.formatDurationMinutes((stats.avgSleepHours! * 60).round())
        : '--';

    // Bedtime delta badge
    String bedSub = stats.bedtimeStdDevMins != null ? '±${stats.bedtimeStdDevMins}m var' : 'No trend';
    Color bedSubColor = AppColors.textTertiary;
    if (stats.bedtimeDeltaMins != null) {
      final d = stats.bedtimeDeltaMins!;
      if (d <= -8) {
        bedSub = '↓ ${d.abs()}m earlier';
        bedSubColor = AppColors.success;
      } else if (d >= 8) {
        bedSub = '↑ ${d}m later';
        bedSubColor = AppColors.danger;
      } else {
        bedSub = '→ Steady';
        bedSubColor = AppColors.primary;
      }
    }

    // Wake delta / consistency sublabel
    String wakeSub = stats.wakeStdDevMins != null ? '±${stats.wakeStdDevMins}m var' : 'Consistent';
    Color wakeSubColor = AppColors.textTertiary;
    if (stats.wakeDeltaMins != null && stats.wakeDeltaMins!.abs() >= 10) {
      final d = stats.wakeDeltaMins!;
      wakeSub = d < 0 ? '↓ ${d.abs()}m earlier' : '↑ ${d}m later';
      wakeSubColor = AppColors.momWarm;
    }

    final onTimeStr = stats.bedCount > 0
        ? '${stats.onTimeCount}/${stats.bedCount} on time'
        : '${stats.trackedCount} nights';
    final onTimeColor = stats.bedCount > 0 && (stats.onTimeCount / stats.bedCount) >= 0.7
        ? AppColors.success
        : AppColors.textSecondary;

    return Row(
      children: [
        Expanded(
          child: _buildSummaryStatCard(
            label: 'AVG BEDTIME',
            value: avgBedStr,
            sublabel: bedSub,
            subColor: bedSubColor,
            accent: AppColors.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildSummaryStatCard(
            label: 'AVG WAKE',
            value: avgWakeStr,
            sublabel: wakeSub,
            subColor: wakeSubColor,
            accent: AppColors.momWarm,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildSummaryStatCard(
            label: 'AVG SLEEP',
            value: avgSleepStr,
            sublabel: onTimeStr,
            subColor: onTimeColor,
            accent: AppColors.sleepLight,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryStatCard({
    required String label,
    required String value,
    required String sublabel,
    required Color subColor,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textTertiary,
                    letterSpacing: 0.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: subColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  /// Floating Bedtime-to-Wake-Time bars + Y-axis hour grid + rolling bedtime trend overlay
  Widget _buildScheduleChart({
    required BuildContext context,
    required List<WeeklySleepItem> data,
    required _SleepTrendStats stats,
    required int targetMins,
    required int cutoffMins,
    required String targetStr,
    required String cutoffStr,
  }) {
    final bounds = _computeTimeBounds(data, targetMins, cutoffMins);
    final windowStart = bounds.start;
    final windowEnd = bounds.end;
    final totalSpan = (windowEnd - windowStart).clamp(360, 1440);
    const chartHeight = 186.0;
    const yAxisWidth = 36.0;

    final targetOffset = ((targetMins - windowStart) / totalSpan).clamp(0.0, 1.0) * chartHeight;
    final cutoffOffset = ((cutoffMins - windowStart) / totalSpan).clamp(0.0, 1.0) * chartHeight;
    final isMonthly = data.length > 10;

    // Build 2-hour or 3-hour Y-axis ticks cleanly aligned to bounds
    final stepMins = bounds.step;
    final ticks = <int>[];
    for (int t = windowStart; t <= windowEnd; t += stepMins) {
      ticks.add(t);
    }

    return Column(
      children: [
        // Legend Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  _buildDot(AppColors.primary, 'On Time'),
                  _buildDot(AppColors.danger, 'Late (> ${TimeFormatter.formatTime(cutoffStr)})'),
                  _buildLineLegend(AppColors.sleepLight, 'Bed Trend'),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '🎯 ${TimeFormatter.formatTime(targetStr)}',
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        SizedBox(
          height: chartHeight + 34,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left Y-axis Time Labels
              SizedBox(
                width: yAxisWidth,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 34),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: ticks.map((t) {
                      final ratio = ((t - windowStart) / totalSpan).clamp(0.0, 1.0);
                      final top = (ratio * chartHeight - 6).clamp(0.0, chartHeight - 12);
                      return Positioned(
                        top: top,
                        left: 0,
                        right: 4,
                        child: Text(
                          TimeFormatter.formatMinutesPastNoon(t, compact: true),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),

              // Main Schedule Plot + X-Axis
              Expanded(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Horizontal Hour Grid Lines
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: chartHeight,
                      child: Stack(
                        children: ticks.map((t) {
                          final ratio = ((t - windowStart) / totalSpan).clamp(0.0, 1.0);
                          return Positioned(
                            top: ratio * chartHeight,
                            left: 0,
                            right: 0,
                            child: Container(
                              height: 1,
                              color: AppColors.border.withValues(alpha: 0.3),
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                    // Target Bedtime Reference Line
                    Positioned(
                      left: 0,
                      right: 0,
                      top: targetOffset,
                      child: CustomPaint(
                        size: const Size(double.infinity, 1.5),
                        painter: _DashedLinePainter(
                          color: AppColors.primary.withValues(alpha: 0.65),
                        ),
                      ),
                    ),

                    // Latest Cutoff Reference Line
                    Positioned(
                      left: 0,
                      right: 0,
                      top: cutoffOffset,
                      child: CustomPaint(
                        size: const Size(double.infinity, 1.5),
                        painter: _DashedLinePainter(
                          color: AppColors.danger.withValues(alpha: 0.55),
                        ),
                      ),
                    ),

                    // Floating Day Columns
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: chartHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: List.generate(data.length, (idx) {
                          final item = data[idx];
                          final isSelected = _selectedDayIndex == idx;

                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selectedDayIndex = idx),
                              child: _buildDayColumn(
                                item: item,
                                windowStart: windowStart,
                                totalSpan: totalSpan,
                                chartHeight: chartHeight,
                                isSelected: isSelected,
                                cutoffMins: cutoffMins,
                                isCompact: isMonthly,
                              ),
                            ),
                          );
                        }),
                      ),
                    ),

                    // Rolling Bedtime Trend Line Overlay
                    if (stats.rollingBedTrend.length >= 2)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: chartHeight,
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _BedtimeTrendOverlayPainter(
                              totalColumns: data.length,
                              rollingTrend: stats.rollingBedTrend,
                              windowStart: windowStart,
                              totalSpan: totalSpan,
                            ),
                          ),
                        ),
                      ),

                    // X-Axis Day Labels
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 30,
                      child: isMonthly
                          ? _buildMonthlyXAxis(data)
                          : _buildWeeklyXAxis(data),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWeeklyXAxis(List<WeeklySleepItem> data) {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return Row(
      children: List.generate(data.length, (idx) {
        final item = data[idx];
        final isSelected = _selectedDayIndex == idx;
        final dt = DateTime.tryParse(item.date);
        final dayStr = dt != null ? DateFormat('E').format(dt) : '';
        final dateStr = dt != null ? DateFormat('d').format(dt) : '';
        final isToday = item.date == todayStr;

        return Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _selectedDayIndex = idx),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  isToday ? 'Today' : dayStr,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isSelected || isToday ? FontWeight.w800 : FontWeight.w500,
                    color: isSelected
                        ? AppColors.primary
                        : (isToday ? AppColors.textPrimary : AppColors.textTertiary),
                  ),
                ),
                Text(
                  dateStr,
                  style: TextStyle(
                    fontSize: 9,
                    color: isSelected ? AppColors.primary : AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildMonthlyXAxis(List<WeeklySleepItem> data) {
    return Row(
      children: List.generate(data.length, (idx) {
        final item = data[idx];
        final dt = DateTime.tryParse(item.date);
        final dayNum = dt?.day ?? (idx + 1);
        final isSelected = _selectedDayIndex == idx;
        final showLabel = dayNum == 1 ||
            dayNum == 5 ||
            dayNum == 10 ||
            dayNum == 15 ||
            dayNum == 20 ||
            dayNum == 25 ||
            idx == data.length - 1 ||
            isSelected;

        return Expanded(
          child: Center(
            child: showLabel
                ? Text(
                    '$dayNum',
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                      color: isSelected ? AppColors.primary : AppColors.textTertiary,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        );
      }),
    );
  }

  Widget _buildDayColumn({
    required WeeklySleepItem item,
    required int windowStart,
    required int totalSpan,
    required double chartHeight,
    required bool isSelected,
    required int cutoffMins,
    required bool isCompact,
  }) {
    final parsedBed = TimeFormatter.parseTime(item.bedtime);
    final parsedWake = TimeFormatter.parseTime(item.wakeTime);

    if (parsedBed == null || parsedWake == null) {
      return Stack(
        alignment: Alignment.center,
        children: [
          if (isSelected)
            Positioned.fill(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: AppColors.primaryMuted.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                ),
              ),
            ),
          Container(
            width: isCompact ? 3 : 6,
            height: isCompact ? 10 : 24,
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      );
    }

    final bedMin = TimeFormatter.toMinutesPastNoon(parsedBed.hour, parsedBed.minute);
    final wakeMin = TimeFormatter.wakeMinutesPastNoon(
      parsedWake.hour,
      parsedWake.minute,
      bedMinutesPastNoon: bedMin,
    );

    final topRatio = ((bedMin - windowStart) / totalSpan).clamp(0.0, 0.94);
    final botRatio = ((wakeMin - windowStart) / totalSpan).clamp(topRatio + 0.04, 1.0);

    final barTop = topRatio * chartHeight;
    final barHeight = ((botRatio - topRatio) * chartHeight).clamp(isCompact ? 10.0 : 24.0, chartHeight);
    final isLate = bedMin > cutoffMins;

    final gradientColors = isLate
        ? [AppColors.warning, AppColors.danger]
        : [AppColors.primary, AppColors.sleepLight];

    final bedPillText = _compactTime(item.bedtime);
    final wakePillText = _compactTime(item.wakeTime);
    final showBarText = !isCompact && barHeight >= 36;

    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = isCompact
            ? (constraints.maxWidth * 0.72).clamp(4.0, 8.0)
            : (constraints.maxWidth * 0.68).clamp(16.0, 28.0);

        return Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            if (isSelected)
              Positioned.fill(
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: isCompact ? 0 : 1),
                  decoration: BoxDecoration(
                    color: AppColors.primaryMuted.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(isCompact ? 4 : 8),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.45),
                      width: isCompact ? 1 : 1.2,
                    ),
                  ),
                ),
              ),
            Positioned(
              top: barTop,
              height: barHeight,
              width: barWidth,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: gradientColors,
                  ),
                  borderRadius: BorderRadius.circular(isCompact ? 4 : 9),
                  boxShadow: [
                    BoxShadow(
                      color: (isLate ? AppColors.danger : AppColors.primary)
                          .withValues(alpha: isSelected ? 0.45 : 0.18),
                      blurRadius: isSelected ? 8 : 3,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: showBarText
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              bedPillText,
                              style: const TextStyle(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.black,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              wakePillText,
                              style: const TextStyle(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Dedicated Bedtime & Wake Time Trend Line Chart (with Sleep Window ribbon & rolling trend)
  Widget _buildTrendLineChart({
    required BuildContext context,
    required List<WeeklySleepItem> data,
    required _SleepTrendStats stats,
    required int targetMins,
    required int cutoffMins,
    required String targetStr,
  }) {
    final bounds = _computeTimeBounds(data, targetMins, cutoffMins);
    final minY = bounds.start.toDouble();
    final maxY = bounds.end.toDouble();
    final isMonthly = data.length > 10;

    final bedSpots = <FlSpot>[];
    final wakeSpots = <FlSpot>[];
    final trendSpots = <FlSpot>[];
    final bandBedSpots = <FlSpot>[];
    final bandWakeSpots = <FlSpot>[];

    for (int i = 0; i < data.length; i++) {
      final item = data[i];
      final parsedBed = TimeFormatter.parseTime(item.bedtime);
      final parsedWake = TimeFormatter.parseTime(item.wakeTime);

      final bedMin = parsedBed != null
          ? TimeFormatter.toMinutesPastNoon(parsedBed.hour, parsedBed.minute)
          : null;
      final wakeMin = parsedWake != null
          ? TimeFormatter.wakeMinutesPastNoon(
              parsedWake.hour,
              parsedWake.minute,
              bedMinutesPastNoon: bedMin,
            )
          : null;

      bedSpots.add(bedMin != null ? FlSpot(i.toDouble(), bedMin.toDouble()) : FlSpot.nullSpot);
      wakeSpots.add(wakeMin != null ? FlSpot(i.toDouble(), wakeMin.toDouble()) : FlSpot.nullSpot);

      if (bedMin != null && wakeMin != null) {
        bandBedSpots.add(FlSpot(i.toDouble(), bedMin.toDouble()));
        bandWakeSpots.add(FlSpot(i.toDouble(), wakeMin.toDouble()));
      } else {
        bandBedSpots.add(FlSpot.nullSpot);
        bandWakeSpots.add(FlSpot.nullSpot);
      }

      final trendVal = stats.rollingBedMap[i];
      trendSpots.add(trendVal != null ? FlSpot(i.toDouble(), trendVal) : FlSpot.nullSpot);
    }

    final yInterval = bounds.step.toDouble();
    final hasValidSleepBand = bandBedSpots.where((s) => !s.isNull()).length >= 2;

    return Column(
      children: [
        // Legend Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  _buildDot(AppColors.primary, 'Bedtime'),
                  _buildDot(AppColors.momWarm, 'Wake Time'),
                  _buildLineLegend(AppColors.sleepLight, 'Bed Trend'),
                ],
              ),
            ),
            Text(
              '🎯 ${TimeFormatter.formatTime(targetStr)}',
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        SizedBox(
          height: 190,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: math.max(1, data.length - 1).toDouble(),
              minY: minY,
              maxY: maxY,
              clipData: const FlClipData.all(),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: yInterval,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: AppColors.border.withValues(alpha: 0.35),
                  strokeWidth: 1,
                  dashArray: [4, 4],
                ),
              ),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: targetMins.toDouble(),
                    color: AppColors.success.withValues(alpha: 0.6),
                    strokeWidth: 1.2,
                    dashArray: [5, 4],
                    label: HorizontalLineLabel(
                      show: true,
                      alignment: Alignment.topRight,
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.success,
                      ),
                      labelResolver: (_) => 'Target ${TimeFormatter.formatMinutesPastNoon(targetMins, compact: true)}',
                    ),
                  ),
                ],
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: yInterval,
                    reservedSize: 38,
                    getTitlesWidget: (value, meta) {
                      if (value <= minY + 10 || value >= maxY - 10) {
                        // Still show edge ticks cleanly if aligned
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          TimeFormatter.formatMinutesPastNoon(value, compact: true),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: AppColors.textTertiary,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 22,
                    getTitlesWidget: (value, meta) {
                      final idx = value.round();
                      if (idx < 0 || idx >= data.length || (value - idx).abs() > 0.01) {
                        return const SizedBox.shrink();
                      }
                      final dt = DateTime.tryParse(data[idx].date);
                      if (isMonthly) {
                        final dayNum = dt?.day ?? (idx + 1);
                        final show = dayNum == 1 ||
                            dayNum == 5 ||
                            dayNum == 10 ||
                            dayNum == 15 ||
                            dayNum == 20 ||
                            dayNum == 25 ||
                            idx == data.length - 1;
                        if (!show) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            '$dayNum',
                            style: const TextStyle(fontSize: 9, color: AppColors.textTertiary),
                          ),
                        );
                      }
                      final label = dt != null ? DateFormat('E').format(dt) : '';
                      return Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: _selectedDayIndex == idx ? FontWeight.w800 : FontWeight.w500,
                            color: _selectedDayIndex == idx
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                handleBuiltInTouches: true,
                touchCallback: (event, response) {
                  if (response?.lineBarSpots != null && response!.lineBarSpots!.isNotEmpty) {
                    final idx = response.lineBarSpots!.first.x.round();
                    if (idx >= 0 && idx < data.length && _selectedDayIndex != idx) {
                      setState(() => _selectedDayIndex = idx);
                    }
                  }
                },
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => AppColors.surfaceElevated,
                  getTooltipItems: (touchedSpots) {
                    return touchedSpots.map((spot) {
                      // Only show tooltip on the first valid bar for cleaner display
                      if (spot.barIndex == 0 || spot.barIndex == 1) {
                        return null;
                      }
                      final idx = spot.x.round().clamp(0, data.length - 1);
                      final item = data[idx];
                      final dt = DateTime.tryParse(item.date);
                      final dateLbl = dt != null ? DateFormat('MMM d').format(dt) : item.date;
                      if (spot.barIndex == 2) {
                        return LineTooltipItem(
                          '$dateLbl\nBed: ${TimeFormatter.formatTime(item.bedtime)}',
                          const TextStyle(
                            color: AppColors.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      }
                      if (spot.barIndex == 3) {
                        return LineTooltipItem(
                          'Wake: ${TimeFormatter.formatTime(item.wakeTime)}',
                          const TextStyle(
                            color: AppColors.momWarm,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      }
                      return null;
                    }).toList();
                  },
                ),
              ),
              // Indices 0 & 1: transparent paired series for safe sleep-window band fill
              betweenBarsData: hasValidSleepBand
                  ? [
                      BetweenBarsData(
                        fromIndex: 0,
                        toIndex: 1,
                        color: AppColors.primary.withValues(alpha: 0.10),
                      ),
                    ]
                  : const [],
              lineBarsData: [
                // 0: Sleep band lower bound (bedtime paired)
                LineChartBarData(
                  spots: hasValidSleepBand ? bandBedSpots : const [],
                  isCurved: true,
                  curveSmoothness: 0.25,
                  color: Colors.transparent,
                  barWidth: 0,
                  dotData: const FlDotData(show: false),
                ),
                // 1: Sleep band upper bound (wake paired)
                LineChartBarData(
                  spots: hasValidSleepBand ? bandWakeSpots : const [],
                  isCurved: true,
                  curveSmoothness: 0.25,
                  color: Colors.transparent,
                  barWidth: 0,
                  dotData: const FlDotData(show: false),
                ),
                // 2: Bedtime Line
                LineChartBarData(
                  spots: bedSpots,
                  isCurved: true,
                  curveSmoothness: 0.25,
                  color: AppColors.primary,
                  barWidth: isMonthly ? 2.0 : 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) {
                      final isLate = spot.y > cutoffMins;
                      final isSel = index == _selectedDayIndex;
                      return FlDotCirclePainter(
                        radius: isSel ? 4.5 : (isMonthly ? 2.2 : 3.5),
                        color: isLate ? AppColors.danger : AppColors.primary,
                        strokeWidth: isSel ? 2 : 0,
                        strokeColor: Colors.white,
                      );
                    },
                  ),
                ),
                // 3: Wake Time Line
                LineChartBarData(
                  spots: wakeSpots,
                  isCurved: true,
                  curveSmoothness: 0.25,
                  color: AppColors.momWarm,
                  barWidth: isMonthly ? 1.8 : 2.2,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: !isMonthly,
                    getDotPainter: (spot, percent, barData, index) {
                      final isSel = index == _selectedDayIndex;
                      return FlDotCirclePainter(
                        radius: isSel ? 4.0 : 3.0,
                        color: AppColors.momWarm,
                        strokeWidth: isSel ? 1.5 : 0,
                        strokeColor: Colors.white,
                      );
                    },
                  ),
                ),
                // 4: Rolling Bedtime Trend Line
                if (trendSpots.where((s) => !s.isNull()).length >= 2)
                  LineChartBarData(
                    spots: trendSpots,
                    isCurved: true,
                    curveSmoothness: 0.35,
                    color: AppColors.sleepLight,
                    barWidth: 1.6,
                    dashArray: [5, 4],
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Duration bar chart view (supports Weekly & Monthly + goal/avg lines)
  Widget _buildDurationChart(
    BuildContext context,
    List<WeeklySleepItem> data,
    _SleepTrendStats stats,
  ) {
    final isMonthly = data.length > 10;
    final avgHours = stats.avgSleepHours;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                _buildDot(AppColors.sleepDeep, '>=7h'),
                const SizedBox(width: 8),
                _buildDot(AppColors.sleepLight, '6-7h'),
                const SizedBox(width: 8),
                _buildDot(AppColors.danger, '<6h'),
              ],
            ),
            if (avgHours != null)
              Text(
                'Avg ${avgHours.toStringAsFixed(1)}h · Goal 7.5h',
                style: const TextStyle(
                  color: AppColors.sleepLight,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 175,
          child: BarChart(
            BarChartData(
              maxY: 11,
              minY: 0,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: 2,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: AppColors.border.withValues(alpha: 0.4),
                  strokeWidth: 1,
                  dashArray: [4, 4],
                ),
              ),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: 7.5,
                    color: AppColors.success.withValues(alpha: 0.55),
                    strokeWidth: 1.2,
                    dashArray: [5, 4],
                  ),
                  if (avgHours != null)
                    HorizontalLine(
                      y: avgHours,
                      color: AppColors.sleepLight.withValues(alpha: 0.75),
                      strokeWidth: 1.2,
                      dashArray: [3, 3],
                    ),
                ],
              ),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                touchCallback: (event, response) {
                  if (response?.spot != null) {
                    final idx = response!.spot!.touchedBarGroupIndex;
                    if (idx >= 0 && idx < data.length && _selectedDayIndex != idx) {
                      setState(() => _selectedDayIndex = idx);
                    }
                  }
                },
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => AppColors.surfaceElevated,
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final item = data[groupIndex];
                    final dt = DateTime.tryParse(item.date);
                    final label = dt != null ? DateFormat('MMM d').format(dt) : item.date;
                    return BarTooltipItem(
                      '$label\n${item.sleepDurationLabel}',
                      const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    );
                  },
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 2,
                    reservedSize: 26,
                    getTitlesWidget: (value, meta) {
                      if (value == 11) return const SizedBox.shrink();
                      return Text(
                        '${value.toInt()}h',
                        style: const TextStyle(
                          color: AppColors.textTertiary,
                          fontSize: 9.5,
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (value, meta) {
                      final idx = value.toInt();
                      if (idx < 0 || idx >= data.length) {
                        return const SizedBox.shrink();
                      }
                      final dt = DateTime.tryParse(data[idx].date);
                      if (isMonthly) {
                        final dayNum = dt?.day ?? (idx + 1);
                        final show = dayNum == 1 ||
                            dayNum == 5 ||
                            dayNum == 10 ||
                            dayNum == 15 ||
                            dayNum == 20 ||
                            dayNum == 25 ||
                            idx == data.length - 1;
                        if (!show) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            '$dayNum',
                            style: const TextStyle(color: AppColors.textTertiary, fontSize: 9),
                          ),
                        );
                      }
                      final dayName = dt != null ? DateFormat('E').format(dt) : '';
                      return Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          dayName,
                          style: TextStyle(
                            color: _selectedDayIndex == idx
                                ? AppColors.primary
                                : AppColors.textSecondary,
                            fontWeight: _selectedDayIndex == idx ? FontWeight.w800 : FontWeight.w500,
                            fontSize: 10,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: List.generate(data.length, (idx) {
                final item = data[idx];
                final hours = item.sleepHours ?? 0.0;
                final isSelected = _selectedDayIndex == idx;

                Color barColor;
                if (hours <= 0) {
                  barColor = AppColors.surfaceElevated;
                } else if (hours >= 7.0) {
                  barColor = AppColors.sleepDeep;
                } else if (hours >= 6.0) {
                  barColor = AppColors.sleepLight;
                } else {
                  barColor = AppColors.danger;
                }

                return BarChartGroupData(
                  x: idx,
                  barRods: [
                    BarChartRodData(
                      toY: hours.clamp(0.0, 11.0),
                      color: isSelected ? Colors.white : barColor,
                      width: isMonthly ? 6 : 16,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(isMonthly ? 3 : 6),
                      ),
                      backDrawRodData: BackgroundBarChartRodData(
                        show: true,
                        toY: 11,
                        color: AppColors.surfaceElevated.withValues(alpha: 0.4),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrendInsightBanner(_SleepTrendStats stats, int targetMins) {
    String message;
    IconData icon = Icons.auto_graph_rounded;
    Color accent = AppColors.primary;

    if (stats.bedtimeDeltaMins != null && stats.bedtimeDeltaMins!.abs() >= 10) {
      final delta = stats.bedtimeDeltaMins!;
      if (delta < 0) {
        message =
            'Positive shift: Bedtime moved ${delta.abs()}m earlier across this ${_periodFilter == SleepPeriodFilter.weekly ? "week" : "month"}';
        icon = Icons.trending_down_rounded;
        accent = AppColors.success;
      } else {
        message =
            'Drift alert: Bedtime shifted ${delta}m later across this ${_periodFilter == SleepPeriodFilter.weekly ? "week" : "month"}';
        icon = Icons.trending_up_rounded;
        accent = AppColors.warning;
      }
      if (stats.bedtimeStdDevMins != null) {
        message += ' · ±${stats.bedtimeStdDevMins}m variability';
      }
    } else if (stats.avgBedMin != null) {
      final diffFromTarget = (stats.avgBedMin! - targetMins).round();
      final targetRelation = diffFromTarget <= 0
          ? '${diffFromTarget.abs()}m ahead of target'
          : '${diffFromTarget}m past target';
      message = 'Steady sleep rhythm ($targetRelation)';
      if (stats.bedtimeStdDevMins != null) {
        message += ' · ±${stats.bedtimeStdDevMins}m consistency';
      }
    } else {
      message = '${stats.trackedCount} nights tracked in this period.';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Detail inspection card for tapped day
  Widget _buildDayDetailCard(WeeklySleepItem item, int cutoffMins) {
    final dt = DateTime.tryParse(item.date);
    final dateDisplay = dt != null ? DateFormat('EEEE, MMM d').format(dt) : item.date;
    final bedtimeStr = TimeFormatter.formatTime(item.bedtime);
    final wakeStr = TimeFormatter.formatTime(item.wakeTime);
    final durationStr = item.sleepDurationLabel;

    final parsedBed = TimeFormatter.parseTime(item.bedtime);
    final hasBed = parsedBed != null;
    final isLate = hasBed &&
        TimeFormatter.toMinutesPastNoon(parsedBed.hour, parsedBed.minute) > cutoffMins;

    final badgeColor = !hasBed
        ? AppColors.textTertiary
        : (isLate ? AppColors.danger : AppColors.success);
    final badgeText = !hasBed
        ? 'No Data'
        : (isLate ? 'Cutoff Exceeded ⚠️' : 'Target Met 🎯');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (hasBed ? (isLate ? AppColors.danger : AppColors.primary) : AppColors.border)
              .withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  dateDisplay,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildDetailMetric(
                  'Went to Bed',
                  bedtimeStr,
                  Icons.bedtime_rounded,
                  isLate ? AppColors.danger : AppColors.primary,
                ),
              ),
              Expanded(
                child: _buildDetailMetric(
                  'Woke Up',
                  wakeStr,
                  Icons.wb_sunny_rounded,
                  AppColors.momWarm,
                ),
              ),
              Expanded(
                child: _buildDetailMetric(
                  'Duration',
                  durationStr,
                  Icons.timer_rounded,
                  AppColors.sleepLight,
                ),
              ),
              Expanded(
                child: _buildDetailMetric(
                  'Score',
                  item.sleepScore != null ? '${item.sleepScore}' : '--',
                  Icons.star_rounded,
                  AppColors.primary,
                ),
              ),
            ],
          ),
          if (item.magnesiumTaken || widget.onOpenDayDetails != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (item.magnesiumTaken)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('💊', style: TextStyle(fontSize: 11)),
                      SizedBox(width: 4),
                      Text(
                        'Magnesium taken before bed',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                else
                  const SizedBox.shrink(),
                if (widget.onOpenDayDetails != null && hasBed)
                  GestureDetector(
                    onTap: () => widget.onOpenDayDetails!(item.date),
                    child: const Text(
                      'Night details →',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDetailMetric(String label, String value, IconData icon, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontSize: 9, color: AppColors.textTertiary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTable(List<WeeklySleepItem> data, int cutoffMins) {
    final rows = data
        .where((item) =>
            _periodFilter == SleepPeriodFilter.weekly ||
            item.bedtime != null ||
            item.wakeTime != null ||
            item.sleepHours != null)
        .toList()
        .reversed
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'Date',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Bedtime',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Wake',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Sleep',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: Text(
                    'Score',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          ...rows.map((item) {
            final dt = DateTime.tryParse(item.date);
            final dayStr = dt != null ? DateFormat('E, MMM d').format(dt) : item.date;
            final bedStr = TimeFormatter.formatTime(item.bedtime);
            final wakeStr = TimeFormatter.formatTime(item.wakeTime);
            final sleepStr = item.sleepDurationLabel;

            final parsedBed = TimeFormatter.parseTime(item.bedtime);
            final isLate = parsedBed != null &&
                TimeFormatter.toMinutesPastNoon(parsedBed.hour, parsedBed.minute) > cutoffMins;

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: 0.4))),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            dayStr,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (item.magnesiumTaken) ...[
                          const SizedBox(width: 4),
                          const Text('💊', style: TextStyle(fontSize: 9)),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      bedStr,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isLate ? AppColors.danger : AppColors.primary,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      wakeStr,
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      sleepStr,
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Text(
                      item.sleepScore != null ? '${item.sleepScore}' : '--',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: (item.sleepScore ?? 0) >= 80 ? AppColors.primary : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLoadingPlaceholder() {
    return const SizedBox(
      height: 220,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.primary),
            ),
            SizedBox(height: 10),
            Text(
              'Loading sleep trend data...',
              style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorPlaceholder() {
    return SizedBox(
      height: 180,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 28, color: AppColors.warning),
            const SizedBox(height: 8),
            Text(
              _rangeError ?? 'Failed to load data',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => _loadActiveRange(force: true),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPlaceholder(String periodLabel) {
    return SizedBox(
      height: 150,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bedtime_off_rounded, size: 28, color: AppColors.textTertiary),
            const SizedBox(height: 8),
            Text(
              'No sleep records found for $periodLabel',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDot(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(color: AppColors.textTertiary, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildLineLegend(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 2,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1)),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(color: AppColors.textTertiary, fontSize: 10),
        ),
      ],
    );
  }

  ({int start, int end, int step}) _computeTimeBounds(
    List<WeeklySleepItem> data,
    int targetMins,
    int cutoffMins,
  ) {
    int windowStart = 540; // 21:00 (9 PM)
    int windowEnd = 1320; // 10:00 AM

    if (targetMins < windowStart) windowStart = (targetMins ~/ 60) * 60;
    if (cutoffMins > windowEnd) windowEnd = ((cutoffMins ~/ 60) + 1) * 60;

    for (final item in data) {
      final bed = TimeFormatter.parseTime(item.bedtime);
      int? bedMin;
      if (bed != null) {
        bedMin = TimeFormatter.toMinutesPastNoon(bed.hour, bed.minute);
        if (bedMin < windowStart) windowStart = (bedMin ~/ 60) * 60;
      }
      final wake = TimeFormatter.parseTime(item.wakeTime);
      if (wake != null) {
        final wakeMin = TimeFormatter.wakeMinutesPastNoon(
          wake.hour,
          wake.minute,
          bedMinutesPastNoon: bedMin,
        );
        if (wakeMin > windowEnd) windowEnd = ((wakeMin ~/ 60) + 1) * 60;
      }
    }

    // Align bounds cleanly to 2h/3h grid increments with breathing room
    windowStart = math.max(0, windowStart - 30);
    final rawSpan = windowEnd - windowStart;
    final snap = rawSpan > 720 ? 180 : 120;
    windowStart = (windowStart ~/ snap) * snap;
    windowEnd = ((windowEnd + snap - 1) ~/ snap) * snap;
    return (start: windowStart, end: windowEnd, step: snap);
  }

  _SleepTrendStats _computeStats(List<WeeklySleepItem> data, int cutoffMins) {
    final bedMins = <int>[];
    final bedIndices = <int>[];
    final wakeMins = <int>[];
    final sleepHoursList = <double>[];
    int trackedCount = 0;
    int onTimeCount = 0;

    for (int i = 0; i < data.length; i++) {
      final item = data[i];
      final parsedBed = TimeFormatter.parseTime(item.bedtime);
      final parsedWake = TimeFormatter.parseTime(item.wakeTime);
      final hrs = item.sleepHours ??
          (item.sleepSecs != null ? item.sleepSecs! / 3600.0 : null);

      if (parsedBed != null || parsedWake != null || hrs != null) {
        trackedCount++;
      }

      int? bedMin;
      if (parsedBed != null) {
        bedMin = TimeFormatter.toMinutesPastNoon(parsedBed.hour, parsedBed.minute);
        bedMins.add(bedMin);
        bedIndices.add(i);
        if (bedMin <= cutoffMins) onTimeCount++;
      }

      if (parsedWake != null) {
        final wakeMin = TimeFormatter.wakeMinutesPastNoon(
          parsedWake.hour,
          parsedWake.minute,
          bedMinutesPastNoon: bedMin,
        );
        wakeMins.add(wakeMin);
      }

      if (hrs != null && hrs > 0) {
        sleepHoursList.add(hrs);
      }
    }

    final avgBedMin = bedMins.isNotEmpty
        ? bedMins.reduce((a, b) => a + b) / bedMins.length
        : null;
    final avgWakeMin = wakeMins.isNotEmpty
        ? wakeMins.reduce((a, b) => a + b) / wakeMins.length
        : null;
    final avgSleepHours = sleepHoursList.isNotEmpty
        ? sleepHoursList.reduce((a, b) => a + b) / sleepHoursList.length
        : null;

    int? bedtimeDeltaMins;
    if (bedMins.length >= 4) {
      final split = bedMins.length ~/ 2;
      final firstAvg = bedMins.sublist(0, split).reduce((a, b) => a + b) / split;
      final secondAvg =
          bedMins.sublist(bedMins.length - split).reduce((a, b) => a + b) / split;
      bedtimeDeltaMins = (secondAvg - firstAvg).round();
    } else if (bedMins.length >= 2) {
      bedtimeDeltaMins = bedMins.last - bedMins.first;
    }

    int? wakeDeltaMins;
    if (wakeMins.length >= 4) {
      final split = wakeMins.length ~/ 2;
      final firstAvg = wakeMins.sublist(0, split).reduce((a, b) => a + b) / split;
      final secondAvg =
          wakeMins.sublist(wakeMins.length - split).reduce((a, b) => a + b) / split;
      wakeDeltaMins = (secondAvg - firstAvg).round();
    } else if (wakeMins.length >= 2) {
      wakeDeltaMins = wakeMins.last - wakeMins.first;
    }

    final bedStd = _stdDev(bedMins, avgBedMin);
    final wakeStd = _stdDev(wakeMins, avgWakeMin);

    // Trailing moving average over tracked bedtimes (window 3 for weekly, 5 for monthly)
    final windowSize = data.length > 10 ? 5 : 3;
    final rollingBedTrend = <(int index, double minutes)>[];
    final rollingBedMap = <int, double>{};
    for (int k = 0; k < bedMins.length; k++) {
      final start = math.max(0, k - windowSize + 1);
      final slice = bedMins.sublist(start, k + 1);
      final avg = slice.reduce((a, b) => a + b) / slice.length;
      final dayIdx = bedIndices[k];
      rollingBedTrend.add((dayIdx, avg));
      rollingBedMap[dayIdx] = avg;
    }

    return _SleepTrendStats(
      trackedCount: trackedCount,
      bedCount: bedMins.length,
      onTimeCount: onTimeCount,
      avgBedMin: avgBedMin,
      avgWakeMin: avgWakeMin,
      avgSleepHours: avgSleepHours,
      bedtimeDeltaMins: bedtimeDeltaMins,
      wakeDeltaMins: wakeDeltaMins,
      bedtimeStdDevMins: bedStd,
      wakeStdDevMins: wakeStd,
      rollingBedTrend: rollingBedTrend,
      rollingBedMap: rollingBedMap,
    );
  }

  int? _stdDev(List<int> values, double? mean) {
    if (values.length < 2 || mean == null) return null;
    final variance = values
            .map((v) => math.pow(v - mean, 2))
            .reduce((a, b) => a + b) /
        values.length;
    return math.sqrt(variance).round();
  }

  String _compactTime(String? timeStr) {
    if (timeStr == null || timeStr.trim().isEmpty) return '--';
    final parsed = TimeFormatter.parseTime(timeStr);
    if (parsed == null) return timeStr;
    final mins = TimeFormatter.toMinutesPastNoon(parsed.hour, parsed.minute);
    return TimeFormatter.formatMinutesPastNoon(mins, compact: true);
  }
}

class _SleepTrendStats {
  final int trackedCount;
  final int bedCount;
  final int onTimeCount;
  final double? avgBedMin;
  final double? avgWakeMin;
  final double? avgSleepHours;
  final int? bedtimeDeltaMins;
  final int? wakeDeltaMins;
  final int? bedtimeStdDevMins;
  final int? wakeStdDevMins;
  final List<(int index, double minutes)> rollingBedTrend;
  final Map<int, double> rollingBedMap;

  const _SleepTrendStats({
    required this.trackedCount,
    required this.bedCount,
    required this.onTimeCount,
    this.avgBedMin,
    this.avgWakeMin,
    this.avgSleepHours,
    this.bedtimeDeltaMins,
    this.wakeDeltaMins,
    this.bedtimeStdDevMins,
    this.wakeStdDevMins,
    required this.rollingBedTrend,
    required this.rollingBedMap,
  });
}

class _DashedLinePainter extends CustomPainter {
  final Color color;

  const _DashedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1;
    const dashWidth = 4.0;
    const dashSpace = 4.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(math.min(x + dashWidth, size.width), 0),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _BedtimeTrendOverlayPainter extends CustomPainter {
  final int totalColumns;
  final List<(int index, double minutes)> rollingTrend;
  final int windowStart;
  final int totalSpan;

  const _BedtimeTrendOverlayPainter({
    required this.totalColumns,
    required this.rollingTrend,
    required this.windowStart,
    required this.totalSpan,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (totalColumns <= 0 || rollingTrend.length < 2) return;

    final colWidth = size.width / totalColumns;
    final path = Path();

    final points = rollingTrend.map((pt) {
      final x = (pt.$1 + 0.5) * colWidth;
      final ratio = ((pt.$2 - windowStart) / totalSpan).clamp(0.0, 1.0);
      final y = ratio * size.height;
      return Offset(x, y);
    }).toList();

    path.moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final midX = (prev.dx + curr.dx) / 2;
      path.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
    }

    final glowPaint = Paint()
      ..color = AppColors.sleepLight.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;

    final linePaint = Paint()
      ..color = AppColors.sleepLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, glowPaint);
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    for (final pt in points) {
      canvas.drawCircle(pt, totalColumns > 10 ? 1.8 : 2.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BedtimeTrendOverlayPainter oldDelegate) =>
      oldDelegate.totalColumns != totalColumns ||
      oldDelegate.rollingTrend != rollingTrend ||
      oldDelegate.windowStart != windowStart ||
      oldDelegate.totalSpan != totalSpan;
}
