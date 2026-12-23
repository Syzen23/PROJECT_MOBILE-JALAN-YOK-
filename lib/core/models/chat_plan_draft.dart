import 'package:flutter/foundation.dart';
import 'destination_model.dart';
import '../data/vehicle_database.dart';

class ChatVehicleMatch {
  const ChatVehicleMatch({
    required this.make,
    required this.isMotorcycle,
    this.modelQuery,
    this.vehicle,
  });

  final String make;
  final bool isMotorcycle;
  final String? modelQuery;
  final VehicleEntry? vehicle;
}

class ChatBudgetAllocation {
  const ChatBudgetAllocation({
    required this.transport,
    required this.lodgingPerNight,
    required this.lodgingTotal,
    required this.mealPerPerson,
    required this.mealTotal,
    required this.tickets,
    required this.souvenirs,
    required this.other,
  });

  final int transport;
  final int lodgingPerNight;
  final int lodgingTotal;
  final int mealPerPerson;
  final int mealTotal;
  final int tickets;
  final int souvenirs;
  final int other;
}

/// Draft sementara untuk memindahkan konteks chat ke tab Perencanaan.
class ChatPlanDraft {
  const ChatPlanDraft({
    required this.budget,
    required this.passengers,
    required this.days,
    required this.transport,
    required this.userRequests,
    this.originQuery,
  });

  final int budget;
  final int passengers;
  final int days;
  final String? transport;
  final String userRequests;
  final String? originQuery;

  /// Budget-only drafts start with public transport and let the user review
  /// or change that assumption before calculating the trip.
  String? get suggestedTransport => transport ?? (budget > 0 ? 'Bus' : null);

  ChatVehicleMatch? matchVehicle(
    List<VehicleEntry> vehicles, {
    String? transportOverride,
  }) {
    final chosenTransport = transportOverride ?? transport;
    if (chosenTransport == 'Bus' || chosenTransport == 'Kereta') return null;
    final available = vehicles.where(
      (vehicle) =>
          chosenTransport == null ||
          vehicle.isMotorcycle == (chosenTransport == 'Motor'),
    );
    final makes = available.map((vehicle) => vehicle.make).toSet();
    const genericModelWords = {
      'sport',
      'matic',
      'hybrid',
      'turbo',
      'sedan',
      'manual',
      'motor',
      'mobil',
    };

    for (final request in userRequests.split('\n')) {
      final mentionedMakes = makes
          .where((make) => _containsTerm(request, make))
          .toList();
      final modelMatches = available
          .where((vehicle) {
            final words = vehicle.model.toLowerCase().split(
              RegExp(r'[^a-z0-9]+'),
            );
            return words.any(
              (word) =>
                  word.length >= 4 &&
                  !genericModelWords.contains(word) &&
                  _containsTerm(request, word),
            );
          })
          .where(
            (vehicle) =>
                mentionedMakes.isEmpty ||
                mentionedMakes.any(
                  (make) => make.toLowerCase() == vehicle.make.toLowerCase(),
                ),
          )
          .toList();

      if (modelMatches.isNotEmpty) {
        final kinds = modelMatches
            .map((vehicle) => vehicle.isMotorcycle)
            .toSet();
        final modelMakes = modelMatches
            .map((vehicle) => vehicle.make.toLowerCase())
            .toSet();
        if (kinds.length != 1 || modelMakes.length != 1) return null;
        final first = modelMatches.first;
        final matchedWord = first.model
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .firstWhere(
              (word) =>
                  word.length >= 4 &&
                  !genericModelWords.contains(word) &&
                  _containsTerm(request, word),
            );
        return ChatVehicleMatch(
          make: first.make,
          isMotorcycle: first.isMotorcycle,
          modelQuery: matchedWord,
          vehicle:
              modelMatches.length == 1 && _containsTerm(request, first.model)
              ? first
              : null,
        );
      }
      if (mentionedMakes.length == 1) {
        final make = mentionedMakes.single;
        final kinds = available
            .where((vehicle) => vehicle.make == make)
            .map((vehicle) => vehicle.isMotorcycle)
            .toSet();
        if (kinds.length != 1) return null;
        return ChatVehicleMatch(make: make, isMotorcycle: kinds.single);
      }
      if (mentionedMakes.length > 1) return null;
    }
    return null;
  }

  static bool _containsTerm(String text, String term) => RegExp(
    '(^|[^a-z0-9])${RegExp.escape(term.toLowerCase())}(?=\$|[^a-z0-9])',
  ).hasMatch(text);

