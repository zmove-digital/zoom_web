import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:convert';
import '../../widgets/gradient_background.dart';
import '../../state/settings_controller.dart';
import '../agenda/agenda_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/transactions_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const List<Widget> _tabs = <Widget>[
    DashboardScreen(),
    TransactionsScreen(),
    ReportsScreen(),
    AgendaScreen(),
    SettingsScreen(),
  ];

  static const List<_NavItem> _items = <_NavItem>[
    _NavItem(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Início'),
    _NavItem(Icons.list_alt_outlined, Icons.list_alt_rounded, 'Extrato'),
    _NavItem(Icons.insights_outlined, Icons.insights_rounded, 'Relatórios'),
    _NavItem(Icons.edit_note_outlined, Icons.edit_note_rounded, 'Diário'),
    _NavItem(Icons.tune_outlined, Icons.tune_rounded, 'Ajustes'),
  ];

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final bool wide = width >= 980;
    final Widget content = IndexedStack(index: _index, children: _tabs);

    if (!wide) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: content,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (int i) => setState(() => _index = i),
          destinations: <NavigationDestination>[
            for (final _NavItem item in _items)
              NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.label,
              ),
          ],
        ),
      );
    }

    final ThemeData theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GradientBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1360),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _DesktopRail(
                      index: _index,
                      items: _items,
                      onSelect: (int i) => setState(() => _index = i),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface.withValues(
                              alpha: theme.brightness == Brightness.dark
                                  ? 0.18
                                  : 0.35,
                            ),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color:
                                  theme.colorScheme.outlineVariant.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: content,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

class _DesktopRail extends StatelessWidget {
  const _DesktopRail({
    required this.index,
    required this.items,
    required this.onSelect,
  });

  final int index;
  final List<_NavItem> items;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final SettingsController settings = Provider.of<SettingsController>(context, listen: false);
    return SizedBox(
      width: 240,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.savings_rounded,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      children: <Widget>[
                        if (settings.settings.profileImagePath != null &&
                            settings.settings.profileImagePath!.isNotEmpty)
                          CircleAvatar(
                            radius: 18,
                            backgroundImage: settings.settings.profileImagePath!.startsWith('data:')
                                ? MemoryImage(
                                    base64Decode(
                                      settings.settings.profileImagePath!.split(',').last,
                                    ),
                                  )
                                : null,
                            child: settings.settings.profileImagePath!.startsWith('data:')
                                ? null
                                : Icon(Icons.account_balance_outlined, size: 18),
                          ),
                        const SizedBox(width: 6),
                        Text(
                          'Z',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              for (int i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _RailButton(
                    item: items[i],
                    selected: i == index,
                    onTap: () => onSelect(i),
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text(
                  'Seus dados ficam neste dispositivo.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color bg = selected
        ? colors.primary.withValues(alpha: 0.14)
        : Colors.transparent;
    final Color fg = selected ? colors.primary : colors.onSurfaceVariant;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(selected ? item.selectedIcon : item.icon, color: fg),
              const SizedBox(width: 12),
              Text(
                item.label,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
