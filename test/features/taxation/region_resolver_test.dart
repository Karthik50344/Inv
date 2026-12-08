import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/taxation/domain/entities/india_states.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_config.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_types.dart';
import 'package:inventrix/features/taxation/domain/services/region_resolver.dart';

void main() {
  String? code(
    String? text, {
    String country = 'IN',
    List<TaxJurisdiction> j = const [],
  }) => RegionResolver.codeOf(text, countryCode: country, jurisdictions: j);

  group('India', () {
    test('a name, a code and a sloppy spelling give the same code', () {
      for (final text in [
        'Karnataka',
        'karnataka',
        '  KARNATAKA ',
        'KA',
        'ka',
        'Ka ',
      ]) {
        expect(code(text), 'KA', reason: text);
      }
    });

    test('names with several words and extra spaces', () {
      expect(code('Tamil   Nadu'), 'TN');
      expect(code('west bengal'), 'WB');
      expect(code('Andaman and Nicobar Islands'), 'AN');
    });

    test('aliases and old names', () {
      expect(code('Orissa'), 'OD');
      expect(code('OR'), 'OD');
      expect(code('TG'), 'TS');
      expect(code('Pondicherry'), 'PY');
      expect(code('New Delhi'), 'DL');
      expect(code('Uttaranchal'), 'UK');
    });

    test(
      'an unknown text is kept (upper-cased) so equal text still matches',
      () {
        expect(code('Atlantis'), 'ATLANTIS');
        expect(code('Atlantis'), code(' atlantis '));
      },
    );

    test('blank means unknown', () {
      expect(code(null), isNull);
      expect(code(''), isNull);
      expect(code('   '), isNull);
    });

    test('the list has every state and union territory once', () {
      expect(IndiaStates.all.length, 36);
      final codes = IndiaStates.all.map((s) => s.code).toSet();
      final names = IndiaStates.all.map((s) => s.name).toSet();
      expect(codes.length, 36);
      expect(names.length, 36);
      for (final s in IndiaStates.all) {
        expect(IndiaStates.find(s.name)?.code, s.code);
        expect(IndiaStates.find(s.code)?.name, s.name);
        for (final alias in s.aliases) {
          expect(IndiaStates.find(alias)?.code, s.code, reason: alias);
        }
      }
    });
  });

  group('configured jurisdictions', () {
    const california = TaxJurisdiction(
      id: 'us-ca',
      regimeId: 'r1',
      countryCode: 'US',
      regionCode: 'CA',
      regionName: 'California',
      jurisdictionType: JurisdictionType.state,
    );

    test('decide for any country', () {
      expect(code('California', country: 'US', j: [california]), 'CA');
      expect(code('ca', country: 'US', j: [california]), 'CA');
      expect(code('  california ', country: 'US', j: [california]), 'CA');
    });

    test('a jurisdiction of another country is ignored', () {
      expect(code('California', j: [california]), 'CALIFORNIA');
    });

    test('a configured name wins over the built-in India list', () {
      const custom = TaxJurisdiction(
        id: 'in-x',
        regimeId: 'r1',
        countryCode: 'IN',
        regionCode: 'XX',
        regionName: 'Karnataka',
        jurisdictionType: JurisdictionType.state,
      );
      expect(code('Karnataka', j: [custom]), 'XX');
    });
  });
}
