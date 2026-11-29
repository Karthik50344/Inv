import 'package:equatable/equatable.dart';

/// Raw text from the business profile form.
final class BusinessProfileInput extends Equatable {
  /// Creates an input.
  const BusinessProfileInput({
    required this.name,
    this.address = '',
    this.city = '',
    this.state = '',
    this.postalCode = '',
    this.phone = '',
    this.email = '',
    this.taxId = '',
    this.logoPath,
  });

  /// Business name (required).
  final String name;

  /// Postal address, may span several lines.
  final String address;

  /// City or town.
  final String city;

  /// State or region (a name or a code).
  final String state;

  /// Postal or PIN code.
  final String postalCode;

  /// Phone number.
  final String phone;

  /// E-mail address.
  final String email;

  /// Tax registration number.
  final String taxId;

  /// Stored (relative) path of the logo, if one is chosen.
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
