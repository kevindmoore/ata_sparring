import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

import 'package:lumberdash/lumberdash.dart';
import 'package:signals/signals_flutter.dart';
import 'package:sparring/sparring.dart' show Competitor, TeamMatch, MatchType, MatchStatus, byeId, Team, BracketView, SparringParticipant, setActiveTeamMatch, RemoteModeSelector, RemoteModeSelectorResult, RemoteDisplayRoute;
import 'package:ata_sparring/signals/tournament_signal.dart';
import 'package:ata_sparring/router/app_router.gr.dart';

@RoutePage()
class BracketsScreen extends StatelessWidget {
  const BracketsScreen({super.key});

  Team? _findTeam(List<Team> teams, String? teamId) {
    if (teamId == null) return null;
    for (final team in teams) {
      if (team.id == teamId) return team;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final matches = matchesSignal.watch(context);
    final competitors = competitorsSignal.watch(context);

    // Convert competitors to Teams for BracketView
    final teams = competitors.map((competitor) {
      return Team(
        id: competitor.id,
        name: competitor.name,
        roster: [competitor],
      );
    }).toList();

    return DefaultTabController(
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
                        Text(
                          '2. Tap "Generate Brackets" once you have 2+ competitors.',
                        ),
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
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Sparring'),
              Tab(text: 'Combat Sparring'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildBracketTab(context, matches, teams, competitors, MatchType.sparring),
            _buildBracketTab(context, matches, teams, competitors, MatchType.combatSparring),
          ],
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
              const Icon(
                Icons.emoji_events_outlined,
                size: 100,
                color: Colors.grey,
              ),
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
                onPressed: () {
                  context.router.maybePop();
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 16,
                  ),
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
    final maxRound = bracketMatches.isEmpty ? 0 : bracketMatches.map((m) => m.tournamentRound).reduce((a, b) => a > b ? a : b);
    final finalsMatch = bracketMatches.where((m) => m.tournamentRound == maxRound && m.bracketIndex == 0).firstOrNull;
    final isComplete = finalsMatch?.status == MatchStatus.completed && 
                       (!hasThirdPlaceMatch || thirdPlaceMatch.status == MatchStatus.completed);
    
    return LayoutBuilder(
      builder: (context, constraints) {
        // Calculate available height for bracket view
        double topSectionHeight = 0;
        if (isComplete) topSectionHeight += 150; // Approximate height of placements summary
        if (hasThirdPlaceMatch) topSectionHeight += 200; // Approximate height of 3rd place card
        
        final bracketHeight = constraints.maxHeight - topSectionHeight;
        
        return SingleChildScrollView(
          child: Column(
            children: [
              if (isComplete) _buildPlacementsSummary(context, competitors, type),
              if (hasThirdPlaceMatch) _buildThirdPlaceMatchCard(context, thirdPlaceMatch, teams),
              SizedBox(
                height: bracketHeight > 400 ? bracketHeight : 400, // Minimum 400, but use available space
                child: BracketView(
                  matches: bracketMatches,
                  teams: teams,
                  onMatchTap: (match) => _handleMatchTap(context, match, teams),
                ),
              ),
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
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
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
                        Text(
                          match.name1 ?? 'TBD',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isComplete && match.winnerId == match.team1Id 
                                ? Colors.green 
                                : Colors.black87,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (isComplete)
                          Text(
                            'Score: ${match.team1Score}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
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
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          match.name2 ?? 'TBD',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isComplete && match.winnerId == match.team2Id 
                                ? Colors.green 
                                : Colors.black87,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (isComplete)
                          Text(
                            'Score: ${match.team2Score}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Match not ready yet.')),
      );
      return;
    }
    
    logMessage('BracketsScreen: Navigating to scoring with matchId=${match.id}');

    // Create SparringParticipant objects from teams
    final participant1 = SparringParticipant(
      name: team1.name,
      roster: team1.roster,
    );
    final participant2 = SparringParticipant(
      name: team2.name,
      roster: team2.roster,
    );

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

  Widget _buildPlacementsSummary(BuildContext context, List<Competitor> competitors, MatchType type) {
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
          if (first != null) _buildPlacementRow('🥇', '1st Place', first.name, const Color(0xFFFFD700)),
          if (second != null) _buildPlacementRow('🥈', '2nd Place', second.name, const Color(0xFFC0C0C0)),
          if (third != null) _buildPlacementRow('🥉', '3rd Place', third.name, const Color(0xFFCD7F32)),
          if (fourth != null) _buildPlacementRow('', '4th Place', fourth.name, Colors.grey.shade600),
        ],
      ),
    );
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
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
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
}
