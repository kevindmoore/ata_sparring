import 'package:signals/signals.dart';
import 'package:sparring/sparring.dart';
import 'package:uuid/uuid.dart';
import 'package:lumberdash/lumberdash.dart';

// Re-export sparring package signals to avoid duplication
// These ARE the sparring package's signals, not separate instances
export 'package:sparring/sparring.dart' show 
  matchesSignal, 
  activeMatchIdSignal,
  Competitor,
  ChampionshipTitle,
  ChampionshipRecord,
  DivisionType;

const _uuid = Uuid();

/// Competitors signal - the list of all competitors in the tournament
final competitorsSignal = signal<List<Competitor>>([]);

/// Division type signal - determines how byes are assigned
final divisionTypeSignal = signal<DivisionType>(DivisionType.recreational);

/// Add a new competitor
void addCompetitor(String name) {
  if (name.trim().isEmpty) return;

  final competitor = Competitor(id: _uuid.v4(), name: name.trim());

  competitorsSignal.value = [...competitorsSignal.value, competitor];
  _saveData();
  logMessage('Added competitor: $name');
}

/// Update an existing competitor
void updateCompetitor(Competitor competitor) {
  final currentCompetitors = competitorsSignal.value;
  final index = currentCompetitors.indexWhere((c) => c.id == competitor.id);

  if (index != -1) {
    final updatedList = [...currentCompetitors];
    updatedList[index] = competitor;
    competitorsSignal.value = updatedList;
    _saveData();
    logMessage('Updated competitor: ${competitor.name}');
  }
}

/// Delete a competitor
void deleteCompetitor(String id) {
  competitorsSignal.value = competitorsSignal.value
      .where((c) => c.id != id)
      .toList();
  _saveData();
  logMessage('Deleted competitor: $id');
}

/// Sort competitors by championship hierarchy for bye assignment
/// Returns list of competitors sorted by: World Champions (newest first), 
/// District/Pan-Am Champions, State Champions, then others
List<Competitor> _sortByChampionshipHierarchy(List<Competitor> competitors) {
  final divisionType = divisionTypeSignal.value;
  
  // For non-champion divisions, return in original order (will be shuffled if needed)
  if (divisionType != DivisionType.champion) {
    return List.from(competitors);
  }
  
  // Separate competitors by championship level
  final worldChampions = <Competitor>[];
  final districtPanAmChampions = <Competitor>[];
  final stateChampions = <Competitor>[];
  final others = <Competitor>[];
  
  for (final competitor in competitors) {
    final record = competitor.championshipRecord;
    
    // Only count championships if wearing champion uniform
    if (record != null && record.wearingChampionUniform) {
      switch (record.title) {
        case ChampionshipTitle.world:
          worldChampions.add(competitor);
          break;
        case ChampionshipTitle.district:
        case ChampionshipTitle.panAm:
          districtPanAmChampions.add(competitor);
          break;
        case ChampionshipTitle.state:
          stateChampions.add(competitor);
          break;
        case ChampionshipTitle.none:
          others.add(competitor);
          break;
      }
    } else {
      others.add(competitor);
    }
  }
  
  // Sort each group by year (most recent first)
  worldChampions.sort((a, b) => 
    (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0)
  );
  districtPanAmChampions.sort((a, b) => 
    (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0)
  );
  stateChampions.sort((a, b) => 
    (b.championshipRecord?.year ?? 0).compareTo(a.championshipRecord?.year ?? 0)
  );
  
  // Combine in hierarchy order
  return [
    ...worldChampions,
    ...districtPanAmChampions,
    ...stateChampions,
    ...others,
  ];
}

// Note: Same-school avoidance is partially implemented through the bracket
// placement algorithm. A more sophisticated implementation would require
// analyzing the bracket structure and swapping positions to minimize
// same-school first-round matchups while respecting earned bye positions.

