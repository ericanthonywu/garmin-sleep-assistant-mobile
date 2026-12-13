import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:garmin_momcare/app.dart';
import 'package:garmin_momcare/models/dashboard_data.dart';
import 'package:garmin_momcare/models/sleep_recommendation.dart';
import 'package:garmin_momcare/providers/dashboard_provider.dart';
import 'package:garmin_momcare/screens/dashboard/widgets/daily_sleep_schedule_chart.dart';
import 'package:garmin_momcare/screens/dashboard/widgets/weekly_sleep_chart.dart';
import 'package:garmin_momcare/screens/dashboard/widgets/tonight_target_card.dart';
import 'package:garmin_momcare/models/sleep_calendar_data.dart';
import 'package:garmin_momcare/screens/sleep/widgets/sleep_calendar_grid.dart';

void main() {
  testWidgets('MomCareApp renders correctly with dashboard data', (WidgetTester tester) async {
    final mockData = DashboardData(
      date: '2026-09-27',
      sleepScore: 85,
      sleepHours: 7.5,
      restingHR: 58,
      hrv: 65,
      vo2max: 48.0,
      bodyBatteryHigh: 95,
      bodyBatteryLow: 25,
      steps: 8500,
      deepSleepMins: 90,
      lightSleepMins: 240,
      remSleepMins: 110,
      awakeMins: 10,
      bedtime: '2026-09-26T23:45:00',
      wakeTime: '2026-09-27T07:15:00',
      morningNote: 'Good morning! You slept consistently well.',
      morningVerdict: 'good',
      weeklyChart: [
        WeeklySleepItem(
          date: '2026-09-26',
          sleepHours: 7.5,
          sleepScore: 84,
          bedtime: '23:45',
          wakeTime: '07:15',
        ),
        WeeklySleepItem(
          date: '2026-09-27',
          sleepHours: 7.7,
          sleepScore: 88,
          bedtime: '23:30',
          wakeTime: '07:10',
        ),
      ],
      sleepStages: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardProvider.overrideWith((ref) => Future.value(mockData)),
        ],
        child: const MomCareApp(),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(MomCareApp), findsOneWidget);
    expect(find.text('85'), findsOneWidget); // Sleep score
    expect(find.text('Morning Briefing'), findsOneWidget);
    expect(find.text('SLEEP & WAKE TRENDS'), findsOneWidget);

    // Verify DailySleepScheduleChart is positioned above WeeklySleepChart
    final trendsTop = tester.getTopLeft(find.byType(WeeklySleepChart)).dy;
    final dailyTop = tester.getTopLeft(find.byType(DailySleepScheduleChart)).dy;
    expect(dailyTop, lessThan(trendsTop));

    // Tap Morning Briefing FAB to open modal sheet
    await tester.tap(find.text('Morning Briefing'));
    await tester.pumpAndSettle();

    // Verify Morning Briefing sheet content
    expect(find.text('Good morning! You slept consistently well.'), findsOneWidget);
    expect(find.text('GOOD'), findsOneWidget);
    expect(find.text('MAGNESIUM'), findsOneWidget);
    expect(find.text('Discuss with Assistant'), findsOneWidget);

    // Tap Discuss with Assistant to navigate to chat
    await tester.tap(find.text('Discuss with Assistant'));
    await tester.pumpAndSettle();

    // Verify navigated to Assistant and FAB is still present everywhere
    expect(find.text('Health Assistant'), findsOneWidget);
    expect(find.text('Morning Briefing'), findsOneWidget);

    // Switch to Sleep tab and verify FAB is also present there
    await tester.tap(find.byIcon(Icons.bedtime_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Morning Briefing'), findsOneWidget);
  });

  testWidgets('WeeklySleepChart renders schedule/trend/duration views and Weekly/Monthly filter', (WidgetTester tester) async {
    final mockWeekly = [
      WeeklySleepItem(
        date: '2026-09-21',
        sleepHours: 6.5,
        sleepScore: 74,
        bedtime: '00:30',
        wakeTime: '07:00',
      ),
      WeeklySleepItem(
        date: '2026-09-22',
        sleepHours: 7.0,
        sleepScore: 79,
        bedtime: '00:15',
        wakeTime: '07:15',
      ),
      WeeklySleepItem(
        date: '2026-09-23',
        sleepHours: 6.0,
        sleepScore: 68,
        bedtime: '01:00',
        wakeTime: '07:00',
      ),
      WeeklySleepItem(
        date: '2026-09-24',
        sleepHours: 7.5,
        sleepScore: 84,
        bedtime: '23:45',
        wakeTime: '07:15',
      ),
    ];

    String? fetchedStart;
    String? fetchedEnd;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeeklySleepChart(
              weeklyData: mockWeekly,
              onFetchRange: (start, end) async {
                fetchedStart = start;
                fetchedEnd = end;
                return List.generate(30, (i) {
                  final day = (i + 1).toString().padLeft(2, '0');
                  return WeeklySleepItem(
                    date: '2026-09-$day',
                    sleepHours: 7.2,
                    sleepScore: 80,
                    bedtime: i < 15 ? '01:30' : '00:45',
                    wakeTime: '08:15',
                  );
                });
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();

    // Verify Title, Period Filter & View Toggles
    expect(find.text('SLEEP & WAKE TRENDS'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Trend'), findsOneWidget);
    expect(find.text('Duration'), findsWidgets);

    // Verify Summary KPIs & Schedule View Guidelines
    expect(find.text('AVG BEDTIME'), findsOneWidget);
    expect(find.text('AVG WAKE'), findsOneWidget);
    expect(find.text('AVG SLEEP'), findsOneWidget);
    expect(find.text('🎯 2:00 AM'), findsOneWidget);

    // Toggle to Trend View
    await tester.tap(find.text('Trend'));
    await tester.pump();
    expect(find.text('Bedtime'), findsOneWidget);
    expect(find.text('Wake Time'), findsOneWidget);

    // Toggle to Duration View
    await tester.tap(find.text('Duration').first);
    await tester.pump();
    expect(find.text('>=7h'), findsOneWidget);
    expect(find.text('6-7h'), findsOneWidget);

    // Toggle back to Schedule View
    await tester.tap(find.text('Schedule'));
    await tester.pump();

    // Switch to Monthly filter and verify range loading & monthly table toggle
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();

    expect(fetchedStart, '2026-09-01');
    expect(fetchedEnd, '2026-09-30');
    expect(find.text('September 2026'), findsOneWidget);
    expect(find.text('View Monthly History Table'), findsOneWidget);

    // Expand Monthly History Table
    await tester.ensureVisible(find.text('View Monthly History Table'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Monthly History Table'));
    await tester.pump();

    expect(find.text('Hide Daily History Table'), findsOneWidget);
    expect(find.text('Bedtime'), findsOneWidget);
    expect(find.text('Wake'), findsOneWidget);

    // Navigate to previous month and verify callback range updates
    await tester.ensureVisible(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();

    expect(fetchedStart, '2026-08-01');
    expect(fetchedEnd, '2026-08-31');
    expect(find.text('August 2026'), findsOneWidget);
  });

  testWidgets('TonightTargetCard renders magnesium reminder and handles logging toggle', (WidgetTester tester) async {
    bool? loggedState;
    final rec = SleepRecommendation(
      anchorBedtime: '01:45',
      recommendedBedtime: '01:30',
      latestBedtimeCutoff: '02:15',
      targetWakeTime: '09:30',
      windDownStart: '00:30',
      magnesiumReminderTime: '00:45',
      shiftMinutes: 15,
      stepMinutes: 15,
      socialJetlag: 0,
      adherenceStatus: 'advancing',
      guidance: 'Great sleep progress.',
      recommendedSleepOnset: '01:45',
    );

    // Initial state: Not taken
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TonightTargetCard(
              recommendation: rec,
              date: '2026-10-18',
              magnesium: MagnesiumLog(taken: false),
              onToggleMagnesium: (taken) {
                loggedState = taken;
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    expect(find.text('Magnesium Vitamin'), findsOneWidget);
    expect(find.text('· 12:45 AM'), findsOneWidget);
    expect(find.text('Log Taken'), findsOneWidget);

    // Tap Log Taken
    await tester.tap(find.text('Log Taken'));
    await tester.pump();
    expect(loggedState, true);

    // Re-pump with taken: true
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TonightTargetCard(
              recommendation: rec,
              date: '2026-10-18',
              magnesium: MagnesiumLog(taken: true, takenAt: '00:45'),
              onToggleMagnesium: (taken) {
                loggedState = taken;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Taken at 00:45 ✓ Muscle relax & GABA active'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(loggedState, false);
  });

  testWidgets('SleepCalendarGrid renders month, sleep score pills, and triggers day selection', (WidgetTester tester) async {
    String? selectedDay;
    final calendarResponse = SleepCalendarResponse(
      startDate: '2026-10-01',
      endDate: '2026-10-31',
      days: [
        SleepCalendarDay(
          date: '2026-10-17',
          hasData: true,
          sleepScore: 67,
          sleepHours: 5.7,
          bedtime: '05:16',
          wakeTime: '11:19',
          magnesiumTaken: true,
        ),
        SleepCalendarDay(
          date: '2026-10-18',
          hasData: true,
          sleepScore: 83,
          sleepHours: 7.8,
          bedtime: '03:18',
          wakeTime: '11:24',
          magnesiumTaken: true,
        ),
      ],
      monthlyStats: const SleepCalendarStats(
        totalNightsTracked: 2,
        averageSleepScore: 75,
        averageSleepHours: 6.8,
        optimalNights: 0,
        goodNights: 1,
        fairNights: 1,
        poorNights: 0,
        magnesiumAdherenceRate: 100,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SleepCalendarGrid(
              currentMonth: DateTime(2026, 10, 1),
              selectedDate: '2026-10-18',
              calendarData: calendarResponse,
              onSelectDate: (d) => selectedDay = d,
              onPreviousMonth: () {},
              onNextMonth: () {},
              onJumpToToday: () {},
            ),
          ),
        ),
      ),
    );

    await tester.pump();

    // Verify month title and stats
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('MONTHLY SLEEP OVERVIEW'), findsOneWidget);
    expect(find.text('2 nights tracked'), findsOneWidget);
    expect(find.text('75'), findsOneWidget); // avg score
    expect(find.text('6.8h'), findsOneWidget); // avg duration
    expect(find.text('100%'), findsOneWidget); // mag adherence

    // Verify day scores
    expect(find.text('83'), findsOneWidget);
    expect(find.text('67'), findsOneWidget);

    // Tap day 17
    await tester.tap(find.text('67'));
    await tester.pump();
    expect(selectedDay, '2026-10-17');
  });
}
