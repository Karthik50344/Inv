import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/settings/data/repositories/drift_business_profile_repository.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';

import '../support/fakes.dart';
import 'data_test_support.dart';

/// The business city, state and postal code on a real in-memory database.
/// (Written without a Flutter SDK: not yet executed.)
void main() {
  late DataHarness h;
  late DriftBusinessProfileRepository repo;

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    repo = DriftBusinessProfileRepository(h.db, SequentialIds(), FakeClock());
  });
  tearDown(() => h.close());

  test('city, state and postal code survive a save and a read', () async {
    await repo.save(
      const BusinessProfile(
        name: 'Acme',
        address: '1 Market Road',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560001',
      ),
    );
    final found = (await repo.find()).valueOrNull!;
    expect(found.city, 'Bengaluru');
    expect(found.state, 'Karnataka');
    expect(found.postalCode, '560001');
    // The settings repository (used when printing) reads the same values.
    final printed = (await h.settings.getBusinessProfile()).valueOrNull!;
    expect(printed.state, 'Karnataka');
    expect(printed.locationLine, 'Bengaluru, Karnataka 560001');
  });

  test('saving again updates them and a blank removes them', () async {
    await repo.save(
      const BusinessProfile(name: 'Acme', city: 'Pune', state: 'Maharashtra'),
    );
    await repo.save(const BusinessProfile(name: 'Acme', state: 'Kerala'));
    final found = (await repo.find()).valueOrNull!;
    expect(found.city, isNull);
    expect(found.state, 'Kerala');
    await repo.save(const BusinessProfile(name: 'Acme'));
    expect((await repo.find()).valueOrNull!.state, isNull);
  });

  test(
    'an older tax preference region is shown as the state until saved',
    () async {
      await repo.save(const BusinessProfile(name: 'Acme'));
      await h.db.customStatement(
        "INSERT INTO app_settings (key, value, updated_at) VALUES ('tax_region_code', 'KA', 1)",
      );
      expect((await repo.find()).valueOrNull!.state, 'KA');
      // A state saved in the profile takes over.
      await repo.save(const BusinessProfile(name: 'Acme', state: 'Kerala'));
      expect((await repo.find()).valueOrNull!.state, 'Kerala');
    },
  );

  test(
    'the business state is stored under the key the tax engine reads',
    () async {
      await repo.save(const BusinessProfile(name: 'Acme', state: 'Karnataka'));
      final row = await h.db
          .customSelect(
            "SELECT value FROM app_settings WHERE key = 'business_state'",
          )
          .getSingle();
      expect(row.read<String>('value'), 'Karnataka');
    },
  );
}