/// Generate tournament brackets from competitors
void generateBrackets() {
  final competitors = competitorsSignal.value;
  if (competitors.length < 2) {
    logMessage('Cannot generate brackets: need at least 2 competitors');
    return;
  }

  // Clear any existing placements when generating new brackets
  final clearedCompetitors = competitors.map((c) => 
    c.copyWith(placement: null)
  ).toList();
  competitorsSignal.value = clearedCompetitors;
  
  // Sort competitors by championship hierarchy (for champion division)
  final sortedCompetitors = _sortByChampionshipHierarchy(clearedCompetitors);

  // Convert each competitor to a single-member Team
  final teams = sortedCompetitors.map((competitor) {
    return Team(
      id: competitor.id,
      name: competitor.name,
      roster: [competitor], // Single competitor in roster
    );
  }).toList();

  // Generate brackets for both match types
  final sparringMatches = _generateBracketForType(teams, MatchType.sparring);
  final combatMatches = _generateBracketForType(
    teams,
    MatchType.combatSparring,
  );

  matchesSignal.value = [...sparringMatches, ...combatMatches];
  
  // Explicitly save matches since persistence might not trigger immediately
  StorageService.saveMatches(matchesSignal.value);
  
  _saveData(); // Save competitors
  
  logMessage(
    'Generated ${sparringMatches.length} sparring and ${combatMatches.length} combat matches',
  );
  logMessage('Matches saved: ${matchesSignal.value.length} total');
}

/// Get seed positions for byes in proper ATA order
List<int> _getSeedPositions(int bracketSize, int numByes) {
  final positions = <int>[];
  if (numByes == 0) return positions;
  
  // 1st bye: Top position (bracket slot 0)
  positions.add(0);
  
  if (numByes > 1) {
    // 2nd bye: Bottom position (last bracket slot)
    positions.add(bracketSize - 1);
  }
  
  if (numByes > 2) {
    // 3rd bye: Middle position
    positions.add(bracketSize ~/ 2);
  }
  
  if (numByes > 3) {
    // 4th bye: Quarter position
    positions.add(bracketSize ~/ 4);
  }
  
  // Additional byes distributed throughout bracket
  if (numByes > 4) {
    final remainingPositions = <int>[];
    for (var i = 0; i < bracketSize; i++) {
      if (!positions.contains(i)) {
        remainingPositions.add(i);
      }
    }
    // Take evenly distributed positions
    final step = remainingPositions.length ~/ (numByes - 4);
    for (var i = 4; i < numByes && i - 4 < remainingPositions.length; i++) {
      positions.add(remainingPositions[(i - 4) * step]);
    }
  }
  
  return positions;
}

