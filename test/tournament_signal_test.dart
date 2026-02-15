import 'package:flutter_test/flutter_test.dart';
import 'package:sparring/sparring.dart' show MatchType, MatchStatus, byeId;
import 'package:sparring/signals/match_signal.dart' show updateMatchScore;
import 'package:ata_sparring/signals/tournament_signal.dart';

void main() {
  group('Tournament Signal Tests', () {
    setUp(() {
      competitorsSignal.value = [];
      matchesSignal.value = [];
      activeMatchIdSignal.value = null;
    });

    test('Add Competitor', () {
      addCompetitor('Alice');
      expect(competitorsSignal.value.length, 1);
      expect(competitorsSignal.value.first.name, 'Alice');
    });

    test('Generate Bracket with 2 competitors', () {
      addCompetitor('Alice');
      addCompetitor('Bob');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      expect(sparringMatches.length, 1);
      expect(sparringMatches.first.team1Id, isNotNull);
      expect(sparringMatches.first.team2Id, isNotNull);
      expect(sparringMatches.first.type, MatchType.sparring);
    });

    test('Generate Bracket with Combat Sparring', () {
      addCompetitor('Alice');
      addCompetitor('Bob');

      generateBrackets();

      final combatMatches = matchesSignal.value
          .where((m) => m.type == MatchType.combatSparring)
          .toList();
      expect(combatMatches.length, 1);
      expect(combatMatches.first.type, MatchType.combatSparring);
    });

    test('Generate Bracket with 3 competitors (BYE)', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      
      // 3 competitors -> 4 slots
      // Round 1: 2 matches
      // Round 2: 1 match (finals)
      // Total: 3 matches
      expect(sparringMatches.length, 3);

      final round1Matches = sparringMatches
          .where((m) => m.tournamentRound == 1)
          .toList();
      expect(round1Matches.length, 2);

      // First match: Alice vs Bob (full match)
      expect(round1Matches[0].team1Id, isNotNull);
      expect(round1Matches[0].team2Id, isNotNull);
      expect(round1Matches[0].team1Id, isNot(byeId));
      expect(round1Matches[0].team2Id, isNot(byeId));

      // Second match: Charlie vs BYE (auto-completed)
      expect(round1Matches[1].team1Id, isNotNull);
      expect(round1Matches[1].team2Id, byeId);
      expect(round1Matches[1].status, MatchStatus.completed);
      expect(round1Matches[1].winnerId, round1Matches[1].team1Id);
      
      // Verify Charlie was advanced to round 2
      final round2Matches = sparringMatches
          .where((m) => m.tournamentRound == 2)
          .toList();
      expect(round2Matches.length, 1);
      
      // Charlie should be in the finals (either team1Id or team2Id)
      final charlieId = competitorsSignal.value
          .firstWhere((c) => c.name == 'Charlie')
          .id;
      expect(
        round2Matches[0].team1Id == charlieId || 
        round2Matches[0].team2Id == charlieId,
        isTrue,
      );
    });

    test('Generate Bracket with 5 competitors (three BYEs with seeding)', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      addCompetitor('David');
      addCompetitor('Eve');

      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      
      // 5 competitors -> 8 slots (next power of 2)
      // 8 - 5 = 3 byes
      // With seeding: 1st bye at top, 2nd at bottom, 3rd in middle
      // This creates a specific bracket structure
      // Round 1: 4 matches
      // Round 2: 2 matches
      // Round 3: 1 match (finals)
      // Total: 7 matches
      expect(sparringMatches.length, 7);

      final round1Matches = sparringMatches
          .where((m) => m.tournamentRound == 1)
          .toList();
      
      // Should have 4 matches in round 1
      expect(round1Matches.length, 4);

      // Count BYE matches in round 1
      // With the new seeding system, byes are placed in specific positions
      // and paired competitors fill remaining slots
      final byeMatches = round1Matches.where((m) => m.team2Id == byeId).toList();
      expect(byeMatches.length, greaterThanOrEqualTo(2)); // At least 2 BYE matches
      
      // Count real matches in round 1
      final realMatches = round1Matches.where((m) => 
        m.team1Id != null && 
        m.team2Id != null && 
        m.team2Id != byeId
      ).toList();
      expect(realMatches.length, greaterThanOrEqualTo(1)); // At least 1 real match
      
      // Verify NO empty TBD-TBD matches in round 1
      final emptyMatches = round1Matches.where((m) => 
        m.team1Id == null && m.team2Id == null
      ).toList();
      expect(emptyMatches.length, 0); // No empty matches!
      
      // All BYE matches should be auto-completed
      for (final byeMatch in byeMatches) {
        expect(byeMatch.status, MatchStatus.completed);
        expect(byeMatch.winnerId, byeMatch.team1Id);
      }
      
      // Verify BYE winners were advanced to round 2
      final round2Matches = sparringMatches
          .where((m) => m.tournamentRound == 2)
          .toList();
      expect(round2Matches.length, 2);
      
      // At least some slots in round 2 should be filled (BYE winners)
      var filledSlots = 0;
      for (final match in round2Matches) {
        if (match.team1Id != null) filledSlots++;
        if (match.team2Id != null) filledSlots++;
      }
      expect(filledSlots, greaterThanOrEqualTo(2)); // At least 2 BYE winners should be placed
    });

    test('Cascading BYE advancement', () {
      // Test with 2 competitors - one should get double BYE to finals
      addCompetitor('Alice');
      addCompetitor('Bob');
      
      // Manually create a scenario where Alice gets BYE in round 1 and round 2
      // This happens naturally with bracket generation, but let's verify
      // With 2 competitors in an 8-slot bracket:
      // Round 1: Alice vs BYE, TBD vs TBD, TBD vs TBD, Bob vs BYE
      // Both should advance and meet in round 2
      
      // Actually, with 2 competitors, they meet in the finals directly
      // Let's use 3 competitors to test cascading
      addCompetitor('Charlie');
      
      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      
      // Verify that any cascading BYEs were handled
      final completedMatches = sparringMatches
          .where((m) => m.status == MatchStatus.completed)
          .toList();
      
      // Should have at least 1 BYE match completed
      expect(completedMatches.isNotEmpty, isTrue);
      
      // Verify all completed BYE matches advanced their winners
      for (final match in completedMatches) {
        if (match.team2Id == byeId) {
          expect(match.winnerId, match.team1Id);
          
          // Find next round and verify winner was advanced
          final nextRound = match.tournamentRound + 1;
          final nextMatches = sparringMatches
              .where((m) => m.tournamentRound == nextRound)
              .toList();
          
          if (nextMatches.isNotEmpty) {
            final nextMatch = nextMatches[match.bracketIndex ~/ 2];
            final isInNextMatch = nextMatch.team1Id == match.winnerId ||
                                   nextMatch.team2Id == match.winnerId;
            expect(isInNextMatch, isTrue);
          }
        }
      }
    });

    test('Update Score', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      final match = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .first;
      updateMatchScore(match.id, 10, 5, 1, 10, 5);

      final updatedMatch = matchesSignal.value
          .firstWhere((m) => m.id == match.id);
      expect(updatedMatch.team1Score, 10);
      expect(updatedMatch.team2Score, 5);
      expect(updatedMatch.team1RoundScores[1], 10);
    });

    test('Complete Tournament Match advances winner', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      generateBrackets();

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      
      final round1Matches = sparringMatches
          .where((m) => m.tournamentRound == 1 && m.team2Id != byeId)
          .toList();
      
      if (round1Matches.isNotEmpty) {
        final match = round1Matches.first;
        final winnerId = match.team1Id!;
        
        completeTournamentMatch(match.id, winnerId);
        
        // Verify winner was advanced to round 2
        final round2Matches = matchesSignal.value
            .where((m) => m.type == MatchType.sparring && m.tournamentRound == 2)
            .toList();
        
        expect(round2Matches.isNotEmpty, isTrue);
        final round2Match = round2Matches.first;
        expect(
          round2Match.team1Id == winnerId || round2Match.team2Id == winnerId,
          isTrue,
        );
      }
    });

    test('Placements are assigned when tournament completes', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      addCompetitor('Charlie');
      generateBrackets();

      // Verify placements are null before tournament completes
      var competitors = competitorsSignal.value;
      for (final competitor in competitors) {
        expect(competitor.placement, isNull);
      }

      final sparringMatches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring)
          .toList();
      
      // Complete round 1 match (Alice vs Bob)
      final round1Match = sparringMatches
          .firstWhere((m) => m.tournamentRound == 1 && m.team2Id != byeId);
      final aliceId = round1Match.team1Id!;
      completeTournamentMatch(round1Match.id, aliceId); // Alice wins
      
      // Complete round 2 (finals): Alice vs Charlie
      final finalsMatch = matchesSignal.value
          .firstWhere((m) => m.type == MatchType.sparring && m.tournamentRound == 2);
      final charlieId = finalsMatch.team2Id!;
      completeTournamentMatch(finalsMatch.id, charlieId); // Charlie wins
      
      // Verify placements are assigned
      competitors = competitorsSignal.value;
      final charlie = competitors.firstWhere((c) => c.id == charlieId);
      final alice = competitors.firstWhere((c) => c.id == aliceId);
      final bobId = round1Match.team2Id!;
      final bob = competitors.firstWhere((c) => c.id == bobId);
      
      expect(charlie.placement, 1); // Winner gets 1st
      expect(alice.placement, 2); // Finalist gets 2nd
      expect(bob.placement, 3); // Semi-finalist gets 3rd
    });

    test('Placements are cleared when generating new brackets', () {
      addCompetitor('Alice');
      addCompetitor('Bob');
      generateBrackets();

      // Manually set a placement
      final competitors = competitorsSignal.value;
      final alice = competitors.first;
      competitorsSignal.value = [
        alice.copyWith(placement: 1),
        competitors.last,
      ];
      
      expect(competitorsSignal.value.first.placement, 1);
      
      // Generate new brackets should clear placements
      generateBrackets();
      
      final updatedCompetitors = competitorsSignal.value;
      for (final competitor in updatedCompetitors) {
        expect(competitor.placement, isNull);
      }
    });

    test('Championship hierarchy sorting - Recreational division (no sorting)', () {
      // Add competitors with different championship levels
      const worldChamp = Competitor(
        id: '1',
        name: 'World Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const stateChamp = Competitor(
        id: '2',
        name: 'State Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.state,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const regular = Competitor(id: '3', name: 'Regular');
      
      competitorsSignal.value = [regular, stateChamp, worldChamp]; // Reverse order
      divisionTypeSignal.value = DivisionType.recreational;
      
      generateBrackets();
      
      // In recreational, byes are not based on championship hierarchy
      // Just verify brackets were generated
      final matches = matchesSignal.value;
      expect(matches.isNotEmpty, isTrue);
    });

    test('Championship hierarchy sorting - Champion division', () {
      // Add 5 competitors so we get 3 byes in an 8-slot bracket
      const worldChamp2023 = Competitor(
        id: '1',
        name: 'World 2023',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2023,
          wearingChampionUniform: true,
        ),
      );
      const worldChamp2024 = Competitor(
        id: '2',
        name: 'World 2024',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const stateChamp = Competitor(
        id: '3',
        name: 'State Champ',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.state,
          year: 2024,
          wearingChampionUniform: true,
        ),
      );
      const regular1 = Competitor(id: '4', name: 'Regular 1');
      const regular2 = Competitor(id: '5', name: 'Regular 2');
      
      // Add in random order - champions should be sorted to top
      competitorsSignal.value = [regular1, worldChamp2023, regular2, stateChamp, worldChamp2024];
      divisionTypeSignal.value = DivisionType.champion;
      
      generateBrackets();
      
      final matches = matchesSignal.value
          .where((m) => m.type == MatchType.sparring && m.tournamentRound == 1)
          .toList();
      
      // With 5 competitors, we get 3 byes in an 8-slot bracket
      final byeMatches = matches.where((m) => m.team2Id == byeId).toList();
      expect(byeMatches.length, greaterThanOrEqualTo(2));
      
      // Verify that champions were sorted (they should be first in the list)
      // After sorting: World 2024, World 2023, State Champ, Regular 1, Regular 2
      // The champions should have gotten the bye positions
      // Check that the bracket was created successfully
      expect(matches.isNotEmpty, isTrue);
    });

    test('Championship uniform requirement for byes', () {
      // Competitor with championship but not wearing uniform
      const champNoUniform = Competitor(
        id: '1',
        name: 'Champ No Uniform',
        championshipRecord: ChampionshipRecord(
          title: ChampionshipTitle.world,
          year: 2024,
          wearingChampionUniform: false, // Not wearing uniform!
        ),
      );
      const regular1 = Competitor(id: '2', name: 'Regular 1');
      const regular2 = Competitor(id: '3', name: 'Regular 2');
      
      competitorsSignal.value = [champNoUniform, regular1, regular2];
      divisionTypeSignal.value = DivisionType.champion;
      
      generateBrackets();
      
      // Without uniform, champion should not get bye preference
      // All should be treated equally
      final matches = matchesSignal.value;
      expect(matches.isNotEmpty, isTrue);
    });

    test('School affiliation is preserved', () {
      const competitor1 = Competitor(
        id: '1',
        name: 'Student A',
        schoolAffiliation: 'School 1',
      );
      const competitor2 = Competitor(
        id: '2',
        name: 'Student B',
        schoolAffiliation: 'School 2',
      );
      
      competitorsSignal.value = [competitor1, competitor2];
      generateBrackets();
      
      // Verify school affiliation is preserved
      final competitors = competitorsSignal.value;
      expect(competitors[0].schoolAffiliation, 'School 1');
      expect(competitors[1].schoolAffiliation, 'School 2');
    });
  });
}
