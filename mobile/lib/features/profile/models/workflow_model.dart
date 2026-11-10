class WorkflowStepModel {
  final String id;
  final String name;
  final String type;
  final Map<String, dynamic> config;
  final int order;

  WorkflowStepModel({
    required this.id,
    required this.name,
    required this.type,
    this.config = const {},
    required this.order,
  });

  factory WorkflowStepModel.fromJson(Map<String, dynamic> json) {
    return WorkflowStepModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Step',
      type: json['type'] as String? ?? 'COMPRESS_PDF',
      config: json['config'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(json['config'] as Map)
          : <String, dynamic>{},
      order: (json['order'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'config': config,
      'order': order,
    };
  }
}

class WorkflowExecutionModel {
  final String id;
  final String workflowId;
  final String status;
  final int currentStepIndex;
  final List<dynamic> logs;
  final String? errorMessage;
  final DateTime startedAt;
  final DateTime? completedAt;

  WorkflowExecutionModel({
    required this.id,
    required this.workflowId,
    required this.status,
    required this.currentStepIndex,
    required this.logs,
    this.errorMessage,
    required this.startedAt,
    this.completedAt,
  });

  factory WorkflowExecutionModel.fromJson(Map<String, dynamic> json) {
    return WorkflowExecutionModel(
      id: json['id'] as String? ?? '',
      workflowId: json['workflowId'] as String? ?? '',
      status: json['status'] as String? ?? 'PENDING',
      currentStepIndex: (json['currentStepIndex'] as num?)?.toInt() ?? 0,
      logs: json['logs'] is List ? (json['logs'] as List) : [],
      errorMessage: json['errorMessage'] as String?,
      startedAt: json['startedAt'] != null
          ? DateTime.tryParse(json['startedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'].toString())
          : null,
    );
  }
}

class WorkflowModel {
  final String id;
  final String name;
  final String? description;
  final String status;
  final String? teamId;
  final List<WorkflowStepModel> steps;
  final int executionCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  WorkflowModel({
    required this.id,
    required this.name,
    this.description,
    required this.status,
    this.teamId,
    required this.steps,
    this.executionCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory WorkflowModel.fromJson(Map<String, dynamic> json) {
    final stepsList = <WorkflowStepModel>[];
    if (json['steps'] is List) {
      for (final s in json['steps'] as List) {
        if (s is Map<String, dynamic>) {
          stepsList.add(WorkflowStepModel.fromJson(s));
        }
      }
    }

    final countMap = json['_count'] is Map<String, dynamic>
        ? json['_count'] as Map<String, dynamic>
        : null;

    return WorkflowModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Workflow',
      description: json['description'] as String?,
      status: json['status'] as String? ?? 'ACTIVE',
      teamId: json['teamId'] as String?,
      steps: stepsList,
      executionCount: countMap != null
          ? ((countMap['executions'] as num?)?.toInt() ?? 0)
          : ((json['executionCount'] as num?)?.toInt() ?? 0),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
