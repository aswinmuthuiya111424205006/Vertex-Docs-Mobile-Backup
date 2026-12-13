import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/providers/document_search_provider.dart';
import '../../pdf_tools/screens/pdf_tools_screen.dart';
import '../../profile/screens/profile_screen.dart';
import '../widgets/create_options_modal.dart';
import '../widgets/dashboard_header.dart';
import '../widgets/home_smart_search_section.dart';
import '../widgets/quick_actions_row.dart';
import '../widgets/recent_documents_section.dart';
import '../widgets/storage_summary_card.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _currentTabIndex = 0;
  final List<int> _tabHistory = [0];
  PdfToolCategory _toolsInitialCategory = PdfToolCategory.all;
  DocumentSearchProvider? _fallbackSearchProvider;
  String? _lastSyncedUserId;
  int _lastSyncedDocHash = -1;

  DocumentSearchProvider _resolveSearchProvider(BuildContext context) {
    try {
      return Provider.of<DocumentSearchProvider>(context, listen: false);
    } catch (_) {
      return _fallbackSearchProvider ??= DocumentSearchProvider();
    }
  }

  void _syncSearchIndex(
    DocumentProvider docProvider,
    DocumentSearchProvider searchProvider,
  ) {
    final hash = Object.hashAll([
      docProvider.currentUserId,
      docProvider.documents.length,
      ...docProvider.documents
          .take(20)
          .map(
            (d) =>
                '${d.id}:${d.title}:${d.updatedAt.millisecondsSinceEpoch}:${d.syncStatus.name}:${d.folder}',
          ),
      docProvider.favoriteDocumentIds.length,
      docProvider.recentlyOpenedDocumentIds.length,
    ]);
    if (hash != _lastSyncedDocHash ||
        _lastSyncedUserId != docProvider.currentUserId) {
      _lastSyncedDocHash = hash;
      final userChanged = _lastSyncedUserId != docProvider.currentUserId;
      _lastSyncedUserId = docProvider.currentUserId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        searchProvider.syncDocuments(
          docProvider.documents,
          userId: docProvider.currentUserId,
          favoriteIds: docProvider.favoriteDocumentIds,
          recentlyOpenedIds: docProvider.recentlyOpenedDocumentIds,
        );
        if (userChanged) {
          searchProvider.loadHistory(userId: docProvider.currentUserId);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = context.read<AuthProvider>().currentUser;
      if (user != null) {
        final docProvider = context.read<DocumentProvider>();
        if (docProvider.currentUserId != user.id) {
          docProvider.setUserId(user.id);
          docProvider.updateSubscriptionStatus(
            user.hasCloudAccess,
            user.storagePlan,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _fallbackSearchProvider?.dispose();
    super.dispose();
  }

  void _onTabSelected(int index, [PdfToolCategory? toolCategory]) {
    if (index == 2) {
      // Central Create Floating Button tapped
      CreateOptionsModal.show(context);
      return;
    }
    if (_currentTabIndex != index) {
      _tabHistory.add(index);
    }
    setState(() {
      _currentTabIndex = index;
      if (toolCategory != null) {
        _toolsInitialCategory = toolCategory;
      }
    });

    // Refresh live storage metrics and documents when returning to Home or Documents tab
    if (index == 0 || index == 1) {
      final docProvider = context.read<DocumentProvider>();
      docProvider.refreshStorageMetrics();
      if (index == 1) {
        docProvider.loadDocuments();
      }
    }
  }

  Future<bool> _showExitConfirmationDialog(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceCardColor(ctx),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.borderColor(ctx), width: 1.0),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.exit_to_app_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Exit JM Doxs',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(ctx),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to exit JM Doxs?',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondaryColor(ctx),
            height: 1.4,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Stay',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textColor(ctx),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Exit',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        // Clean up redundant entries from tab history matching current tab
        while (_tabHistory.isNotEmpty && _tabHistory.last == _currentTabIndex) {
          _tabHistory.removeLast();
        }

        if (_tabHistory.isNotEmpty) {
          final previousTab = _tabHistory.removeLast();
          setState(() {
            _currentTabIndex = previousTab;
          });
          if (previousTab == 0 || previousTab == 1) {
            final docProvider = context.read<DocumentProvider>();
            docProvider.refreshStorageMetrics();
            if (previousTab == 1) {
              docProvider.loadDocuments();
            }
          }
          return;
        }

        // If not on Home tab (0), return to Home tab
        if (_currentTabIndex != 0) {
          setState(() {
            _currentTabIndex = 0;
            _tabHistory.clear();
          });
          final docProvider = context.read<DocumentProvider>();
          docProvider.refreshStorageMetrics();
          return;
        }

        // We are on the root Home screen: Show exit confirmation dialog
        final shouldExit = await _showExitConfirmationDialog(context);
        if (shouldExit && context.mounted) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundColor(context),
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _currentTabIndex == 2 ? 0 : _currentTabIndex,
            children: [
              // Tab 0: Home Dashboard
              _buildHomeTab(),

              // Tab 1: Vertex AI Agent Home Screen
              VertexAiDashboardScreen(
                onNavigateToTools: () => _onTabSelected(3),
                onBackToHome: () => _onTabSelected(0),
              ),

              // Placeholder for index 2 (modal trigger)
              const SizedBox(),

              // Tab 3: PDF Tools Suite with active category key
              PdfToolsScreen(
                key: ValueKey(_toolsInitialCategory),
                initialCategory: _toolsInitialCategory,
              ),

              // Tab 4: Profile & Settings
              const ProfileScreen(),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceCardColor(context),
              border: Border(
                top: BorderSide(
                  color: AppColors.borderColor(context),
                  width: 1.0,
                ),
              ),
              boxShadow: AppColors.subtleShadow,
            ),
            child: BottomNavigationBar(
              currentIndex: _currentTabIndex,
              onTap: (idx) => _onTabSelected(idx),
              type: BottomNavigationBarType.fixed,
              selectedItemColor: AppColors.selectedNavigationColor(context),
              unselectedItemColor: AppColors.textSecondaryColor(context),
              backgroundColor: AppColors.surfaceCardColor(context),
              elevation: 0,
              selectedFontSize: 11,
              unselectedFontSize: 11,
              selectedLabelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.1,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              items: [
                BottomNavigationBarItem(
                  icon: const Icon(Icons.home_outlined),
                  activeIcon: const Icon(Icons.home_rounded),
                  label: context.l10n.tabHome,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.smart_toy_outlined),
                  activeIcon: const Icon(Icons.smart_toy_rounded),
                  label: context.l10n.tabAiAgent,
                ),
                BottomNavigationBarItem(
                  icon: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      shape: BoxShape.circle,
                      boxShadow: AppColors.primaryGlow,
                      border: Border.all(
                        color: AppColors.surfaceCardColor(context),
                        width: 2.2,
                      ),
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  label: context.l10n.tabCreate,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.auto_fix_normal_outlined),
                  activeIcon: const Icon(Icons.auto_fix_normal_rounded),
                  label: context.l10n.tabTools,
                ),
                BottomNavigationBarItem(
                  icon: const Icon(Icons.person_outline_rounded),
                  activeIcon: const Icon(Icons.person_rounded),
                  label: context.l10n.tabProfile,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeTab() {
    final docProvider = context.watch<DocumentProvider>();
    final docSearchProvider = _resolveSearchProvider(context);
    _syncSearchIndex(docProvider, docSearchProvider);

    if (docProvider.isLoading && docProvider.documents.isEmpty) {
      return const SafeArea(child: AppSkeletonDashboard());
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => docProvider.loadDocuments(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Welcome Header & Profile Avatar & Notifications
            DashboardHeader(onProfileTap: () => _onTabSelected(4)),
            const SizedBox(height: 12),

            // Cloud sync & connectivity state indicator
            if (docProvider.isSyncing)
              const AppCloudConnectionIndicator(
                isOffline: false,
                isSyncing: true,
              ),

            // Unified Smart Search + Preserved Dashboard Sections
            ListenableBuilder(
              listenable: docSearchProvider,
              builder: (context, _) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    HomeSmartSearchSection(
                      searchProvider: docSearchProvider,
                      onOpenAllDocuments: () =>
                          Navigator.of(context).pushNamed('/documents'),
                    ),
                    const SizedBox(height: 18),
                    if (!docSearchProvider.isSearchActive) ...[
                      // Storage Summary Cards (Local Vault & Cloud Vault)
                      const StorageSummaryCard(),
                      const SizedBox(height: 22),

                      // Quick Actions & 7 Tool Categories
                      QuickActionsRow(
                        onNavigateToTab: (idx, [cat]) =>
                            _onTabSelected(idx, cat),
                      ),
                      const SizedBox(height: 22),

                      // Recent Documents Section
                      RecentDocumentsSection(
                        onViewAll: () =>
                            Navigator.of(context).pushNamed('/documents'),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
