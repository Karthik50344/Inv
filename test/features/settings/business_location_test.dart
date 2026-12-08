import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile_input.dart';

import '../../support/settings_fakes.dart';

void main() {
  late SettingsFixture f;
  setUp(() => f = SettingsFixture());

  test(
    'city, state and postal code are saved with the company details',
    () async {
      final r = await f.saveBusiness(
        const BusinessProfileInput(
          name: 'Acme',
          address: '1 Market Road',
          city: '  Bengaluru ',
          state: ' Karnataka',
          postalCode: '560001 ',
        ),
      );
      final saved = r.valueOrNull!;
      expect(saved.city, 'Bengaluru');
      expect(saved.state, 'Karnataka');
      expect(saved.postalCode, '560001');
      expect(f.business.profile?.state, 'Karnataka');
    },
  );

  test('they are optional and blank text becomes null', () async {
    final r = await f.saveBusiness(
      const BusinessProfileInput(name: 'Acme', city: ' ', postalCode: ' '),
    );
    final saved = r.valueOrNull!;
    expect(saved.city, isNull);
    expect(saved.state, isNull);
    expect(saved.postalCode, isNull);
  });

  test('too long values are reported as field errors', () async {
    final r = await f.saveBusiness(
      BusinessProfileInput(
        name: 'Acme',
        city: 'c' * 61,
        state: 's' * 61,
        postalCode: 'p' * 13,
      ),
    );
    final failure = r.failureOrNull;
    expect(failure, isA<ValidationFailure>());
    final errors = (failure! as ValidationFailure).fieldErrors;
    expect(errors.keys, containsAll(['city', 'state', 'postalCode']));
    expect(f.business.profile, isNull);
  });

  test(
    'changing only the state is audited as a state change, without its value',
    () async {
      await f.saveBusiness(
        const BusinessProfileInput(name: 'Acme', state: 'Karnataka'),
      );
      await f.saveBusiness(
        const BusinessProfileInput(name: 'Acme', state: 'Kerala'),
      );
      final entry = f.audit.entries.last;
      expect(entry.metadata?['changedFields'], ['state']);
      expect(entry.summary.contains('Kerala'), isFalse);
    },
  );

  group('printed location line', () {
    test('joins city, state and postal code', () {
      const p = BusinessProfile(
        name: 'A',
        city: 'Bengaluru',
        state: 'Karnataka',
        postalCode: '560001',
      );
      expect(p.locationLine, 'Bengaluru, Karnataka 560001');
    });

    test('works with parts missing', () {
      expect(
        const BusinessProfile(name: 'A', state: 'Kerala').locationLine,
        'Kerala',
      );
      expect(
        const BusinessProfile(name: 'A', city: 'Pune').locationLine,
        'Pune',
      );
      expect(
        const BusinessProfile(name: 'A', postalCode: '411001').locationLine,
        '411001',
      );
      expect(const BusinessProfile(name: 'A').locationLine, isNull);
    });
  });
}
