import 'package:ledger_app/models/friend.dart';
import 'package:ledger_app/models/transaction.dart';

/// Made-up friends, dated relative to today so the demo never looks stale.
List<Friend> buildSampleFriends() {
  final now = DateTime.now();

  Friend friend(String name, List<(double, String, int)> entries) {
    final result = Friend(id: Friend.generateId(), name: name);
    for (final (amount, reason, daysAgo) in entries) {
      result.addTransaction(
        Transaction(
          amount: amount,
          reason: reason,
          date: now.subtract(Duration(days: daysAgo, hours: 2)),
        ),
      );
    }
    result.isArchived = result.hasZeroBalance;
    return result;
  }

  final yassine = friend('Yassine', [
    (120, 'Football pitch', 40),
    (-120, 'Settled up', 35),
    (300, 'Train tickets', 21),
    (-180, 'Groceries', 20),
    (-120, 'Settled up', 18),
    (250, 'Weekend trip', 5),
    (-60, 'Pizza night', 2),
    (85.5, 'Taxi home', 0),
  ]);
  // One corrected entry, to show the edit history.
  yassine.correctTransaction(yassine.transactions[5], 260, 'Weekend trip');

  return [
    yassine,
    friend('Salma', [(-340, 'Concert ticket', 3)]),
    friend('Omar', [(1250, 'Laptop repair', 1)]),
    friend('Imane', [(800, 'Rent share', 12), (-150, 'Dinner', 9)]),
    friend('Mehdi', [(-75, 'Lunch', 6)]),
    friend('Nadia', [(45, 'Books', 30)]),
    friend('Karim', [(200, 'Hotel', 60), (-200, 'Settled up', 50)]),
  ];
}