  Destination? matchDestination(List<Destination> options) {
    const generic = {
      'gunung',
      'pantai',
      'taman',
      'pulau',
      'wisata',
      'air',
      'terjun',
      'danau',
    };
    for (final request in userRequests.split('\n')) {
      final exact = options.where((destination) {
        final title = destination.title.toLowerCase();
        return RegExp(
          '(^|[^a-z0-9])${RegExp.escape(title)}(?=\$|[^a-z0-9])',
        ).hasMatch(request);
      }).toList();
      if (exact.length == 1) return exact.single;
      if (exact.length > 1) return exact.first;

      final partial = options.where((destination) {
        final words = destination.title.toLowerCase().split(RegExp(r'\W+'));
        return words.any(
          (word) =>
              word.length >= 4 &&
              !generic.contains(word) &&
              RegExp(
                '(^|[^a-z0-9])${RegExp.escape(word)}(?=\$|[^a-z0-9])',
              ).hasMatch(request),
        );
      }).toList();
      if (partial.length == 1) return partial.single;
      // If the user asked for a category (for example, a beach) and the AI
      // listed several matching places, use the first recommendation as a
      // reviewable draft selection.
      if (partial.length > 1) return partial.first;
    }
    return null;
  }

  ChatBudgetAllocation get allocation {
    int roundDown(double value) => (value ~/ 1000) * 1000;
    final overnight = days > 1;
    final nights = overnight ? days - 1 : 0;
    final transportAmount = roundDown(budget * (overnight ? .25 : .30));
    final lodgingBudget = roundDown(budget * (overnight ? .25 : 0));
    final lodgingPerNight = nights == 0 ? 0 : roundDown(lodgingBudget / nights);
    final mealBudget = roundDown(budget * (overnight ? .25 : .20));
    final mealLimit = (mealBudget ~/ (passengers * days * 3)).clamp(0, 75000);
    final mealPerPerson = (mealLimit ~/ 1000) * 1000;
    final mealTotal = mealPerPerson * passengers * days * 3;
    final tickets = roundDown(budget * (overnight ? .12 : .20));
    final souvenirs = roundDown(budget * .05);
    final lodgingTotal = lodgingPerNight * nights;
    final used =
        transportAmount + lodgingTotal + mealTotal + tickets + souvenirs;
    return ChatBudgetAllocation(
      transport: transportAmount,
      lodgingPerNight: lodgingPerNight,
      lodgingTotal: lodgingTotal,
      mealPerPerson: mealPerPerson,
      mealTotal: mealTotal,
      tickets: tickets,
      souvenirs: souvenirs,
      other: budget - used,
    );
  }

  Map<String, String> get formValues {
    if (budget <= 0) {
      return {'penumpang': passengers.toString(), 'durasi': days.toString()};
    }
    final split = allocation;
    final chosenTransport = suggestedTransport;
    final privateVehicle =
        chosenTransport == 'Mobil' || chosenTransport == 'Motor';
    final publicVehicle =
        chosenTransport == 'Bus' || chosenTransport == 'Kereta';
    return {
      'budget': budget.toString(),
      'penumpang': passengers.toString(),
      'durasi': days.toString(),
      'tiketTransport': publicVehicle ? split.transport.toString() : '',
      'bbm': privateVehicle ? (chosenTransport == 'Motor' ? '45' : '12') : '',
      'jarak': '',
      'tol': '',
      'hargaPenginapan': split.lodgingPerNight.toString(),
      'jumlahMalam': (days - 1).toString(),
      'jumlahKamar': '1',
      'makan': split.mealPerPerson.toString(),
      'tiket': split.tickets.toString(),
      'parkir': '0',
      'olehOleh': split.souvenirs.toString(),
      'lainnya': (split.other + (!publicVehicle ? split.transport : 0))
          .toString(),
    };
  }

