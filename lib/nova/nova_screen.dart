import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';

import 'calculator_tab.dart';
import 'nova_ict_tabs.dart';
import 'nova_mods_b.dart' show PhysicsTab, MatrixTab, ChemTab, UnitsTab;
import 'nova_mods_c.dart' show StatsTab, ConstantsTab, SimTab, HistoryTab;
import 'nova_mods_calc.dart' show CalcTab;
import 'nova_mods_calculus.dart' show CalculusTab;
import 'nova_mods_graph.dart' show GraphTab;
import 'nova_mods_sketch.dart' show SimpleCalcTab;

/// NOVA-র বাকি module গুলো — "আরও" থেকে, একটাও বাদ নয়।
const List<(String, IconData)> _modules = [
  ('মূল ক্যালকুলেটর ও সমীকরণ', Icons.calculate_outlined),
  ('সিম্পল ক্যালকুলেটর', Icons.draw_rounded),
  ('গ্রাফ', Icons.stacked_line_chart),
  ('ক্যালকুলাস', Icons.functions),
  ('ম্যাট্রিক্স', Icons.grid_on),
  ('ফিজিক্স', Icons.speed),
  ('রসায়ন', Icons.science_outlined),
  ('ইউনিট', Icons.straighten),
  ('পরিসংখ্যান', Icons.bar_chart),
  ('সিমুলেশন', Icons.rocket_launch_outlined),
  ('ধ্রুবক', Icons.data_array),
  ('ইতিহাস', Icons.history),
];

const _moduleTabs = <Widget>[
  CalcTab(),
  SimpleCalcTab(),
  GraphTab(),
  CalculusTab(),
  MatrixTab(),
  PhysicsTab(),
  ChemTab(),
  UnitsTab(),
  StatsTab(),
  SimTab(),
  ConstantsTab(),
  HistoryTab(),
];

/// ঢুকলেই সহজ calculator। উপরে chip: Calculator / Number System /
/// AI Teacher / আরও (বাকি সব NOVA module)।
class NovaScreen extends StatefulWidget {
  const NovaScreen({super.key});
  @override
  State<NovaScreen> createState() => _NovaScreenState();
}

class _NovaScreenState extends State<NovaScreen> {
  /// 0 calculator, 1 number system, 2 AI teacher, 3 আরও-র module।
  int _section = 0;
  int _module = 0;

  static const _chips = [
    ('Calculator', Icons.calculate_outlined),
    ('Number System', Icons.pin_outlined),
    ('AI Teacher', Icons.school_outlined),
    ('আরও', Icons.more_horiz),
  ];

  Future<void> _openMore() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final c = AppTheme.of(ctx);
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: c.notebook ? (c.paperColor ?? c.background) : c.surfaceColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'আরও NOVA module',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 9,
                crossAxisSpacing: 9,
                childAspectRatio: 1.05,
                children: [
                  for (var i = 0; i < _modules.length; i++)
                    GestureDetector(
                      onTap: () => Navigator.pop(ctx, i),
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: c.notebook
                              ? c.cardColor
                              : Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: c.textSecondary.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _modules[i].$2,
                              color: c.notebook ? c.textPrimary : c.glow,
                              size: 23,
                            ),
                            const SizedBox(height: 7),
                            Text(
                              _modules[i].$1,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _module = picked;
        _section = 3;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Calculator',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            _section == 3
                                ? 'NOVA · ${_modules[_module].$1}'
                                : 'NOVA · সহজ হিসাব, ICT আর AI Teacher',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    for (var i = 0; i < _chips.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () {
                            if (i == 3) {
                              _openMore();
                            } else {
                              setState(() => _section = i);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            decoration: BoxDecoration(
                              color: _section == i
                                  ? (c.notebook
                                        ? c.textPrimary
                                        : c.glow.withValues(alpha: 0.85))
                                  : (c.notebook
                                        ? c.cardColor
                                        : Colors.white.withValues(alpha: 0.07)),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: _section == i
                                    ? Colors.transparent
                                    : c.textSecondary.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _chips[i].$2,
                                  size: 16,
                                  color: _section == i
                                      ? (c.notebook
                                            ? (c.paperColor ?? Colors.white)
                                            : Colors.black)
                                      : c.textPrimary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _chips[i].$1,
                                  style: TextStyle(
                                    color: _section == i
                                        ? (c.notebook
                                              ? (c.paperColor ?? Colors.white)
                                              : Colors.black)
                                        : c.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: IndexedStack(
                  index: _section,
                  children: [
                    const CalculatorTab(),
                    const NumberSystemTab(),
                    const AiTeacherTab(),
                    IndexedStack(index: _module, children: _moduleTabs),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
