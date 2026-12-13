import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/workflow_model.dart';

class WorkflowApiService {
  /// Lists workflows accessible to current user (personal or team).
  static Future<List<WorkflowModel>> getWorkflows({String? teamId}) async {
    final path = teamId != null
        ? '${ApiEndpoints.workflows}?teamId=$teamId'
        : ApiEndpoints.workflows;

    final response = await ApiClient.get(path);
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => WorkflowModel.fromJson(item))
          .toList();
    }
    return [];
  }

  /// Retrieves full workflow details and recent executions.
  static Future<WorkflowModel> getWorkflowDetails(String workflowId) async {
    final response = await ApiClient.get(ApiEndpoints.workflow(workflowId));
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return WorkflowModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to load workflow details');
  }

  /// Creates a new automated multi-step workflow.
  static Future<WorkflowModel> createWorkflow({
    required String name,
    String? description,
    String? teamId,
    required List<WorkflowStepModel> steps,
    String status = 'ACTIVE',
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'status': status,
      'steps': steps.map((s) => s.toJson()).toList(),
    };
    if (description != null) body['description'] = description;
    if (teamId != null) body['teamId'] = teamId;

    final response = await ApiClient.post(ApiEndpoints.workflows, body: body);
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return WorkflowModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to create workflow');
  }

  /// Updates an existing workflow.
  static Future<WorkflowModel> updateWorkflow(
    String workflowId, {
    String? name,
    String? description,
    String? status,
    List<WorkflowStepModel>? steps,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (description != null) body['description'] = description;
    if (status != null) body['status'] = status;
    if (steps != null) body['steps'] = steps.map((s) => s.toJson()).toList();

    final response = await ApiClient.patch(
      ApiEndpoints.workflow(workflowId),
      body: body,
    );
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return WorkflowModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to update workflow');
  }

  /// Deletes a workflow.
  static Future<void> deleteWorkflow(String workflowId) async {
    await ApiClient.delete(ApiEndpoints.workflow(workflowId));
  }

  /// Triggers a live execution of a workflow against an optional document.
  static Future<WorkflowExecutionModel> executeWorkflow(
    String workflowId, {
    String? documentId,
  }) async {
    final body = {'documentId': documentId};

    final response = await ApiClient.post(
      ApiEndpoints.executeWorkflow(workflowId),
      body: body,
    );

    if (response is Map<String, dynamic> &&
        response['execution'] is Map<String, dynamic>) {
      return WorkflowExecutionModel.fromJson(
        response['execution'] as Map<String, dynamic>,
      );
    }
    throw Exception('Failed to execute workflow');
  }

  /// Retrieves execution history and audit logs for a workflow.
  static Future<List<WorkflowExecutionModel>> getWorkflowExecutions(
    String workflowId,
  ) async {
    final response = await ApiClient.get(
      ApiEndpoints.workflowExecutions(workflowId),
    );
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => WorkflowExecutionModel.fromJson(item))
          .toList();
    }
    return [];
  }
}