  static ChatPlanDraft? fromMessages(List<Map<String, String>> messages) {
    final userMessages = messages
        .where((message) => message['role'] == 'user')
        .map((message) => message['content'] ?? '')
        .toList();
    if (userMessages.isEmpty) return null;

    // Keep user statements last so they win when they correct an AI
    // suggestion. Assistant replies are still useful for a budget estimate,
    // destination recommendation, or trip detail discussed in the chat.
    final userRequests = userMessages.reversed.toList();
    final assistantReplies = messages
        .where((message) => message['role'] == 'assistant')
        .map((message) => message['content'] ?? '')
        .toList()
        .reversed
        .toList();
    final discussion = messages
        .where(
          (message) =>
              message['role'] == 'user' || message['role'] == 'assistant',
        )
        .map((message) => message['content'] ?? '')
        .toList();

    int? findLatestBudget(Iterable<String> source) {
      for (final message in source) {
        final value = _findBudget(message);
        if (value != null) return value;
      }
      return null;
    }

    final budget =
        findLatestBudget(userRequests) ?? findLatestBudget(assistantReplies);
    final request = discussion.join(' ').toLowerCase();
    String? origin;
    final originPattern = RegExp(
      r'(?:berangkat\s+)?dari\s+([a-zA-Z ]+?)(?=\s+(?:ke|menuju|naik|pakai|dengan|budget|anggaran|untuk|selama|pantai|gunung|ada|mau|tujuan|\d)|[,.;]|$)',
      caseSensitive: false,
    );
    for (final message in [...userRequests, ...assistantReplies]) {
      final match = originPattern.firstMatch(message);
      if (match != null) {
        origin = match.group(1)!.trim();
        break;
      }
    }
    final people = _lastCount(
      request,
      RegExp(
        r'(\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s*(?:orang|penumpang|peserta)',
      ),
    );
    final days = _lastCount(
      request,
      RegExp(
        r'(\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s*hari',
      ),
    );
    final nights = _lastCount(
      request,
      RegExp(
        r'(\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s*malam',
      ),
    );
    final transportMentions = RegExp(
      r'\b(kereta|bus|motor|mobil)\b',
    ).allMatches(request).toList();
    final lastTransport = transportMentions.isEmpty
        ? null
        : transportMentions.last.group(1)!;
    final transport = lastTransport == null
        ? null
        : '${lastTransport[0].toUpperCase()}${lastTransport.substring(1)}';

    return ChatPlanDraft(
      budget: budget ?? 0,
      passengers: (_parseCount(people) ?? 1).clamp(1, 20),
      days: (_parseCount(days) ?? ((_parseCount(nights) ?? 0) + 1)).clamp(
        1,
        30,
      ),
      transport: transport,
      userRequests: discussion.reversed.join('\n').toLowerCase(),
      originQuery: origin,
    );
  }

  static int? _findBudget(String text) {
    final labeled = RegExp(
      r'(?:budget|anggaran|dana|uang|rp\.?)[^\d]{0,18}(\d[\d.,]*)\s*(juta|jt|ribu|rb)?',
      caseSensitive: false,
    );
    final match = labeled.firstMatch(text);
    if (match != null) return _money(match.group(1)!, match.group(2));

    final amount = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(juta|jt|ribu|rb)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (amount != null) return _money(amount.group(1)!, amount.group(2));

    final writtenAmount = RegExp(
      r'\b(setengah|sepuluh|sembilan|delapan|tujuh|enam|lima|empat|tiga|dua|satu|se)\s*(juta|ribu)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (writtenAmount == null) return null;
    const numbers = {
      'setengah': 0.5,
      'se': 1.0,
      'satu': 1.0,
      'dua': 2.0,
      'tiga': 3.0,
      'empat': 4.0,
      'lima': 5.0,
      'enam': 6.0,
      'tujuh': 7.0,
      'delapan': 8.0,
      'sembilan': 9.0,
      'sepuluh': 10.0,
    };
    final number = numbers[writtenAmount.group(1)!.toLowerCase()]!;
    final multiplier = writtenAmount.group(2)!.toLowerCase() == 'juta'
        ? 1000000
        : 1000;
    return (number * multiplier).round();
  }

  static int? _money(String value, String? unit) {
    if (unit != null) {
      final decimal = double.tryParse(value.replaceAll(',', '.'));
      if (decimal == null) return null;
      final multiplier = unit.toLowerCase().startsWith('j') ? 1000000 : 1000;
      return (decimal * multiplier).round();
    }
    final amount = int.tryParse(value.replaceAll(RegExp(r'[.,]'), ''));
    return amount != null && amount >= 1000 ? amount : null;
  }

  static String? _lastCount(String text, RegExp pattern) {
    final matches = pattern.allMatches(text).toList();
    return matches.isEmpty ? null : matches.last.group(1);
  }

  static int? _parseCount(String? value) {
    if (value == null) return null;
    final numeric = int.tryParse(value);
    if (numeric != null) return numeric;
    const words = {
      'satu': 1,
      'dua': 2,
      'tiga': 3,
      'empat': 4,
      'lima': 5,
      'enam': 6,
      'tujuh': 7,
      'delapan': 8,
      'sembilan': 9,
      'sepuluh': 10,
    };
    return words[value.toLowerCase()];
  }
}

class ChatPlanDraftTransfer {
  static final pending = ValueNotifier<ChatPlanDraft?>(null);
}
