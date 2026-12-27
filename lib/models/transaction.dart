import 'dart:math';

class TransactionEdit {
  final double previousAmount;
  final String previousReason;
  final DateTime editedAt;
  final String? editNote;

  TransactionEdit({
    required this.previousAmount,
    required this.previousReason,
    required this.editedAt,
    this.editNote,
  });

  TransactionEdit clone() => TransactionEdit(
    previousAmount: previousAmount,
    previousReason: previousReason,
    editedAt: editedAt,
    editNote: editNote,
  );

  Map<String, dynamic> toJson() => {
    'previousAmount': previousAmount,
    'previousReason': previousReason,
    'editedAt': editedAt.toIso8601String(),
    if (editNote != null && editNote!.trim().isNotEmpty) 'editNote': editNote!.trim(),
  };

  factory TransactionEdit.fromJson(Map<String, dynamic> json) {
    final num pAmt = (json['previousAmount'] as num?) ?? 0;
    final String pReason = (json['previousReason'] as String?) ?? '';
    final String dateStr =
        (json['editedAt'] as String?) ?? DateTime.now().toIso8601String();

    return TransactionEdit(
      previousAmount: pAmt.toDouble(),
      previousReason: pReason,
      editedAt: DateTime.tryParse(dateStr) ?? DateTime.now(),
      editNote: json['editNote'] as String?,
    );
  }
}

class Transaction {
  static int _idCounter = 0;
  static final Random _random = Random();

  final String id;
  double amount;
  final DateTime date;
  String reason;
  final List<TransactionEdit> editHistory;
  DateTime updatedAt;

  static String generateId([DateTime? timestamp]) {
    final micros = (timestamp ?? DateTime.now()).toUtc().microsecondsSinceEpoch;
    final seq = _idCounter++;
    final randHex = _random.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
    return 'tx_${micros}_${seq}_$randHex';
  }

  /// Deterministic cross-device ID for legacy transactions saved before `id`
  /// existed. Uses pure-Dart FNV-1a 32-bit hashing so identical legacy entries
  /// produce the same ID across separate processes and devices.
  static String deriveLegacyId({
    required DateTime date,
    required double originalAmount,
    required String originalReason,
  }) {
    final fnvHex = _fnv1a32Hex(originalReason);
    return 'legacy_${date.toUtc().microsecondsSinceEpoch}_${originalAmount.toStringAsFixed(2)}_$fnvHex';
  }

  static String _fnv1a32Hex(String input) {
    int hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit & 0xFF;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
      if (unit > 0xFF) {
        hash ^= (unit >> 8) & 0xFF;
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  Transaction({
    String? id,
    required this.amount,
    required this.date,
    required this.reason,
    List<TransactionEdit>? editHistory,
    DateTime? updatedAt,
  })  : id = (id != null && id.isNotEmpty) ? id : generateId(date),
        editHistory = editHistory ?? [],
        updatedAt = updatedAt ??
            ((editHistory != null && editHistory.isNotEmpty)
                ? editHistory.last.editedAt
                : date);

  bool get isEdited => editHistory.isNotEmpty;

  Transaction clone() => Transaction(
    id: id,
    amount: amount,
    date: date,
    reason: reason,
    editHistory: editHistory.map((e) => e.clone()).toList(),
    updatedAt: updatedAt,
  );

  void correct({
    required double newAmount,
    required String newReason,
    String? note,
  }) {
    final now = DateTime.now();
    editHistory.add(TransactionEdit(
      previousAmount: amount,
      previousReason: reason,
      editedAt: now,
      editNote: note,
    ));
    amount = newAmount;
    reason = newReason;
    updatedAt = now;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': amount,
    'date': date.toIso8601String(), // Standard time string format
    'reason': reason,
    'updatedAt': updatedAt.toIso8601String(),
    if (editHistory.isNotEmpty)
      'editHistory': editHistory.map((e) => e.toJson()).toList(),
  };

  factory Transaction.fromJson(Map<String, dynamic> json) {
    final num parsedAmount = (json['amount'] as num?) ?? 0;
    final String parsedReason = (json['reason'] as String?) ?? 'Manual Entry';
    final String parsedDate =
        (json['date'] as String?) ?? DateTime.now().toIso8601String();
    final DateTime parsedDateTime =
        DateTime.tryParse(parsedDate) ?? DateTime.now();

    final rawHistory = json['editHistory'] as List<dynamic>?;
    final List<TransactionEdit> historyList = rawHistory != null
        ? rawHistory
            .map((item) => TransactionEdit.fromJson(item as Map<String, dynamic>))
            .toList()
        : <TransactionEdit>[];

    final double originalAmount = historyList.isNotEmpty
        ? historyList.first.previousAmount
        : parsedAmount.toDouble();
    final String originalReason = historyList.isNotEmpty
        ? historyList.first.previousReason
        : parsedReason;

    final rawId = json['id'] as String?;
    final String resolvedId = (rawId != null && rawId.trim().isNotEmpty)
        ? rawId.trim()
        : deriveLegacyId(
            date: parsedDateTime,
            originalAmount: originalAmount,
            originalReason: originalReason,
          );

    final rawUpdatedAt = json['updatedAt'] as String?;
    final DateTime resolvedUpdatedAt =
        (rawUpdatedAt != null ? DateTime.tryParse(rawUpdatedAt) : null) ??
            (historyList.isNotEmpty
                ? historyList.last.editedAt
                : parsedDateTime);

    return Transaction(
      id: resolvedId,
      amount: parsedAmount.toDouble(),
      date: parsedDateTime,
      reason: parsedReason,
      editHistory: historyList,
      updatedAt: resolvedUpdatedAt,
    );
  }
}