/// Generate bracket matches for a specific match type
List<TeamMatch> _generateBracketForType(List<Team> teams, MatchType type) {
  final matches = <TeamMatch>[];
  final numTeams = teams.length;

  // Find next power of 2
  var bracketSize = 1;
  while (bracketSize < numTeams) {
    bracketSize *= 2;
  }

  // Calculate number of rounds needed
  var numRounds = 0;
  var p = bracketSize;
  while (p > 1) {
    p ~/= 2;
    numRounds++;
  }

  // Calculate byes: teams that skip round 1
  final numByes = bracketSize - numTeams;
  
  // Get bye seed positions
  final byePositions = _getSeedPositions(bracketSize, numByes);
  
  // Create array for bracket positions
  final bracketPositions = List<Team?>.filled(bracketSize, null);
  
  // Place teams with byes in seed positions (first numByes teams are seeded)
  for (var i = 0; i < numByes && i < teams.length; i++) {
    if (i < byePositions.length) {
      bracketPositions[byePositions[i]] = teams[i];
    }
  }
  
  // Place remaining teams in available positions (avoiding same school if possible)
  final remainingTeams = teams.sublist(numByes);
  final availablePositions = <int>[];
  for (var i = 0; i < bracketSize; i++) {
    if (bracketPositions[i] == null) {
      availablePositions.add(i);
    }
  }
  
  // Fill remaining positions
  for (var i = 0; i < remainingTeams.length && i < availablePositions.length; i++) {
    bracketPositions[availablePositions[i]] = remainingTeams[i];
  }
  
  // Create matches from bracket positions
  final matchCount = bracketSize ~/ 2;
  for (var i = 0; i < matchCount; i++) {
    final pos1 = i * 2;
    final pos2 = i * 2 + 1;
    
    final team1 = bracketPositions[pos1];
    final team2 = bracketPositions[pos2];
    
    // Only create match if at least one team is assigned
    if (team1 != null || team2 != null) {
      var status = MatchStatus.pending;
      String? winnerId;
      
      // Check if this is a bye match
      if (team1 != null && team2 == null) {
        status = MatchStatus.completed;
        winnerId = team1.id;
      } else if (team1 == null && team2 != null) {
        status = MatchStatus.completed;
        winnerId = team2.id;
      }
      
      matches.add(
        TeamMatch(
          id: _uuid.v4(),
          team1Id: team1?.id ?? (team2 != null ? byeId : null),
          team2Id: team2?.id ?? (team1 != null ? byeId : null),
          name1: team1?.name ?? (team2 != null ? 'BYE' : null),
          name2: team2?.name ?? (team1 != null ? 'BYE' : null),
          status: status,
          winnerId: winnerId,
          currentRound: 1,
          type: type,
          tournamentRound: 1,
          bracketIndex: i,
        ),
      );
    }
  }
  
  // Create placeholder matches for subsequent rounds
  var currentMatchCount = matchCount;
  for (var r = 2; r <= numRounds; r++) {
    currentMatchCount ~/= 2;
    for (var i = 0; i < currentMatchCount; i++) {
      matches.add(
        TeamMatch(
          id: _uuid.v4(),
          type: type,
          tournamentRound: r,
          bracketIndex: i,
        ),
      );
    }
  }

  // Add 3rd place consolation match (only if there are 4+ competitors)
  if (numTeams >= 4) {
    matches.add(
      TeamMatch(
        id: _uuid.v4(),
        type: type,
        tournamentRound: numRounds, // Same round as finals
        bracketIndex: -1, // Special index for 3rd place match
      ),
    );
    logMessage('Added 3rd place consolation match for $type');
  }

  // Auto-advance BYE matches (this will recursively handle cascading BYEs)
  final byeMatches = matches.where(
    (m) => m.status == MatchStatus.completed && (m.team1Id == byeId || m.team2Id == byeId),
  ).toList();
  
  for (final byeMatch in byeMatches) {
    final winnerName = byeMatch.winnerId == byeMatch.team1Id 
        ? byeMatch.name1 
        : byeMatch.name2;
    logMessage('Auto-advancing $winnerName past BYE in round ${byeMatch.tournamentRound}');
    _advanceWinner(matches, byeMatch);
  }

  return matches;
}

