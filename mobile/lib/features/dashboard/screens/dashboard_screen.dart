import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../shared/widgets/app_search_bar.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/screens/documents_screen.dart';
import '../../pdf_tools/screens/pdf_tools_screen.dart';
import '../../profile/screens/profile_screen.dart';
import '../widgets/create_options_modal.dart';
import '../widgets/dashboard_header.dart';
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
  final _searchController = TextEditingController();
  PdfToolCategory _toolsInitialCategory = PdfToolCategory.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onTabSelected(int index, [PdfToolCategory? toolCategory]) {
    if (index == 2) {
      // Central Create Floating Button tapped
      CreateOptionsModal.show(context);
      return;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _currentTabIndex == 2 ? 0 : _currentTabIndex,
          children: [
            // Tab 0: Home Dashboard
            _buildHomeTab(),

            // Tab 1: Documents Library
            const DocumentsScreen(),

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
            border: Border(top: BorderSide(color: AppColors.borderColor(context), width: 1.0)),
            boxShadow: AppColors.subtleShadow,
          ),
          child: BottomNavigationBar(
            currentIndex: _currentTabIndex,
            onTap: (idx) => _onTabSelected(idx),
            type: BottomNavigationBarType.fixed,
            selectedItemColor: AppColors.primary,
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
                icon: const Icon(Icons.folder_outlined),
                activeIcon: const Icon(Icons.folder_rounded),
                label: context.l10n.tabDocuments,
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
                      color: Colors.white,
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
    );
  }

  Widget _buildHomeTab() {
    final docProvider = context.watch<DocumentProvider>();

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

            // Modern Search Bar
            AppSearchBar(
              controller: _searchController,
              hintText: context.l10n.searchPlaceholder,
              onChanged: (val) {
                // Handled on submission or filter
              },
              showFilterButton: true,
              onFilterTap: () {
                _onTabSelected(1); // Jump to documents library with filter
              },
              onClear: () {
                docProvider.setSearchQuery('');
              },
            ),
            const SizedBox(height: 18),

            // Storage Summary Cards (Local Vault & Cloud Vault)
            const StorageSummaryCard(),
            const SizedBox(height: 22),

            // Quick Actions & 7 Tool Categories
            QuickActionsRow(
              onNavigateToTab: (idx, [cat]) => _onTabSelected(idx, cat),
            ),
            const SizedBox(height: 22),

            // Recent Documents Section
            RecentDocumentsSection(onViewAll: () => _onTabSelected(1)),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
