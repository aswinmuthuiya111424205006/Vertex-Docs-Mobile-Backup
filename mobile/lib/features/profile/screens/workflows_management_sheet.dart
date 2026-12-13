import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../models/workflow_model.dart';
import '../services/workflow_api_service.dart';

class WorkflowsManagementSheet extends StatefulWidget {
  const WorkflowsManagementSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const WorkflowsManagementSheet(),
    );
  }

  @override
  State<WorkflowsManagementSheet> createState() =>
      _WorkflowsManagementSheetState();
}

class _WorkflowsManagementSheetState extends State<WorkflowsManagementSheet> {
  List<WorkflowModel> _workflows = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadWorkflows();
  }

  Future<void> _loadWorkflows() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final workflows = await WorkflowApiService.getWorkflows();
      if (mounted) {
        setState(() {
          _workflows = workflows;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  void _showCreateWorkflowDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CreateWorkflowSheet(onWorkflowCreated: _loadWorkflows),
    );
  }

  Future<void> _executeWorkflow(WorkflowModel wf) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _WorkflowExecutionProgressDialog(
        workflow: wf,
        onFinished: _loadWorkflows,
      ),
    );
  }

  void _showExecutionHistory(WorkflowModel wf) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _WorkflowHistorySheet(workflowId: wf.id, workflowName: wf.name),
    );
  }

  Future<void> _toggleStatus(WorkflowModel wf) async {
    final nextStatus = wf.status == 'ACTIVE' ? 'PAUSED' : 'ACTIVE';
    try {
      await WorkflowApiService.updateWorkflow(wf.id, status: nextStatus);
      if (mounted) {
        _loadWorkflows();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update status: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _deleteWorkflow(WorkflowModel wf) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Workflow?'),
        content: Text('Delete "${wf.name}" and remove execution tracking?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await WorkflowApiService.deleteWorkflow(wf.id);
      if (mounted) {
        _loadWorkflows();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  IconData _getStepIcon(String type) {
    switch (type) {
      case 'COMPRESS_PDF':
        return Icons.compress_rounded;
      case 'ADD_WATERMARK':
        return Icons.branding_watermark_rounded;
      case 'SIGN_PDF':
        return Icons.draw_rounded;
      case 'SUMMARIZE_AI':
        return Icons.auto_awesome;
      case 'CONVERT_FORMAT':
        return Icons.transform_rounded;
      case 'PROTECT_PDF':
        return Icons.lock_outline_rounded;
      default:
        return Icons.play_arrow_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.alt_route_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Automated Workflows',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Multi-step PDF optimization and publishing pipelines',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Create Workflow',
                    icon: const Icon(
                      Icons.add_circle_rounded,
                      color: AppColors.primary,
                      size: 28,
                    ),
                    onPressed: _showCreateWorkflowDialog,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : _errorMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      ),
                    )
                  : _workflows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.alt_route_rounded,
                              size: 48,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No Workflows Configured',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Chain document actions together: auto-compress, watermark, and publish in one tap.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 20),
                            ElevatedButton.icon(
                              onPressed: _showCreateWorkflowDialog,
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Create Workflow'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 16,
                      ),
                      itemCount: _workflows.length,
                      itemBuilder: (ctx, index) {
                        final wf = _workflows[index];
                        final isPaused = wf.status == 'PAUSED';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isPaused
                                  ? AppColors.border
                                  : AppColors.primary.withValues(alpha: 0.3),
                            ),
                            boxShadow: AppColors.subtleShadow,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      wf.name,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: isPaused
                                            ? AppColors.textSecondary
                                            : AppColors.text,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isPaused
                                          ? AppColors.borderSubtle
                                          : AppColors.success.withValues(
                                              alpha: 0.12,
                                            ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      wf.status,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: isPaused
                                            ? AppColors.textSecondary
                                            : AppColors.success,
                                      ),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (action) {
                                      if (action == 'toggle') _toggleStatus(wf);
                                      if (action == 'history')
                                        _showExecutionHistory(wf);
                                      if (action == 'delete')
                                        _deleteWorkflow(wf);
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'toggle',
                                        child: Text(
                                          isPaused
                                              ? 'Activate Workflow'
                                              : 'Pause Workflow',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'history',
                                        child: Text('Execution History'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Text(
                                          'Delete',
                                          style: TextStyle(
                                            color: AppColors.error,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (wf.description != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  wf.description!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: wf.steps.map((step) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.background,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _getStepIcon(step.type),
                                          size: 14,
                                          color: AppColors.primary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          step.name,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${wf.executionCount} total ${wf.executionCount == 1 ? "run" : "runs"}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      TextButton.icon(
                                        onPressed: () =>
                                            _showExecutionHistory(wf),
                                        icon: const Icon(
                                          Icons.history_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Logs',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      ElevatedButton.icon(
                                        onPressed: isPaused
                                            ? null
                                            : () => _executeWorkflow(wf),
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Run',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 6,
                                          ),
                                          minimumSize: Size.zero,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateWorkflowSheet extends StatefulWidget {
  final VoidCallback onWorkflowCreated;

  const _CreateWorkflowSheet({required this.onWorkflowCreated});

  @override
  State<_CreateWorkflowSheet> createState() => _CreateWorkflowSheetState();
}

class _CreateWorkflowSheetState extends State<_CreateWorkflowSheet> {
  final _nameController = TextEditingController(text: 'Fast Optimize & Stamp');
  final _descController = TextEditingController(
    text: 'Automatic compression and confidentiality watermark',
  );
  final List<WorkflowStepModel> _steps = [
    WorkflowStepModel(
      id: '1',
      name: 'Compress Stream',
      type: 'COMPRESS_PDF',
      order: 0,
    ),
    WorkflowStepModel(
      id: '2',
      name: 'Stamp Watermark',
      type: 'ADD_WATERMARK',
      order: 1,
    ),
  ];
  bool _isSaving = false;

  void _addStep() {
    final actions = [
      {'name': 'Compress Stream', 'type': 'COMPRESS_PDF'},
      {'name': 'Apply Watermark', 'type': 'ADD_WATERMARK'},
      {'name': 'Digital Signature', 'type': 'SIGN_PDF'},
      {'name': 'AI Summary Digest', 'type': 'SUMMARIZE_AI'},
      {'name': 'Password Protection', 'type': 'PROTECT_PDF'},
      {'name': 'Notify Email', 'type': 'NOTIFY_USER'},
    ];

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(20),
        children: actions.map((act) {
          return ListTile(
            title: Text(act['name']!),
            subtitle: Text('Action: ${act['type']}'),
            trailing: const Icon(
              Icons.add_circle_outline_rounded,
              color: AppColors.primary,
            ),
            onTap: () {
              setState(() {
                _steps.add(
                  WorkflowStepModel(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    name: act['name']!,
                    type: act['type']!,
                    order: _steps.length,
                  ),
                );
              });
              Navigator.of(ctx).pop();
            },
          );
        }).toList(),
      ),
    );
  }

  Future<void> _submitWorkflow() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    if (_steps.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Workflow must contain at least 1 action step'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      await WorkflowApiService.createWorkflow(
        name: name,
        description: _descController.text.trim().isNotEmpty
            ? _descController.text.trim()
            : null,
        steps: _steps,
        status: 'ACTIVE',
      );

      if (mounted) {
        Navigator.of(context).pop();
        widget.onWorkflowCreated();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Create Automated Workflow',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Workflow Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              decoration: const InputDecoration(
                labelText: 'Description (Optional)',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'PIPELINE STEPS',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                TextButton.icon(
                  onPressed: _addStep,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Step', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            ..._steps.asMap().entries.map((entry) {
              final idx = entry.key;
              final step = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: AppColors.primary,
                      child: Text(
                        '${idx + 1}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        step.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.remove_circle_outline,
                        color: AppColors.error,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _steps.removeAt(idx)),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _isSaving ? null : _submitWorkflow,
              child: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Save & Activate Workflow'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkflowExecutionProgressDialog extends StatefulWidget {
  final WorkflowModel workflow;
  final VoidCallback onFinished;

  const _WorkflowExecutionProgressDialog({
    required this.workflow,
    required this.onFinished,
  });

  @override
  State<_WorkflowExecutionProgressDialog> createState() =>
      _WorkflowExecutionProgressDialogState();
}

class _WorkflowExecutionProgressDialogState
    extends State<_WorkflowExecutionProgressDialog> {
  bool _isRunning = true;
  String _statusMessage = 'Initializing pipeline...';
  List<dynamic> _logs = [];

  @override
  void initState() {
    super.initState();
    _triggerRun();
  }

  Future<void> _triggerRun() async {
    try {
      final execution = await WorkflowApiService.executeWorkflow(
        widget.workflow.id,
      );
      if (mounted) {
        setState(() {
          _isRunning = false;
          _statusMessage = 'Workflow executed successfully!';
          _logs = execution.logs;
        });
        widget.onFinished();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRunning = false;
          _statusMessage = 'Execution failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Running "${widget.workflow.name}"'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isRunning) ...[
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 16),
            Text(
              _statusMessage,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ] else ...[
            const Icon(
              Icons.check_circle_rounded,
              color: AppColors.success,
              size: 40,
            ),
            const SizedBox(height: 10),
            Text(
              _statusMessage,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: ListView(
                shrinkWrap: true,
                children: _logs.map((log) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.0),
                    child: Text(
                      '• ${log['stepName'] ?? "Step"}: ${log['status'] ?? "OK"}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (!_isRunning)
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
      ],
    );
  }
}

class _WorkflowHistorySheet extends StatefulWidget {
  final String workflowId;
  final String workflowName;

  const _WorkflowHistorySheet({
    required this.workflowId,
    required this.workflowName,
  });

  @override
  State<_WorkflowHistorySheet> createState() => _WorkflowHistorySheetState();
}

class _WorkflowHistorySheetState extends State<_WorkflowHistorySheet> {
  List<WorkflowExecutionModel> _executions = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final list = await WorkflowApiService.getWorkflowExecutions(
        widget.workflowId,
      );
      if (mounted) {
        setState(() {
          _executions = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Execution History for "${widget.workflowName}"',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : _executions.isEmpty
                  ? const Center(
                      child: Text(
                        'No runs recorded yet.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(20),
                      itemCount: _executions.length,
                      itemBuilder: (ctx, idx) {
                        final exec = _executions[idx];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Run #${_executions.length - idx}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    exec.status,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                      color: exec.status == 'COMPLETED'
                                          ? AppColors.success
                                          : AppColors.error,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Started: ${exec.startedAt.toLocal().toString().substring(0, 19)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (exec.logs.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  '${exec.logs.length} pipeline steps executed successfully',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
