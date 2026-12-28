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

  // Career.
  static const String careerTitle = 'Career';
  static const String searchHint = 'Search players by username';
  static const String searchTooShort = 'Type at least 2 letters.';
  static const String searchEmpty = 'No players found.';
  static const String searchOffline = "Can't search while offline.";
  static const String searchFailed = "Search didn't work. Try again.";
  static const String pointsSection = 'Points';
  static const String pointsNone = '—';
  static const String pointsSoon = 'Scoring starts soon.';
  static const String prsSection = 'PRs';
  static const String chest = 'Chest';
  static const String benchPress = 'Bench press';
  static const String inclineDumbbellPress = 'Incline DB press';
  static const String noSetsYet = 'No sets yet';
  static const String allPrs = 'All PRs';
  static const String you = 'You';
  static const String honorsSection = 'Honors';
  static const String honorsEmpty =
      'No honors yet. Win a competition to earn one.';
  static const String weightHidden = 'Weight hidden';
  static const String weightNotSet = 'No weight set';
  static const String showWeight = 'Show my weight to other players';
  static const String hideWeight = 'Hide my weight from other players';
  static const String changePhoto = 'Change photo';
  static const String photoFromGallery = 'Choose from gallery';
  static const String photoFromCamera = 'Take a photo';
  static const String removePhoto = 'Remove photo';
  static const String retry = 'Retry';

  // Body weight.
  static const String weightTitle = 'Body weight';
  static const String weightGateBody =
      'Enter your body weight to play. We use it to match you with players '
      'of similar weight. Update it every two months.';
  static const String weightGateVisible =
      'Other players can see it. You can hide it in Career.';
  static const String weightGateHidden = 'It stays hidden from other players.';
  static const String weightDialogBody = 'Saving restarts the two-month clock.';
  static const String save = 'Save';
  static const String cancel = 'Cancel';

  /// The allowed range in the user's unit, e.g. "30 and 300 kg".
  static String weightRangeError(String min, String max, String unit) =>
      'Enter a weight between $min and $max $unit.';
}
