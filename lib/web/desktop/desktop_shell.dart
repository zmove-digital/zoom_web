import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../screens/accounts/accounts_screen.dart';
import '../../screens/agenda/agenda_screen.dart';
import '../../screens/budgets/budgets_screen.dart';
import '../../screens/categories/categories_screen.dart';
import '../../screens/goals/goals_screen.dart';
import '../../screens/reminders/reminders_screen.dart';
import '../../screens/reports/reports_screen.dart';
import '../../screens/settings/settings_screen.dart';
import '../../screens/transactions/transaction_editor_screen.dart';
import '../../screens/transactions/transactions_screen.dart';
import '../../services/media_service.dart';
import '../../state/settings_controller.dart';
import '../../widgets/profile_avatar.dart';
import '../web_entitlement_controller.dart';
import 'desktop_panel.dart';
import 'desktop_theme.dart';

/// Shell desktop/web com barra lateral fixa e área principal responsiva.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopNav {
  const _DesktopNav(this.label, this.icon, this.selectedIcon, this.builder);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function(DateTime month, ValueChanged<DateTime> onMonth) builder;
}

class _DesktopShellState extends State<DesktopShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _index = 0;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _sidebarCollapsed = false;


  static final List<_DesktopNav> _items = <_DesktopNav>[
    _DesktopNav(
      'Painel Central',
      Icons.dashboard_outlined,
      Icons.dashboard_rounded,
      (DateTime m, ValueChanged<DateTime> cb) =>
          DesktopPanel(month: m, onMonthChanged: cb),
    ),
    _DesktopNav(
      'Contas',
      Icons.account_balance_wallet_outlined,
      Icons.account_balance_wallet_rounded,
      (_, __) => const AccountsScreen(),
    ),
    _DesktopNav(
      'Transações',
      Icons.list_alt_outlined,
      Icons.list_alt_rounded,
      (_, __) => const TransactionsScreen(),
    ),
    _DesktopNav(
      'Categorias',
      Icons.category_outlined,
      Icons.category_rounded,
      (_, __) => const CategoriesScreen(),
    ),
    _DesktopNav(
      'Orçamento',
      Icons.pie_chart_outline_rounded,
      Icons.pie_chart_rounded,
      (_, __) => const BudgetsScreen(),
    ),
    _DesktopNav(
      'Relatórios',
      Icons.insights_outlined,
      Icons.insights_rounded,
      (_, __) => const ReportsScreen(),
    ),
    _DesktopNav(
      'Metas',
      Icons.flag_outlined,
      Icons.flag_rounded,
      (_, __) => const GoalsScreen(),
    ),
    _DesktopNav(
      'Diário',
      Icons.edit_note_outlined,
      Icons.edit_note_rounded,
      (_, __) => const AgendaScreen(),
    ),
    _DesktopNav(
      'Lembretes',
      Icons.alarm_outlined,
      Icons.alarm_rounded,
      (_, __) => const RemindersScreen(),
    ),
    _DesktopNav(
      'Configurações',
      Icons.settings_outlined,
      Icons.settings_rounded,
      (_, __) => const SettingsScreen(),
    ),
    _DesktopNav(
      'Central de ajuda',
      Icons.help_outline_rounded,
      Icons.help_rounded,
      (_, __) => const _HelpScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final DesktopPaletteData p =
        dark ? DesktopPalette.dark : DesktopPalette.light;
    final double width = MediaQuery.sizeOf(context).width;
    final bool railSidebar = width >= 680 && width < 1040;
    final bool mobileNav = width < 680;
    final bool fullSidebar = width >= 1040;
    final bool showSidebar = !mobileNav;
    final bool compactSidebar = railSidebar || (fullSidebar && _sidebarCollapsed);
    final _DesktopNav current = _items[_index];

    final Widget mainContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TopBar(
          showMenu: mobileNav,
          onOpenMenu: () => _scaffoldKey.currentState?.openDrawer(),
          showCollapse: fullSidebar,
          collapsed: _sidebarCollapsed,
          onToggleCollapse: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        ),
        Expanded(
          child: current.builder(_month, (DateTime m) => setState(() => _month = m)),
        ),
      ],
    );

    return Theme(
      data: buildDesktopTheme(settings.settings, dark: dark),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: p.background,
        drawer: mobileNav ? _DrawerMenu(items: _items, index: _index, onSelect: _select) : null,
        body: Row(
          children: <Widget>[
            if (showSidebar)
              _Sidebar(
                items: _items,
                index: _index,
                onSelect: _select,
                onNew: _newTransaction,
                compact: compactSidebar,
                showCollapseButton: fullSidebar,
                collapsed: _sidebarCollapsed,
                onToggleCollapse: () =>
                    setState(() => _sidebarCollapsed = !_sidebarCollapsed),
              ),
            Expanded(child: mainContent),
          ],
        ),
        bottomNavigationBar: mobileNav
            ? NavigationBar(
                selectedIndex: _mobileIndex(_index),
                onDestinationSelected: (int i) => _select(_mobileToDesktop(i)),
                destinations: const <NavigationDestination>[
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: 'Painel',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.list_alt_outlined),
                    selectedIcon: Icon(Icons.list_alt_rounded),
                    label: 'Transações',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.insights_outlined),
                    selectedIcon: Icon(Icons.insights_rounded),
                    label: 'Relatórios',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.edit_note_outlined),
                    selectedIcon: Icon(Icons.edit_note_rounded),
                    label: 'Diário',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: 'Config.',
                  ),
                ],
              )
            : null,
      ),
    );
  }

  void _select(int index) {
    setState(() => _index = index);
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  void _newTransaction() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const TransactionEditorScreen()),
    );
  }

  static const List<String> _mobileLabels = <String>[
    'Painel Central',
    'Transações',
    'Relatórios',
    'Diário',
    'Configurações',
  ];

  static int _mobileIndex(int desktopIndex) {
    final int i = _mobileLabels.indexOf(_items[desktopIndex].label);
    return i < 0 ? 0 : i;
  }

  static int _mobileToDesktop(int mobileIndex) {
    final String label = _mobileLabels[mobileIndex];
    return _items.indexWhere((_DesktopNav item) => item.label == label);
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.items,
    required this.index,
    required this.onSelect,
    required this.onNew,
    required this.compact,
    required this.showCollapseButton,
    required this.collapsed,
    required this.onToggleCollapse,
  });

  final List<_DesktopNav> items;
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onNew;
  final bool compact;
  final bool showCollapseButton;
  final bool collapsed;
  final VoidCallback onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final double width = compact ? 76 : 244;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(right: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment:
            compact ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(compact ? 0 : 20, 22, compact ? 0 : 20, 16),
            child: compact
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/branding/logo.png',
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'ZOOM',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: p.text,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/branding/logo.png',
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'ZOOM',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: p.text,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 18),
            child: SizedBox(
              height: 44,
              child: FilledButton.icon(
                onPressed: onNew,
                icon: const Icon(Icons.add_rounded, size: 20),
                label: compact
                    ? const SizedBox.shrink()
                    : const Text('Novo Lançamento'),
                style: FilledButton.styleFrom(
                  backgroundColor: DesktopPalette.purple,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 16),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
              child: Column(
                crossAxisAlignment: compact
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (int i = 0; i < items.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Tooltip(
                        message: compact ? items[i].label : '',
                        child: _SidebarItem(
                          item: items[i],
                          selected: i == index,
                          compact: compact,
                          onTap: () => onSelect(i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (showCollapseButton)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
              child: Tooltip(
                message: collapsed ? 'Expandir menu' : 'Recolher menu',
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onToggleCollapse,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 0 : 12,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisAlignment: compact
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: <Widget>[
                          Icon(
                            collapsed
                                ? Icons.chevron_right_rounded
                                : Icons.chevron_left_rounded,
                            size: 20,
                            color: p.muted,
                          ),
                          if (!compact) ...<Widget>[
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Recolher menu',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: p.muted,
                                  fontWeight: FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 18, vertical: 14),
            child: compact
                ? Icon(
                    Icons.lock_outline_rounded,
                    size: 18,
                    color: p.muted,
                  )
                : Row(
                    children: <Widget>[
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: p.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Seus dados ficam neste dispositivo',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: p.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.item,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final _DesktopNav item;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final Color fg = selected ? DesktopPalette.purple : p.muted;
    final Color bg = selected
        ? DesktopPalette.purple.withValues(alpha: 0.16)
        : Colors.transparent;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 0 : 12,
            vertical: 11,
          ),
          child: Row(
            mainAxisAlignment:
                compact ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: <Widget>[
              Icon(selected ? item.selectedIcon : item.icon, size: 20, color: fg),
              if (!compact) ...<Widget>[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected ? p.text : p.muted,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.showMenu,
    required this.onOpenMenu,
    required this.showCollapse,
    required this.collapsed,
    required this.onToggleCollapse,
  });

  final bool showMenu;
  final VoidCallback onOpenMenu;
  final bool showCollapse;
  final bool collapsed;
  final VoidCallback onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final WebEntitlementController web = context.watch<WebEntitlementController>();
    final SettingsController settings = context.watch<SettingsController>();
    final String name = settings.settings.userName.trim();

    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: p.background,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: <Widget>[
          if (showMenu) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/branding/logo.png',
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: onOpenMenu,
              icon: const Icon(Icons.menu_rounded),
              color: p.muted,
              tooltip: 'Menu',
            ),
          ] else if (showCollapse)
            IconButton(
              onPressed: onToggleCollapse,
              icon: Icon(
                collapsed
                    ? Icons.keyboard_double_arrow_right_rounded
                    : Icons.keyboard_double_arrow_left_rounded,
              ),
              color: p.muted,
              tooltip: collapsed ? 'Expandir menu' : 'Recolher menu',
            )
          else
            const SizedBox(width: 36),
          const Spacer(),
          PopupMenuButton<String>(
            tooltip: settings.settings.profileImagePath != null &&
                    settings.settings.profileImagePath!.isNotEmpty
                ? 'Foto de perfil enviada (PNG, JPG, WEBP) ? Clique para trocar'
                : 'Clique para enviar uma foto de perfil (PNG, JPG, WEBP)',
            offset: const Offset(0, 48),
            color: p.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: p.border),
            ),
            onSelected: (String value) async {
              if (value == 'settings') {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                );
              } else if (value == 'uploadPhoto') {
                final String? path = await context
                    .read<MediaService>()
                    .pickImage();
                if (path != null && context.mounted) {
                  context.read<SettingsController>().setProfileImage(path);
                }
              } else if (value == 'removePhoto') {
                settings.setProfileImage(null);
              } else if (value == 'signout') {
                web.signOut();
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        ProfileAvatar(
                          name: name,
                          imagePath: settings.settings.profileImagePath,
                          radius: 14,
                          backgroundColor:
                              DesktopPalette.purple.withValues(alpha: 0.2),
                          foregroundColor: DesktopPalette.purple,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          name.isEmpty ? 'Conta ZOOM' : name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: p.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      web.inPreview
                          ? 'Modo pr?via (sem login)'
                          : (web.user?.email ?? 'N?o conectada'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'uploadPhoto',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.upload_outlined,
                      color: DesktopPalette.purple, size: 20),
                  title: Text('Enviar / trocar foto'),
                  subtitle: Text('PNG, JPG ou WEBP (imagem quadrada)'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (settings.settings.profileImagePath != null &&
                  settings.settings.profileImagePath!.isNotEmpty)
                PopupMenuItem<String>(
                  value: 'removePhoto',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.person_off_outlined,
                        color: p.muted, size: 20),
                    title: const Text('Remover foto'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              PopupMenuItem<String>(
                value: 'settings',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.settings_outlined,
                      color: p.muted, size: 20),
                  title: const Text('Configura??es'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (!web.inPreview)
                const PopupMenuItem<String>(
                  value: 'signout',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.logout,
                        color: DesktopPalette.red, size: 20),
                    title: Text('Sair da conta'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ProfileAvatar(
                  name: name,
                  imagePath: settings.settings.profileImagePath,
                  radius: 18,
                  backgroundColor: DesktopPalette.purple.withValues(alpha: 0.2),
                  foregroundColor: DesktopPalette.purple,
                ),
                if (MediaQuery.sizeOf(context).width >= 900) ...<Widget>[
                  const SizedBox(width: 8),
                  Text(
                    name.isEmpty ? 'Minha conta' : name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: p.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 18, color: p.muted),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerMenu extends StatelessWidget {
  const _DrawerMenu({
    required this.items,
    required this.index,
    required this.onSelect,
  });

  final List<_DesktopNav> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    return Drawer(
      backgroundColor: p.sidebar,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/branding/logo.png',
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'ZOOM',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: p.text,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: <Widget>[
                  for (int i = 0; i < items.length; i++)
                    _SidebarItem(
                      item: items[i],
                      selected: i == index,
                      compact: false,
                      onTap: () => onSelect(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Central de ajuda com orienta??es sobre dados locais e backup.
class _HelpScreen extends StatelessWidget {
  const _HelpScreen();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    const List<(String, String)> faqs = <(String, String)>[
      ('Onde meus dados ficam?',
          'Os dados ficam apenas no seu navegador/dispositivo (armazenamento local). Nada ? enviado para servidores, exceto o login para validar sua assinatura.'),
      ('Como fa?o backup?',
          'Em Configura??es ? Backup dos dados ? Executar backup agora. Guarde o arquivo JSON em local seguro.'),
      ('Posso usar o mesmo backup no celular?',
          'Sim. Baixe o backup neste navegador e restaure no app usando a mesma op??o de restaura??o.'),
      ('O que acontece se eu limpar os dados do navegador?',
          'Os dados locais s?o apagados. Por isso, mantenha backups regulares em local seguro.'),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Central de ajuda',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'D?vidas r?pidas sobre o ZOOM na web.',
                style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
              ),
              const SizedBox(height: 20),
              for (final (String q, String a) in faqs)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        q,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: p.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        a,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: p.muted,
                        ),
                      ),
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
