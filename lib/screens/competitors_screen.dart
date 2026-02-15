import 'package:ata_sparring/router/app_router.gr.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';
import 'package:sparring/sparring.dart';
import 'package:ata_sparring/signals/tournament_signal.dart';
import 'package:uuid/uuid.dart';

@RoutePage()
class CompetitorsScreen extends StatefulWidget {
  const CompetitorsScreen({super.key});

  @override
  State<CompetitorsScreen> createState() => _CompetitorsScreenState();
}

class _CompetitorsScreenState extends State<CompetitorsScreen> {
  Widget? _buildPlacementBadge(int? placement) {
    if (placement == null) return null;
    
    final String emoji;
    final Color color;
    final String tooltip;
    
    switch (placement) {
      case 1:
        emoji = '🥇';
        color = const Color(0xFFFFD700); // Gold
        tooltip = '1st Place';
        break;
      case 2:
        emoji = '🥈';
        color = const Color(0xFFC0C0C0); // Silver
        tooltip = '2nd Place';
        break;
      case 3:
        emoji = '🥉';
        color = const Color(0xFFCD7F32); // Bronze
        tooltip = '3rd Place';
        break;
      case 4:
        emoji = '4️⃣';
        color = Colors.grey.shade600;
        tooltip = '4th Place';
        break;
      default:
        return null;
    }
    
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
        ),
        child: Center(
          child: Text(
            emoji,
            style: const TextStyle(fontSize: 24),
          ),
        ),
      ),
    );
  }

  void _showDeleteConfirmationDialog(
    BuildContext context,
    Competitor competitor,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Are you sure?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () {
              deleteCompetitor(competitor.id);
              Navigator.pop(context);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
  }

  void _showAddCompetitorDialog(
    BuildContext context, {
    Competitor? competitorToEdit,
  }) {
    final nameController = TextEditingController(text: competitorToEdit?.name);
    final schoolController = TextEditingController(text: competitorToEdit?.schoolAffiliation);
    
    var selectedTitle = competitorToEdit?.championshipRecord?.title ?? ChampionshipTitle.none;
    var championYear = competitorToEdit?.championshipRecord?.year ?? DateTime.now().year;
    var wearingUniform = competitorToEdit?.championshipRecord?.wearingChampionUniform ?? false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(
                competitorToEdit == null ? 'Add Competitor' : 'Edit Competitor',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SpeechTextField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Competitor Name*'),
                    ),
                    const SizedBox(height: 16),
                    SpeechTextField(
                      controller: schoolController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'School Affiliation (optional)'),
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 8),
                    const Text(
                      'Championship Information (optional)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<ChampionshipTitle>(
                      initialValue: selectedTitle,
                      decoration: const InputDecoration(labelText: 'Championship Title'),
                      items: ChampionshipTitle.values.map((title) {
                        return DropdownMenuItem(
                          value: title,
                          child: Text(_championshipTitleToString(title)),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => selectedTitle = value);
                        }
                      },
                    ),
                    if (selectedTitle != ChampionshipTitle.none) ...[
                      const SizedBox(height: 16),
                      DropdownButtonFormField<int>(
                        initialValue: championYear,
                        decoration: const InputDecoration(labelText: 'Year Won'),
                        items: List.generate(5, (i) => DateTime.now().year - i).map((year) {
                          return DropdownMenuItem(
                            value: year,
                            child: Text(year.toString()),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => championYear = value);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      CheckboxListTile(
                        title: const Text('Wearing Champion Uniform'),
                        subtitle: const Text('Required for bye preference'),
                        value: wearingUniform,
                        onChanged: (value) {
                          setState(() => wearingUniform = value ?? false);
                        },
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () {
                    final name = nameController.text.trim();
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Competitor name required'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                      return;
                    }
                    
                    final school = schoolController.text.trim();
                    ChampionshipRecord? record;
                    if (selectedTitle != ChampionshipTitle.none) {
                      record = ChampionshipRecord(
                        title: selectedTitle,
                        year: championYear,
                        wearingChampionUniform: wearingUniform,
                      );
                    }
                    
                    if (competitorToEdit != null) {
                      updateCompetitor(competitorToEdit.copyWith(
                        name: name,
                        schoolAffiliation: school.isEmpty ? null : school,
                        championshipRecord: record,
                      ));
                    } else {
                      final competitor = Competitor(
                        id: const Uuid().v4(),
                        name: name,
                        schoolAffiliation: school.isEmpty ? null : school,
                        championshipRecord: record,
                      );
                      competitorsSignal.value = [...competitorsSignal.value, competitor];
                    }
                    Navigator.pop(context);
                  },
                  child: Text(competitorToEdit == null ? 'Add' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }
  
  String _championshipTitleToString(ChampionshipTitle title) {
    switch (title) {
      case ChampionshipTitle.world:
        return 'World Champion';
      case ChampionshipTitle.district:
        return 'District Champion';
      case ChampionshipTitle.panAm:
        return 'Pan-Am Champion';
      case ChampionshipTitle.state:
        return 'State Champion';
      case ChampionshipTitle.none:
        return 'None';
    }
  }
  
  Widget? _buildCompetitorSubtitle(Competitor competitor) {
    final parts = <String>[];
    
    if (competitor.schoolAffiliation != null && competitor.schoolAffiliation!.isNotEmpty) {
      parts.add(competitor.schoolAffiliation!);
    }
    
    final record = competitor.championshipRecord;
    if (record != null && record.title != ChampionshipTitle.none) {
      final titleStr = _championshipTitleToString(record.title);
      final uniformMark = record.wearingChampionUniform ? '👕' : '';
      parts.add('$titleStr ${record.year} $uniformMark'.trim());
    }
    
    if (parts.isEmpty) return null;
    
    return Text(parts.join(' • '), style: const TextStyle(fontSize: 12));
  }
  
  void _showDivisionTypeDialog(BuildContext context) {
    final currentDivision = divisionTypeSignal.value;
    
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Select Division Type'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: DivisionType.values.map((type) {
              return ListTile(
                title: Text(_divisionTypeToString(type)),
                subtitle: Text(_divisionTypeDescription(type)),
                leading: Icon(
                  type == currentDivision 
                    ? Icons.radio_button_checked 
                    : Icons.radio_button_unchecked,
                  color: type == currentDivision 
                    ? Theme.of(context).primaryColor 
                    : null,
                ),
                onTap: () {
                  divisionTypeSignal.value = type;
                  Navigator.pop(context);
                },
              );
            }).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
  
  String _divisionTypeToString(DivisionType type) {
    switch (type) {
      case DivisionType.recreational:
        return 'Recreational';
      case DivisionType.champion:
        return 'Champion';
      case DivisionType.district:
        return 'District Championship';
      case DivisionType.worldTOC:
        return 'World TOC';
      case DivisionType.team:
        return 'Team Sparring';
    }
  }
  
  String _divisionTypeDescription(DivisionType type) {
    switch (type) {
      case DivisionType.recreational:
        return 'Random byes';
      case DivisionType.champion:
        return 'Championship hierarchy for byes';
      case DivisionType.district:
        return 'Random byes, no same-school rule';
      case DivisionType.worldTOC:
        return 'Top 4 seeded';
      case DivisionType.team:
        return 'Random or seeded at Worlds';
    }
  }

  @override
  Widget build(BuildContext context) {
    final competitors = competitorsSignal.watch(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('ATA Sparring'),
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
                if (mounted) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      context.router.navigate(const RemoteDisplayRoute());
                    }
                  });
                }
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_forever),
            tooltip: 'Reset Tournament',
            onPressed: competitors.isEmpty
                ? null
                : () {
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Reset Tournament?'),
                        content: const Text(
                          'Are you sure you want to reset all data? This cannot be undone.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () {
                              resetTournament();
                              Navigator.pop(context);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                    );
                  },
          ),
        ],
      ),
      body: competitors.isEmpty
          ? LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.person_outline,
                              size: 100,
                              color: Colors.grey,
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Welcome to ATA Sparring!',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium
                                  ?.copyWith(
                                    color: Colors.grey.shade700,
                                    fontWeight: FontWeight.bold,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'To get started, add at least 2 competitors.',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: Colors.grey.shade600,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Tap the + button below to add your first competitor.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    color: Colors.grey.shade500,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          : ListView.builder(
              itemCount: competitors.length,
              itemBuilder: (context, index) {
                final competitor = competitors[index];
                return ListTile(
                  leading: _buildPlacementBadge(competitor.placement),
                  title: Text(competitor.name),
                  subtitle: _buildCompetitorSubtitle(competitor),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit),
                        onPressed: () => _showAddCompetitorDialog(
                          context,
                          competitorToEdit: competitor,
                        ),
                        tooltip: 'Edit competitor',
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete),
                        onPressed: () =>
                            _showDeleteConfirmationDialog(context, competitor),
                        tooltip: 'Delete competitor',
                        color: Colors.red,
                      ),
                    ],
                  ),
                  onTap: () => _showAddCompetitorDialog(
                    context,
                    competitorToEdit: competitor,
                  ),
                );
              },
            ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (competitors.length >= 2) ...[
            FloatingActionButton(
              heroTag: 'add_mini',
              mini: true,
              onPressed: () => _showAddCompetitorDialog(context),
              tooltip: 'Add Competitor',
              child: const Icon(Icons.add),
            ),
            const SizedBox(height: 16),
            FloatingActionButton(
              heroTag: 'division',
              mini: true,
              onPressed: () => _showDivisionTypeDialog(context),
              tooltip: 'Select Division Type',
              child: const Icon(Icons.category),
            ),
            const SizedBox(height: 16),
            FloatingActionButton.extended(
              heroTag: 'generate',
              onPressed: () {
                generateBrackets();
                context.router.push(const BracketsRoute());
              },
              label: const Text('Generate Brackets'),
              icon: const Icon(Icons.play_arrow),
            ),
          ] else ...[
            FloatingActionButton(
              heroTag: 'add_large',
              onPressed: () => _showAddCompetitorDialog(context),
              tooltip: 'Add Competitor',
              child: const Icon(Icons.add),
            ),
            if (competitors.isNotEmpty) ...[
              const SizedBox(height: 16),
              FloatingActionButton.extended(
                heroTag: 'generate_disabled',
                backgroundColor: Colors.grey.shade300,
                foregroundColor: Colors.grey.shade600,
                elevation: 0,
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Please add at least 2 competitors to generate brackets',
                      ),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                label: const Text('Add 1 More Competitor'),
                icon: const Icon(Icons.info_outline),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
