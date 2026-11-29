import 'package:equatable/equatable.dart';

/// The business identity printed on invoices.
final class BusinessProfile extends Equatable {
  /// Creates a profile.
  const BusinessProfile({
    required this.name,
    this.address,
    this.city,
    this.state,
    this.postalCode,
    this.phone,
    this.email,
    this.taxId,
    this.logoPath,
  });

  /// Used until the owner enters the business details.
  static const BusinessProfile placeholder = BusinessProfile(
    name: 'My Business',
  );

  /// Business name.
  final String name;

  /// Postal address (free text, may span several lines).
  final String? address;

  /// City or town.
  final String? city;

  /// State or region, as a name or a code (for example "Karnataka" or
  /// "KA"). It decides whether a sale is taxed as within the business
  /// state or to another state.
  final String? state;

  /// Postal or PIN code.
  final String? postalCode;

  /// "City, State Postal code" for printing, or `null` when none is set.
  String? get locationLine {
    final first = [city, state].whereType<String>().join(', ');
    final line = [first, postalCode].whereType<String>().where((p) => p.isNotEmpty).join(' ');
    return line.isEmpty ? null : line;
  }

  /// Phone number.
  final String? phone;

  /// E-mail address.
  final String? email;

  /// Tax registration number.
  final String? taxId;

  /// Path of the logo image, relative to the application documents folder.
  final String? logoPath;

  @override
  List<Object?> get props => [
    name,
    address,
    city,
    state,
    postalCode,
    phone,
    email,
    taxId,
    logoPath,
  ];
}
