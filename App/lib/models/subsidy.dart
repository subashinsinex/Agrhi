class Subsidy {
  final String id;
  final String title;
  final String description;
  final String link;
  final String stateName;
  final String? applicationClosesOn;

  Subsidy({
    required this.id,
    required this.title,
    required this.description,
    required this.link,
    required this.stateName,
    this.applicationClosesOn,
  });

  factory Subsidy.fromJson(Map<String, dynamic> json) {
    return Subsidy(
      id: json['id']?.toString() ?? '0',
      title: json['title'] ?? 'Untitled',
      description: json['description'] ?? '',
      link: json['link'] ?? '',
      stateName: json['state_name'] ?? '',
      applicationClosesOn: json['application_closes_on'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'link': link,
      'state_name': stateName,
      'application_closes_on': applicationClosesOn,
    };
  }

  bool hasEnded(DateTime now) {
    final deadline = DateTime.tryParse('${applicationClosesOn ?? ''}T00:00:00Z');
    if (deadline == null) return false;
    final indiaTime = now.toUtc().add(const Duration(hours: 5, minutes: 30));
    final today = DateTime.utc(indiaTime.year, indiaTime.month, indiaTime.day);
    return deadline.isBefore(today);
  }
}
