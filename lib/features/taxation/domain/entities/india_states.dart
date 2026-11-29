/// A state or union territory of India.
final class IndiaState {
  /// Creates an entry.
  const IndiaState(this.name, this.code, [this.aliases = const []]);

  /// Official name.
  final String name;

  /// Two-letter code used as the region code.
  final String code;

  /// Other codes and spellings people use for the same place.
  final List<String> aliases;
}

/// The states and union territories of India, for choosing the business
/// state and for recognising a state typed as a name or as a code.
///
/// Geographic reference data only: it carries no tax rates or rules.
abstract final class IndiaStates {
  /// ISO country code of India.
  static const String countryCode = 'IN';

  /// All 36 states and union territories, by name.
  static const List<IndiaState> all = [
    IndiaState('Andaman and Nicobar Islands', 'AN'),
    IndiaState('Andhra Pradesh', 'AP'),
    IndiaState('Arunachal Pradesh', 'AR'),
    IndiaState('Assam', 'AS'),
    IndiaState('Bihar', 'BR'),
    IndiaState('Chandigarh', 'CH'),
    IndiaState('Chhattisgarh', 'CG', ['CT']),
    IndiaState('Dadra and Nagar Haveli and Daman and Diu', 'DH', [
      'DN',
      'DD',
      'Daman and Diu',
      'Dadra and Nagar Haveli',
    ]),
    IndiaState('Delhi', 'DL', ['New Delhi', 'NCT of Delhi']),
    IndiaState('Goa', 'GA'),
    IndiaState('Gujarat', 'GJ'),
    IndiaState('Haryana', 'HR'),
    IndiaState('Himachal Pradesh', 'HP'),
    IndiaState('Jammu and Kashmir', 'JK'),
    IndiaState('Jharkhand', 'JH'),
    IndiaState('Karnataka', 'KA'),
    IndiaState('Kerala', 'KL'),
    IndiaState('Ladakh', 'LA'),
    IndiaState('Lakshadweep', 'LD'),
    IndiaState('Madhya Pradesh', 'MP'),
    IndiaState('Maharashtra', 'MH'),
    IndiaState('Manipur', 'MN'),
    IndiaState('Meghalaya', 'ML'),
    IndiaState('Mizoram', 'MZ'),
    IndiaState('Nagaland', 'NL'),
    IndiaState('Odisha', 'OD', ['OR', 'Orissa']),
    IndiaState('Puducherry', 'PY', ['PD', 'Pondicherry']),
    IndiaState('Punjab', 'PB'),
    IndiaState('Rajasthan', 'RJ'),
    IndiaState('Sikkim', 'SK'),
    IndiaState('Tamil Nadu', 'TN'),
    IndiaState('Telangana', 'TS', ['TG']),
    IndiaState('Tripura', 'TR'),
    IndiaState('Uttar Pradesh', 'UP'),
    IndiaState('Uttarakhand', 'UK', ['UT', 'Uttaranchal']),
    IndiaState('West Bengal', 'WB'),
  ];

  /// The entry whose name, code or alias equals [text] (ignoring case and
  /// extra spaces), or `null`.
  static IndiaState? find(String text) {
    final key = _key(text);
    if (key.isEmpty) {
      return null;
    }
    for (final state in all) {
      if (_key(state.code) == key ||
          _key(state.name) == key ||
          state.aliases.any((a) => _key(a) == key)) {
        return state;
      }
    }
    return null;
  }

  static String _key(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}
