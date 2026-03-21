import 'dart:io';

import 'package:csv/csv.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sparring/sparring.dart';

class CsvExportService {
  static Future<void> exportToCsv(List<Team> teams, List<TeamMatch> matches) async {
    logMessage('Starting CSV export...');

    final teamById = {for (final team in teams) team.id: team};
    final rows = <List<dynamic>>[
      ['Team 1', 'Team 2', 'Winner', 'Score', 'Type', 'Status'],
    ];

    for (final match in matches) {
      final team1 = teamById[match.team1Id];
      final team2 = teamById[match.team2Id];
      final winner = match.winnerId != null
          ? (teamById[match.winnerId]?.name ?? 'Unknown')
          : 'N/A';
      final score = '${match.team1Score}-${match.team2Score}';
      final type = match.type.toString().split('.').last;
      final status = match.status.toString().split('.').last;

      rows.add([
        team1?.name ?? 'Unknown',
        team2?.name ?? 'Unknown',
        winner,
        score,
        type,
        status,
      ]);
    }

    final csv = const ListToCsvConverter().convert(rows);
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${directory.path}/tournament_results_$timestamp.csv');
    await file.writeAsString(csv);

    logMessage('CSV file created at: ${file.path}');

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: 'Tournament Results Export'),
    );
  }
}