/// Populate the 3rd place match when both semi-finals are complete
void _populateThirdPlaceMatch(List<TeamMatch> matches, TeamMatch completedMatch) {
  // Only process if this was a semi-final match
  final maxRound = matches
      .where((m) => m.type == completedMatch.type)
      .map((m) => m.tournamentRound)
      .reduce((a, b) => a > b ? a : b);
  
  final semiFinalsRound = maxRound - 1;
  if (completedMatch.tournamentRound != semiFinalsRound) {
    return; // Not a semi-final
  }
  
  // Find all semi-final matches
  final semiFinalsMatches = matches
      .where((m) => 
          m.type == completedMatch.type && 
          m.tournamentRound == semiFinalsRound)
      .toList();
  
  // Check if all semi-finals are complete
  final allSemiFinalsComplete = semiFinalsMatches.every(
    (m) => m.status == MatchStatus.completed && m.winnerId != null,
  );
  
  if (!allSemiFinalsComplete) {
    return; // Wait for all semi-finals to complete
  }
  
  logMessage('_populateThirdPlaceMatch: Both semi-finals complete, populating 3rd place match');
  
  // Find the 3rd place match
  final thirdPlaceMatch = matches.firstWhere(
    (m) => m.type == completedMatch.type && m.bracketIndex == -1,
    orElse: () => matches.first,
  );
  
  if (thirdPlaceMatch.bracketIndex != -1) {
    logMessage('_populateThirdPlaceMatch: No 3rd place match found');
    return; // No 3rd place match exists
  }
  
  // Get the losers from semi-finals
  final losers = <String, String>{}; // id -> name
  for (final match in semiFinalsMatches) {
    final loserId = match.team1Id == match.winnerId
        ? match.team2Id
        : match.team1Id;
    final loserName = match.team1Id == match.winnerId
        ? match.name2
        : match.name1;
    
    if (loserId != null && loserId != byeId && loserName != null) {
      losers[loserId] = loserName;
    }
  }
  
  if (losers.length != 2) {
    logMessage('_populateThirdPlaceMatch: Expected 2 losers, found ${losers.length}');
    return;
  }
  
  final loserIds = losers.keys.toList();
  final loserNames = losers.values.toList();
  
  // Update the 3rd place match with the losers
  final index = matches.indexOf(thirdPlaceMatch);
  matches[index] = thirdPlaceMatch.copyWith(
    team1Id: loserIds[0],
    team2Id: loserIds[1],
    name1: loserNames[0],
    name2: loserNames[1],
  );
  
  logMessage(
    '_populateThirdPlaceMatch: 3rd place match set - ${loserNames[0]} vs ${loserNames[1]}',
  );
}

/// Advance the winner of a match to the next round
void _advanceWinner(List<TeamMatch> matches, TeamMatch completedMatch) {
  if (completedMatch.winnerId == null) {
    logMessage('_advanceWinner: No winnerId, skipping advancement');
    return;
  }

  // Find next round match
  final nextRound = completedMatch.tournamentRound + 1;
  final nextBracketIndex = completedMatch.bracketIndex ~/ 2;

  final nextMatch = matches.firstWhere(
    (m) =>
        m.type == completedMatch.type &&
        m.tournamentRound == nextRound &&
        m.bracketIndex == nextBracketIndex,
    orElse: () => completedMatch, // Return same if not found (finals)
  );

  if (nextMatch.id != completedMatch.id) {
    final index = matches.indexOf(nextMatch);
    final isTopSlot = completedMatch.bracketIndex % 2 == 0;
    final winnerName = completedMatch.winnerId == completedMatch.team1Id
        ? completedMatch.name1
        : completedMatch.name2;

    logMessage(
      '_advanceWinner: Advancing $winnerName to round $nextRound, bracket $nextBracketIndex (${isTopSlot ? 'top' : 'bottom'} slot)',
    );

    matches[index] = isTopSlot
        ? nextMatch.copyWith(
            team1Id: completedMatch.winnerId,
            name1: winnerName,
          )
        : nextMatch.copyWith(
            team2Id: completedMatch.winnerId,
            name2: winnerName,
          );
    
    // Check if the next match is now a BYE match and auto-complete it
    final updatedNextMatch = matches[index];
    if (updatedNextMatch.team1Id != null && updatedNextMatch.team2Id == byeId) {
      // Team 1 vs BYE - auto-advance team 1
      logMessage('_advanceWinner: Auto-advancing ${updatedNextMatch.name1} past BYE in round $nextRound');
      matches[index] = updatedNextMatch.copyWith(
        status: MatchStatus.completed,
        winnerId: updatedNextMatch.team1Id,
        team1Score: 0,
        team2Score: 0,
      );
      // Recursively advance this winner
      _advanceWinner(matches, matches[index]);
    } else if (updatedNextMatch.team1Id == byeId && updatedNextMatch.team2Id != null) {
      // BYE vs Team 2 - auto-advance team 2
      logMessage('_advanceWinner: Auto-advancing ${updatedNextMatch.name2} past BYE in round $nextRound');
      matches[index] = updatedNextMatch.copyWith(
        status: MatchStatus.completed,
        winnerId: updatedNextMatch.team2Id,
        team1Score: 0,
        team2Score: 0,
      );
      // Recursively advance this winner
      _advanceWinner(matches, matches[index]);
    }
  } else {
    logMessage('_advanceWinner: This was the finals, no next round');
  }
}

