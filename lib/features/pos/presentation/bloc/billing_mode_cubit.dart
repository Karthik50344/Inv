import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';

/// Which billing screen the Sales page offers first (the POS setting
/// "Default billing mode"). Both stay one tap away; only the order changes.
class BillingModeCubit extends Cubit<BillingMode> {
  /// Creates the cubit.
  BillingModeCubit(this._settings) : super(BillingMode.detailed);

  final PosSettingsRepository _settings;

  /// Reads the saved mode.
  Future<void> load() async {
    final result = await _settings.load();
    final mode = result.valueOrNull?.billingMode;
    if (mode != null && !isClosed) {
      emit(mode);
    }
  }
}
