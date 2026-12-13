import 'package:flutter/material.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../presentation/shared/widgets/lift_tab_selector.dart';
import '../widgets/log_exercise_tab.dart';
import '../widgets/log_macros_tab.dart';
import '../widgets/log_meal_tab.dart';

typedef LogTabBuilder = Widget Function(DateTime? initialDate);

class LogPage extends StatefulWidget {
  final int initialIndex;

  /// The day every tab logs to. Null — the shell's Log tab — leaves each tab
  /// to read "today" when it uses it: the shell keeps this page alive, and a
  /// date fixed here at build time was still yesterday the next morning.
  final DateTime? initialDate;
  final LogTabBuilder? exerciseTabBuilder;
  final LogTabBuilder? mealTabBuilder;
  final LogTabBuilder? macrosTabBuilder;

  const LogPage({
    super.key,
    this.initialIndex = 0,
    this.initialDate,
    this.exerciseTabBuilder,
    this.mealTabBuilder,
    this.macrosTabBuilder,
  });

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  static const int _minTabIndex = 0;
  static const int _maxTabIndex = 2;

  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex.clamp(_minTabIndex, _maxTabIndex);
  }

  @override
  Widget build(BuildContext context) {
    final bool canPop = Navigator.of(context).canPop();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (canPop)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back),
                        color: LiftColors.textPrimary,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  LiftTabSelector(
                    labels: const <String>[
                      AppStrings.logExerciseTab,
                      AppStrings.logMealTab,
                      AppStrings.logMacrosTab,
                    ],
                    keyPrefix: 'log-tab',
                    selectedIndex: _selectedIndex,
                    onChanged: (int i) => setState(() => _selectedIndex = i),
                  ),
                ],
              ),
            ),
            Expanded(
              // Each tab docks its own action bar (or keypad) at the bottom,
              // standing on the shell's bottom bar. Hiding the shell's bar
              // would leave that dock stranded above an empty strip, so this
              // page's vertical scrolling is kept from it.
              child: NotificationListener<ScrollNotification>(
                onNotification: (ScrollNotification notification) =>
                    notification.metrics.axis == Axis.vertical,
                child: _buildContent(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    switch (_selectedIndex) {
      case 0:
        return _buildExerciseTab();
      case 1:
        return _buildMealTab();
      case 2:
        return _buildMacrosTab();
      default:
        return _buildExerciseTab();
    }
  }

  Widget _buildExerciseTab() {
    return widget.exerciseTabBuilder?.call(widget.initialDate) ??
        LogExerciseTab(initialDate: widget.initialDate);
  }

  Widget _buildMealTab() {
    return widget.mealTabBuilder?.call(widget.initialDate) ??
        LogMealTab(initialDate: widget.initialDate);
  }

  Widget _buildMacrosTab() {
    return widget.macrosTabBuilder?.call(widget.initialDate) ??
        LogMacrosTab(initialDate: widget.initialDate);
  }
}