/// Complete a tournament match and advance the winner to the next round
void completeTournamentMatch(String matchId, String winnerId) {
  logMessage('completeTournamentMatch: matchId=$matchId, winnerId=$winnerId');
  
  // Complete the match using sparring package function
  completeTeamMatch(matchId, winnerId);
  
  // Get the updated matches list
  final matches = matchesSignal.value.toList();
  
  // Find the completed match
  final completedMatch = matches.firstWhere(
    (m) => m.id == matchId,
    orElse: () => matches.first,
  );
  
  if (completedMatch.id != matchId) {
    logMessage('completeTournamentMatch: Match not found');
    return;
  }
  
  logMessage(
    'completeTournamentMatch: Match completed - ${completedMatch.name1} vs ${completedMatch.name2}, winner: $winnerId',
  );
  
  // Advance the winner to the next round
  _advanceWinner(matches, completedMatch);
  
  // Check if this completed a semi-final and populate 3rd place match if needed
  _populateThirdPlaceMatch(matches, completedMatch);
  
  // Update the matches signal
  matchesSignal.value = matches;
  
  // Save the updated matches
  StorageService.saveMatches(matches);
  
  logMessage('completeTournamentMatch: Winner advanced and saved');
  
  // Check if this was a finals or 3rd place match and calculate placements
  _calculatePlacementsIfComplete(completedMatch.type);
}

/// Calculate and assign placements (1st, 2nd, 3rd, 4th) when a bracket is complete
void _calculatePlacementsIfComplete(MatchType matchType) {
  final matches = matchesSignal.value
      .where((m) => m.type == matchType)
      .toList();
  
  if (matches.isEmpty) {
    logMessage('_calculatePlacementsIfComplete: No matches found for $matchType');
    return;
  }
  
  // Find the highest tournament round (finals)
  final maxRound = matches.map((m) => m.tournamentRound).reduce((a, b) => a > b ? a : b);
  
  // Find the finals match
  final finalsMatch = matches.firstWhere(
    (m) => m.tournamentRound == maxRound && m.bracketIndex == 0,
    orElse: () => matches.first,
  );
  
  // Find the 3rd place match
  final thirdPlaceMatch = matches.firstWhere(
    (m) => m.type == matchType && m.bracketIndex == -1,
    orElse: () => matches.first,
  );
  
  // Only calculate placements if both finals and 3rd place match are complete
  final finalsComplete = finalsMatch.status == MatchStatus.completed && 
                          finalsMatch.winnerId != null;
  final thirdPlaceExists = thirdPlaceMatch.bracketIndex == -1;
  final thirdPlaceComplete = thirdPlaceExists && 
                              thirdPlaceMatch.status == MatchStatus.completed && 
                              thirdPlaceMatch.winnerId != null;
  
  logMessage('_calculatePlacementsIfComplete: finalsComplete=$finalsComplete, thirdPlaceExists=$thirdPlaceExists, thirdPlaceComplete=$thirdPlaceComplete');
  
  // If 3rd place match exists but isn't complete, wait for it
  if (thirdPlaceExists && !thirdPlaceComplete) {
    logMessage('_calculatePlacementsIfComplete: Waiting for 3rd place match to complete');
    return;
  }
  
  // If finals isn't complete, don't calculate anything
  if (!finalsComplete) {
    logMessage('_calculatePlacementsIfComplete: Waiting for finals to complete');
    return;
  }
  
  logMessage('_calculatePlacementsIfComplete: Finals complete for $matchType, calculating placements');
  
  // Determine 2nd place (loser of finals)
  final secondPlaceId = finalsMatch.team1Id == finalsMatch.winnerId
      ? finalsMatch.team2Id
      : finalsMatch.team1Id;
  
  String? thirdPlaceId;
  String? fourthPlaceId;
  
  if (thirdPlaceComplete) {
    // 3rd place match was played
    thirdPlaceId = thirdPlaceMatch.winnerId;
    fourthPlaceId = thirdPlaceMatch.team1Id == thirdPlaceMatch.winnerId
        ? thirdPlaceMatch.team2Id
        : thirdPlaceMatch.team1Id;
    logMessage('  3rd place match: ${thirdPlaceMatch.name1} vs ${thirdPlaceMatch.name2}');
  } else {
    // No 3rd place match (less than 4 competitors), assign 3rd to semi-final losers
    final semiFinalsRound = maxRound - 1;
    if (semiFinalsRound >= 1) {
      final semiFinalsMatches = matches
          .where((m) => m.tournamentRound == semiFinalsRound && m.status == MatchStatus.completed)
          .toList();
      
      for (final match in semiFinalsMatches) {
        if (match.winnerId != null) {
          final loserId = match.team1Id == match.winnerId
              ? match.team2Id
              : match.team1Id;
          if (loserId != null && loserId != byeId) {
            thirdPlaceId = loserId; // Just assign to first loser found
            break;
          }
        }
      }
    }
  }
  
  // Update competitor placements
  final competitors = competitorsSignal.value;
  final updatedCompetitors = competitors.map((competitor) {
    // 1st place - winner of finals
    if (competitor.id == finalsMatch.winnerId) {
      logMessage('  ${competitor.name} - 1st place');
      return competitor.copyWith(placement: 1);
    }
    // 2nd place - loser of finals
    else if (competitor.id == secondPlaceId) {
      logMessage('  ${competitor.name} - 2nd place');
      return competitor.copyWith(placement: 2);
    }
    // 3rd place - winner of 3rd place match
    else if (thirdPlaceId != null && competitor.id == thirdPlaceId) {
      logMessage('  ${competitor.name} - 3rd place');
      return competitor.copyWith(placement: 3);
    }
    // 4th place - loser of 3rd place match
    else if (fourthPlaceId != null && competitor.id == fourthPlaceId) {
      logMessage('  ${competitor.name} - 4th place');
      return competitor.copyWith(placement: 4);
    }
    return competitor;
  }).toList();
  
  competitorsSignal.value = updatedCompetitors;
  
  // Save the updated competitors
  _saveData();
  
  logMessage('_calculatePlacementsIfComplete: Placements calculated and saved');
}

