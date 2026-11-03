import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (index == 2) {
      // Central Create Button tapped
      CreateOptionsModal.show(context);
      return;
    }
    setState(() {
      _currentTabIndex = index;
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
      backgroundColor: AppColors.background,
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

            // Tab 3: PDF Tools Suite
            const PdfToolsScreen(),

            // Tab 4: Profile & Settings
            const ProfileScreen(),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border, width: 1)),
            boxShadow: [
              BoxShadow(
                color: Color(0x0810264B),
                blurRadius: 10,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: BottomNavigationBar(
            currentIndex: _currentTabIndex,
            onTap: _onTabSelected,
            type: BottomNavigationBarType.fixed,
            selectedItemColor: AppColors.navyPrimary,
            unselectedItemColor: AppColors.textSecondary,
            backgroundColor: Colors.white,
            elevation: 0,
            selectedFontSize: 11,
            unselectedFontSize: 11,
            selectedLabelStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
            items: [
              const BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.folder_outlined),
                activeIcon: Icon(Icons.folder_rounded),
                label: 'Documents',
              ),
              BottomNavigationBarItem(
                icon: Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppColors.navyPrimary, AppColors.royalBlue],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x332563EB),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                label: 'Create',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.auto_fix_normal_outlined),
                activeIcon: Icon(Icons.auto_fix_normal_rounded),
                label: 'Tools',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.person_outline_rounded),
                activeIcon: Icon(Icons.person_rounded),
                label: 'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHomeTab() {
    final docProvider = context.watch<DocumentProvider>();

    return RefreshIndicator(
      onRefresh: () => docProvider.loadDocuments(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Welcome Header & Profile Avatar
            DashboardHeader(onProfileTap: () => _onTabSelected(4)),
            const SizedBox(height: 18),

            // Search Bar with clean alignment
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0510264B),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (val) {
                  if (val.trim().isNotEmpty) {
                    docProvider.setSearchQuery(val.trim());
                    _onTabSelected(1); // Jump to documents library tab
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Search documents, PDFs, drafts...',
                  hintStyle: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textMuted,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: AppColors.royalBlue,
                    size: 22,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(
                      Icons.arrow_forward_rounded,
                      color: AppColors.royalBlue,
                      size: 20,
                    ),
                    onPressed: () {
                      if (_searchController.text.trim().isNotEmpty) {
                        docProvider.setSearchQuery(_searchController.text.trim());
                        _onTabSelected(1);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Storage Summary Card
            const StorageSummaryCard(),
            const SizedBox(height: 22),

            // Quick Actions (New Doc, Image to PDF, Upload, PDF Tools)
            QuickActionsRow(onNavigateToTab: (idx) => _onTabSelected(idx)),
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
