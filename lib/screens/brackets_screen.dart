import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

import 'package:lumberdash/lumberdash.dart';
import 'package:signals/signals_flutter.dart';
import 'package:sparring/sparring.dart'
    show
        Competitor,
        TeamMatch,
        MatchType,
        MatchStatus,
        byeId,
        Team,
        BracketView,
        SparringParticipant,
        setActiveTeamMatch,
        RemoteModeSelector,
        RemoteModeSelectorResult,
        ExternalDisplayHelper,
        RemoteDisplayRoute;
import 'package:sparring/widgets/display_selection_dialog.dart';
import 'package:ata_sparring/signals/tournament_signal.dart';
import 'package:ata_sparring/router/app_router.gr.dart';
import 'package:ata_sparring/services/csv_export_service.dart';

enum _SpreadsheetExportAction { save, share }

@RoutePage()
class BracketsScreen extends StatefulWidget {
  const BracketsScreen({super.key});

  @override
  State<BracketsScreen> createState() => _BracketsScreenState();
}

class _BracketsScreenState extends State<BracketsScreen> {
  Team? _findTeam(List<Team> teams, String? teamId) {
    if (teamId == null) return null;
    for (final team in teams) {
      if (team.id == teamId) return team;
    }
    return null;
  }

  /// Shows a dialog asking whether to reset the tournament when navigating back.
  /// Returns true if the user chose to reset (and navigation should proceed),
  /// false if they chose to keep the tournament.
  Future<bool> _showResetDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Tournament?'),
        content: const Text(
          'Do you want to reset the tournament? '
          'All bracket progress will be lost.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No, Keep It')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Reset'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _showExternalDisplayDialog() async {
    final externalDisplay = ExternalDisplayHelper();
    final displays = await externalDisplay.getScreen();
    final isProjecting = await externalDisplay.isProjecting();

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return DisplaySelectionDialog(
          displays: displays,
          isProjecting: isProjecting,
          currentDisplayIndex: null,
          onStopProjecting: () => externalDisplay.disconnect(),
          onProjectToDisplay: (index) async {
            final displayString = displays[index];
            int displayId;
            try {
              displayId = int.parse(displayString.split('.').first);
            } catch (_) {
              displayId = index;
            }

            await externalDisplay.connect(routeName: '/presentation', displayId: displayId);
          },
        );
      },
    );
  }

  Future<void> _exportTournamentSpreadsheet(
    BuildContext context,
    List<Team> teams,
    List<TeamMatch> matches,
  ) async {
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No matches to export'), duration: Duration(seconds: 2)),
      );
      return;
    }

    final action = await showDialog<_SpreadsheetExportAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export Spreadsheet'),
        content: const Text('Choose how you want to export the tournament CSV.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _SpreadsheetExportAction.save),
            child: const Text('Save to Device'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, _SpreadsheetExportAction.share),
            icon: const Icon(Icons.ios_share),
            label: const Text('Share'),
          ),
        ],
      ),
    );

    if (action == null) return;

    try {
      switch (action) {
        case _SpreadsheetExportAction.save:
          final path = await CsvExportService.saveToCsv(teams, matches);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Saved spreadsheet to $path'),
              duration: const Duration(seconds: 4),
            ),
          );
          break;
        case _SpreadsheetExportAction.share:
          await CsvExportService.shareCsv(teams, matches);
          break;
      }
    } catch (error, stackTrace) {
      logError('Failed to export tournament CSV: $error', stacktrace: stackTrace);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not export tournament results'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = matchesSignal.watch(context);
    final competitors = competitorsSignal.watch(context);

    // Convert competitors to Teams for BracketView
    final teams = competitors.map((competitor) {
      return Team(id: competitor.id, name: competitor.name, roster: [competitor]);
    }).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // Capture navigator before the async gap to satisfy use_build_context_synchronously.
        final navigator = Navigator.of(context);
        final shouldReset = await _showResetDialog();
        if (shouldReset && mounted) {
          resetBrackets();
          // AutoRoute's router.pop() internally checks canPop(), which
          // PopScope(canPop: false) blocks. Navigator.of().pop() bypasses
          // that guard — it is NOT affected by PopScope.canPop.
          navigator.pop();
        }
      },
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Tournament Brackets'),
            actions: [
              IconButton(
                icon: const Icon(Icons.wifi_tethering),
                tooltip: 'Remote Control',
                onPressed: () async {
                  final result = await showDialog(
                    context: context,
                    builder: (context) => const RemoteModeSelector(),
                  );

                  if (result == RemoteModeSelectorResult.navigateToDisplay) {
                    if (context.mounted) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (context.mounted) {
                          context.router.navigate(const RemoteDisplayRoute());
                        }
                      });
                    }
                  }
                },
              ),
              IconButton(
                icon: const Icon(Icons.cast),
                tooltip: 'Project to Screen',
                onPressed: _showExternalDisplayDialog,
              ),
              IconButton(
                icon: const Icon(Icons.help_outline),
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('How to use Brackets'),
                      content: const Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('1. Add Competitors in the main screen.'),
                          SizedBox(height: 8),
                          Text('2. Tap "Generate Brackets" once you have 2+ competitors.'),
                          SizedBox(height: 8),
                          Text('3. Tap on a match to score it.'),
                          SizedBox(height: 8),
                          Text('4. Winners automatically advance.'),
                          SizedBox(height: 16),
                          Text(
                            'Limits: 2 minutes, 5 points (Sparring) / 10 points (Combat)',
                            style: TextStyle(fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Got it'),
                        ),
                      ],
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.table_chart),
                tooltip: 'Export Spreadsheet',
                onPressed: () => _exportTournamentSpreadsheet(context, teams, matches),
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Combat Sparring'),
                Tab(text: 'Sparring'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _buildBracketTab(context, matches, teams, competitors, MatchType.combatSparring),
              _buildBracketTab(context, matches, teams, competitors, MatchType.sparring),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBracketTab(
    BuildContext context,
    List<TeamMatch> matches,
    List<Team> teams,
    List<Competitor> competitors,
    MatchType type,
  ) {
    final typeMatches = matches.where((m) => m.type == type).toList();

    if (typeMatches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.emoji_events_outlined, size: 100, color: Colors.grey),
              const SizedBox(height: 24),
              Text(
                'Tournament Not Started',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.grey.shade700,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                'Go back to add competitors and generate brackets.',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: Colors.grey.shade600),
              ),
              const SizedBox(height: 32),
              ElevatedButton.icon(
                onPressed: () async {
                  final shouldReset = await _showResetDialog();
                  if (shouldReset && context.mounted) {
                    resetBrackets();
                    Navigator.of(context).pop();
                  }
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                ),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to Competitors'),
              ),
            ],
          ),
        ),
      );
    }

    // Separate 3rd place match from regular bracket matches
    final thirdPlaceMatch = typeMatches.firstWhere(
      (m) => m.bracketIndex == -1,
      orElse: () => typeMatches.first,
    );
    final hasThirdPlaceMatch = thirdPlaceMatch.bracketIndex == -1;

    // Filter out 3rd place match from regular bracket
    final bracketMatches = typeMatches.where((m) => m.bracketIndex != -1).toList();

    // Check if tournament is complete for this type
    final maxRound = bracketMatches.isEmpty
        ? 0
        : bracketMatches.map((m) => m.tournamentRound).reduce((a, b) => a > b ? a : b);
    final finalsMatch = bracketMatches
        .where((m) => m.tournamentRound == maxRound && m.bracketIndex == 0)
        .firstOrNull;
    final isComplete =
        finalsMatch?.status == MatchStatus.completed &&
        (!hasThirdPlaceMatch || thirdPlaceMatch.status == MatchStatus.completed);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Calculate available height for bracket view
        double topSectionHeight = 0;
        if (isComplete) topSectionHeight += 150;
        if (hasThirdPlaceMatch) topSectionHeight += 200;

        final bracketHeight = constraints.maxHeight - topSectionHeight;

        // Disable editing once any Round 2+ match has been manually played
        final hasManuallyPlayedLaterRound = bracketMatches.any(
          (m) =>
              m.tournamentRound > 1 &&
              (m.status == MatchStatus.completed || m.status == MatchStatus.inProgress) &&
              m.team1Id != byeId &&
              m.team2Id != byeId,
        );

        // Dynamic min height: ~110px per match card (with edit icon) + 32px padding
        final maxMatchesInRound = bracketMatches.isEmpty
            ? 0
            : bracketMatches
                  .fold<Map<int, int>>({}, (map, m) {
                    map[m.tournamentRound] = (map[m.tournamentRound] ?? 0) + 1;
                    return map;
                  })
                  .values
                  .reduce((a, b) => a > b ? a : b);
        final minBracketHeight = (maxMatchesInRound * 110.0 + 32).clamp(300.0, double.infinity);
        final bottomInset = MediaQuery.paddingOf(context).bottom;

        return SingleChildScrollView(
          child: Column(
            children: [
              if (isComplete) _buildPlacementsSummary(context, competitors, teams, matches, type),
              if (hasThirdPlaceMatch) _buildThirdPlaceMatchCard(context, thirdPlaceMatch, teams),
              SizedBox(
                height: bracketHeight > minBracketHeight ? bracketHeight : minBracketHeight,
                child: BracketView(
                  matches: bracketMatches,
                  teams: teams,
                  onMatchTap: (match) => _handleMatchTap(context, match, teams),
                  onMatchEdit: hasManuallyPlayedLaterRound
                      ? null
                      : (match) => _showEditMatchupDialog(context, match, competitors),
                ),
              ),
              SizedBox(height: bottomInset + 24),
            ],
          ),
        );
      },
    );
  }

  Widget _buildThirdPlaceMatchCard(BuildContext context, TeamMatch match, List<Team> teams) {
    // Don't show if match isn't populated yet
    if (match.team1Id == null || match.team2Id == null) {
      return const SizedBox.shrink();
    }

    final isComplete = match.status == MatchStatus.completed;
    final color = isComplete ? const Color(0xFFCD7F32) : Colors.orange; // Bronze when complete

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🥉', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 8),
              Text(
                '3rd Place Match',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: color),
              ),
              if (isComplete) ...[
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Complete',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () => _handleMatchTap(context, match, teams),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _buildRwName(
                          context,
                          match.name1 ?? 'TBD',
                          match.redTeamId != null && match.redTeamId == match.team1Id,
                          isWhite: false,
                          isWinner: isComplete && match.winnerId == match.team1Id,
                        ),
                        if (isComplete)
                          Text(
                            'Score: ${match.team1Score}',
                            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'VS',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _buildRwName(
                          context,
                          match.name2 ?? 'TBD',
                          false, // team2 is never Red
                          isWhite: match.redTeamId != null && match.team2Id != null,
                          isWinner: isComplete && match.winnerId == match.team2Id,
                        ),
                        if (isComplete)
                          Text(
                            'Score: ${match.team2Score}',
                            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isComplete && match.team1Id != null && match.team2Id != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Tap to score this match',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }

  /// Builds a competitor name with an optional R (red) or W (white) badge.
  Widget _buildRwName(
    BuildContext context,
    String name,
    bool isRed, {
    required bool isWhite,
    required bool isWinner,
  }) {
    final nameColor = isWinner ? Colors.green : Colors.black87;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isRed)
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.red.shade600,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'R',
              style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          )
        else if (isWhite)
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.grey.shade400),
            ),
            child: Text(
              'W',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        Flexible(
          child: Text(
            name,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: nameColor),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  void _handleMatchTap(BuildContext context, TeamMatch match, List<Team> teams) {
    // Debug: Log current state
    logMessage('BracketsScreen: Tapping match ${match.id}');
    logMessage('BracketsScreen: matchesSignal has ${matchesSignal.value.length} matches');
    logMessage('BracketsScreen: Match team1Id=${match.team1Id}, team2Id=${match.team2Id}');

    // Set active match using sparring package's function
    setActiveTeamMatch(match.id);

    // Find the teams (which are really single competitors) for this match
    final team1 = match.team1Id != null && match.team1Id != byeId
        ? _findTeam(teams, match.team1Id)
        : null;
    final team2 = match.team2Id != null && match.team2Id != byeId
        ? _findTeam(teams, match.team2Id)
        : null;

    // Handle BYE matches - automatically advance the competitor
    if (match.team1Id == byeId || match.team2Id == byeId) {
      if (match.status != MatchStatus.completed) {
        final winnerId = match.team1Id == byeId ? match.team2Id : match.team1Id;
        final winnerName = match.team1Id == byeId ? match.name2 : match.name1;
        if (winnerId != null && winnerId != byeId) {
          logMessage('BracketsScreen: Auto-advancing $winnerName past BYE');
          completeTournamentMatch(match.id, winnerId);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$winnerName automatically advanced past BYE'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
      return; // Don't navigate for BYE matches
    }

    if (team1 == null || team2 == null) {
      logMessage('BracketsScreen: team1=$team1, team2=$team2 - Match not ready');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Match not ready yet.')));
      return;
    }

    logMessage('BracketsScreen: Navigating to scoring with matchId=${match.id}');

    // Create SparringParticipant objects from teams
    final participant1 = SparringParticipant(name: team1.name, roster: team1.roster);
    final participant2 = SparringParticipant(name: team2.name, roster: team2.roster);

    // Set limits based on match type
    // - 2 minute (120 seconds) time limit for all matches
    // - 5 point limit for sparring
    // - 10 point limit for combat sparring
    final maxTime = 120; // 2 minutes
    final maxPoints = match.type == MatchType.sparring ? 5 : 10;

    context.router.push(
      SingleRoundScoringRoute(
        matchId: match.id,
        name1: match.name1 ?? team1.name,
        name2: match.name2 ?? team2.name,
        participant1: participant1,
        participant2: participant2,
        maxTime: maxTime,
        maxPoints: maxPoints,
      ),
    );
  }

  Widget _buildPlacementsSummary(
    BuildContext context,
    List<Competitor> competitors,
    List<Team> teams,
    List<TeamMatch> allMatches,
    MatchType type,
  ) {
    // Only show placements if the tournament is actually complete
    // This prevents showing stale placement data
    final matches = matchesSignal.watch(context).where((m) => m.type == type).toList();
    if (matches.isEmpty) return const SizedBox.shrink();

    final maxRound = matches.map((m) => m.tournamentRound).reduce((a, b) => a > b ? a : b);
    final finalsMatch = matches.firstWhere(
      (m) => m.tournamentRound == maxRound && m.bracketIndex == 0,
      orElse: () => matches.first,
    );
    final thirdPlaceMatch = matches.firstWhere(
      (m) => m.bracketIndex == -1,
      orElse: () => matches.first,
    );

    final finalsComplete = finalsMatch.status == MatchStatus.completed;
    final has3rdPlaceMatch = thirdPlaceMatch.bracketIndex == -1;
    final thirdPlaceComplete = !has3rdPlaceMatch || thirdPlaceMatch.status == MatchStatus.completed;

    // Don't show if tournament isn't fully complete
    if (!finalsComplete || !thirdPlaceComplete) {
      return const SizedBox.shrink();
    }

    final first = competitors.where((c) => c.placement == 1).firstOrNull;
    final second = competitors.where((c) => c.placement == 2).firstOrNull;
    final third = competitors.where((c) => c.placement == 3).firstOrNull;
    final fourth = competitors.where((c) => c.placement == 4).firstOrNull;

    if (first == null && second == null && third == null && fourth == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade200, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events, color: Colors.amber, size: 28),
              const SizedBox(width: 8),
              Text(
                'Tournament Complete!',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.amber.shade900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (first != null)
            _buildPlacementRow('🥇', '1st Place', first.name, const Color(0xFFFFD700)),
          if (second != null)
            _buildPlacementRow('🥈', '2nd Place', second.name, const Color(0xFFC0C0C0)),
          if (third != null)
            _buildPlacementRow('🥉', '3rd Place', third.name, const Color(0xFFCD7F32)),
          if (fourth != null)
            _buildPlacementRow('', '4th Place', fourth.name, Colors.grey.shade600),
          const SizedBox(height: 16),
          _buildCompletedMatchRecord('Final Match', finalsMatch),
          if (has3rdPlaceMatch) ...[
            const SizedBox(height: 8),
            _buildCompletedMatchRecord('3rd Place Match', thirdPlaceMatch),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: () => _exportTournamentSpreadsheet(context, teams, allMatches),
              icon: const Icon(Icons.table_chart),
              label: const Text('Export Spreadsheet'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedMatchRecord(String label, TeamMatch match) {
    final winnerName = match.winnerId == match.team1Id ? match.name1 : match.name2;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.amber.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            '${match.name1 ?? 'TBD'} ${match.team1Score} - ${match.team2Score} ${match.name2 ?? 'TBD'}',
          ),
          if (winnerName != null) Text('Winner: $winnerName'),
          if (_hasPenalties(match)) ...[
            const SizedBox(height: 4),
            Text(
              _formatPenaltyLine(
                match.name1 ?? 'Team 1',
                match.team1Warnings,
                match.team1Deductions,
              ),
            ),
            Text(
              _formatPenaltyLine(
                match.name2 ?? 'Team 2',
                match.team2Warnings,
                match.team2Deductions,
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _hasPenalties(TeamMatch match) {
    return match.team1Warnings > 0 ||
        match.team2Warnings > 0 ||
        match.team1Deductions > 0 ||
        match.team2Deductions > 0;
  }

  String _formatPenaltyLine(String name, int warnings, int deductions) {
    return '$name: $warnings contact warning${warnings == 1 ? '' : 's'}, '
        '$deductions non-contact warning${deductions == 1 ? '' : 's'}';
  }

  Widget _buildPlacementRow(String emoji, String place, String name, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color, width: 1),
              ),
              child: Row(
                children: [
                  Text(
                    place,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: color.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showEditMatchupDialog(BuildContext context, TeamMatch match, List<Competitor> competitors) {
    // Only available competitors (not BYE placeholder)
    final available = competitors.where((c) => c.id != byeId).toList();

    // Null out BYE IDs — dropdown only contains real competitors
    var selectedTeam1Id = match.team1Id == byeId ? null : match.team1Id;
    var selectedTeam2Id = match.team2Id == byeId ? null : match.team2Id;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Edit Matchup'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Competitor 1 dropdown
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Competitor 1',
                        border: OutlineInputBorder(),
                      ),
                      initialValue: selectedTeam1Id,
                      items: available.map((c) {
                        return DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() => selectedTeam1Id = value);
                      },
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'VS',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    // Competitor 2 dropdown
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Competitor 2',
                        border: OutlineInputBorder(),
                      ),
                      initialValue: selectedTeam2Id,
                      items: available.map((c) {
                        return DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() => selectedTeam2Id = value);
                      },
                    ),
                    if (selectedTeam1Id != null &&
                        selectedTeam2Id != null &&
                        selectedTeam1Id == selectedTeam2Id)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Both slots cannot be the same competitor.',
                          style: TextStyle(color: Colors.red, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed:
                      (selectedTeam1Id != null &&
                          selectedTeam2Id != null &&
                          selectedTeam1Id != selectedTeam2Id)
                      ? () {
                          // Apply swaps for changed slots
                          if (selectedTeam1Id != match.team1Id) {
                            swapMatchCompetitor(match.id, 1, selectedTeam1Id!);
                          }
                          if (selectedTeam2Id != match.team2Id) {
                            swapMatchCompetitor(match.id, 2, selectedTeam2Id!);
                          }
                          Navigator.pop(dialogContext);
                        }
                      : null,
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