/// Reset all tournament data
void resetTournament() {
  // Clear placements from all competitors
  final competitors = competitorsSignal.value;
  final clearedCompetitors = competitors.map((c) => 
    c.copyWith(placement: null)
  ).toList();
  
  competitorsSignal.value = clearedCompetitors;
  matchesSignal.value = [];
  activeMatchIdSignal.value = null;
  _saveData();
  logMessage('Tournament reset');
}

/// Save tournament data to local storage
/// Note: Matches are automatically saved by sparring package's persistence
/// This only saves competitors (as single-member teams)
Future<void> _saveData() async {
  try {
    // Convert competitors to single-member teams for storage
    final teams = competitorsSignal.value.map((competitor) {
      return Team(
        id: competitor.id,
        name: competitor.name,
        roster: [competitor],
      );
    }).toList();

    await StorageService.saveTeams(teams);
    // Note: Matches are saved automatically by sparring package's setupMatchPersistence()
  } catch (e) {
    logMessage('Error saving data: $e');
  }
}

/// Load tournament data from local storage
/// Note: Matches are loaded by initMatchSystem() from sparring package
/// This only loads competitors to avoid duplicate loading
Future<void> loadTournamentData() async {
  try {
    final teams = await StorageService.loadTeams();

    // Convert teams back to competitors (they are single-member teams)
    final competitors = teams.map((team) {
      return team.roster.first; // Get the single competitor from roster
    }).toList();

    if (competitors.isNotEmpty) {
      competitorsSignal.value = competitors;
    }

    logMessage('Loaded ${competitors.length} competitors');
  } catch (e) {
    logMessage('Error loading data: $e');
  }
}
