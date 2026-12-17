/// The game interface's user-facing copy.
///
/// Trainer names are real people for now, to keep the loadout readable
/// while the game is built; they are replaced with invented ones before
/// release.
class GameStrings {
  const GameStrings._();

  static const String comingSoon = 'Coming soon';

  // Play.
  static const String playTitle = 'Play';
  static const String soloMatch = 'Solo match';
  static const String soloMatchCaption =
      'Matched with players of similar body weight and points.';
  static const String createParty = 'Create party';
  static const String createPartyCaption =
      'Invite 2 or 4 players. Compete inside your party or against another '
      'one.';
  static const String currentCompetition = 'Current competition';
  static const String noCompetition = 'No competition yet';
  static const String competitionLength = 'Competitions last 2 weeks.';

  // Loadout.
  static const String loadoutTitle = 'Loadout';
  static const String trainerSection = 'Trainer';
  static const String styleSection = 'Style';
  static const String bonusSoon = 'Bonus revealed soon';
  static const String loadoutNotSaved = "Your choice isn't saved yet.";
  static const List<String> trainers = <String>[
    'David Goggins',
    'Mike Mentzer',
    'Arnold Schwarzenegger',
    'Eddie Hall',
  ];

  /// Each style with the sets it counts, by reps (warm-up sets never count).
  static const List<(String, String)> styles = <(String, String)>[
    ('Heavy lifting', '1–5 reps'),
    ('HIIT', '6–12 reps, high intensity'),
    ('Balanced', '6–14 reps'),
    ('Volume training', '8–20 reps'),
    ('Cardio', '21+ reps'),
  ];

  // Leaderboards.
  static const String leaderboardsTitle = 'Leaderboards';
  static const String season = 'Season 1';
  static const String pointsBoard = 'Points';
  static const String heavyBoard = 'Heavy lifting';
  static const String bench = 'Bench';
  static const String deadlift = 'Deadlift';
  static const String squat = 'Squat';
  static const String sampleData = 'Sample data';
  static const String pointsUnit = 'pts';
  static const String weightUnit = 'kg';

  // Players.
  static const String playersTitle = 'Players';
  static const String searchHint = 'Search by username';
  static const String playersEmpty =
      'Find players by username to invite them to your party.';
}
