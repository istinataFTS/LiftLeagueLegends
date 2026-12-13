import 'package:fitness_tracker/core/enums/data_source_preference.dart';
import 'package:fitness_tracker/domain/services/authenticated_data_source_preference_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthenticatedDataSourcePreferenceResolver', () {
    test('resolves every screen read to the phone (localOnly)', () async {
      const AuthenticatedDataSourcePreferenceResolver resolver =
          AuthenticatedDataSourcePreferenceResolver();

      expect(
        await resolver.resolveReadPreference(),
        DataSourcePreference.localOnly,
      );
    });

    test('stays localOnly on every call', () async {
      const AuthenticatedDataSourcePreferenceResolver resolver =
          AuthenticatedDataSourcePreferenceResolver();

      final List<DataSourcePreference> results = <DataSourcePreference>[
        await resolver.resolveReadPreference(),
        await resolver.resolveReadPreference(),
        await resolver.resolveReadPreference(),
      ];

      expect(results, everyElement(DataSourcePreference.localOnly));
    });
  });
}
