enum LifeStage {
  kids(serialized: 'child', label: 'Kids'),
  teens(serialized: 'teen', label: 'Teens'),
  college(serialized: 'college', label: 'College'),
  // Stored as 'working' so saved data, backups and older app copies still
  // read it; only the label says Adult.
  adult(serialized: 'working', label: 'Adult');

  const LifeStage({required this.serialized, required this.label});

  final String serialized;
  final String label;

  static LifeStage fromStorage(String? value) {
    for (final stage in values) {
      if (stage.serialized == value) return stage;
    }
    return LifeStage.college;
  }
}
